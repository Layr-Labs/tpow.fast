#include "cpu_worker.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

#if defined(__x86_64__)
#include <cpuid.h>
#include <immintrin.h>
#include <sys/syscall.h>
#include <unistd.h>
#endif

namespace tpow_cpu {

namespace {

constexpr int kNumWorkers   = 2;
constexpr uint64_t kCpuChunk = 8; // 8 units = 128 rows = 4 pairs of 32 rows (AMX L2 tile block)
[[maybe_unused]] constexpr uint64_t kMaxCpuUnits = 262144; // 4 MiB tail digest buffer
[[maybe_unused]] constexpr double kMaxCpuCores = 1.82;

inline uint64_t monotonic_ns() {
    struct timespec ts{};
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return uint64_t(ts.tv_sec) * 1000000000ULL + uint64_t(ts.tv_nsec);
}

inline uint64_t process_cpu_ns() {
    struct timespec ts{};
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
    return uint64_t(ts.tv_sec) * 1000000000ULL + uint64_t(ts.tv_nsec);
}

// Reconstruct raw W[j][k] from CpuModel's B-tile layout for portable scalar reference/self-test.
inline int8_t unpack_w_at(const int8_t* w_packed, int K_in, int j, int k) {
    const int nb = j >> 5;
    const int half = (j >> 4) & 1;
    const int n16 = j & 15;
    const int kb = k >> 6;
    const int k16 = (k >> 2) & 15;
    const int b4 = k & 3;
    const size_t idx = ((((size_t(nb) * size_t(K_in >> 6) + size_t(kb)) * 2u + size_t(half)) * 16u +
                         size_t(k16)) *
                            16u +
                        size_t(n16)) *
                           4u +
                       size_t(b4);
    return w_packed[idx];
}

enum class CpuBackend {
    None = 0,
    Vnni = 1,
    Amx  = 2,
};

#if defined(__x86_64__)
struct alignas(64) WorkerScratch {
    // Layout [kb64][p = 0..3][u = 0..1][row16 = 0..15][k64 = 0..63] = 512 KiB each (1 MiB total)
    alignas(64) int8_t buf_a[64 * 4 * 2 * 16 * 64];
    alignas(64) int8_t buf_b[64 * 4 * 2 * 16 * 64];
    alignas(64) int32_t acc[4][16][16];
    alignas(64) int8_t y_head[4][2][16][32];
};

inline int8_t* buf_slot(int8_t* buf, int kb64, int p, int u, int row16, int col = 0) {
    return buf + ((((size_t(kb64) * 4u + size_t(p)) * 2u + size_t(u)) * 16u + size_t(row16)) * 64u) + col;
}

inline uint64_t read_xcr0() {
    uint32_t eax = 0, edx = 0;
    asm volatile("xgetbv" : "=a"(eax), "=d"(edx) : "c"(0));
    return (uint64_t(edx) << 32) | eax;
}

bool cpu_has_avx512_vnni() {
    unsigned eax = 0, ebx = 0, ecx = 0, edx = 0;
    if (!__get_cpuid_max(0, nullptr) || __get_cpuid_max(0, nullptr) < 7) return false;
    __get_cpuid(1, &eax, &ebx, &ecx, &edx);
    const bool osxsave = (ecx & (1u << 27)) != 0;
    const bool avx     = (ecx & (1u << 28)) != 0;
    if (!osxsave || !avx) return false;
    const uint64_t xcr0 = read_xcr0();
    // Require SSE (bit 1), AVX (bit 2), opmask k0-k7 (bit 5), ZMM_Hi256 (bit 6), Hi16_ZMM (bit 7)
    if ((xcr0 & 0xE6u) != 0xE6u) return false;
    __get_cpuid_count(7, 0, &eax, &ebx, &ecx, &edx);
    const bool avx512f    = (ebx & (1u << 16)) != 0;
    const bool avx512bw   = (ebx & (1u << 30)) != 0;
    const bool avx512vl   = (ebx & (1u << 31)) != 0;
    const bool avx512vnni = (ecx & (1u << 11)) != 0;
    return avx512f && avx512bw && avx512vl && avx512vnni;
}

bool cpu_has_amx_int8() {
    unsigned eax = 0, ebx = 0, ecx = 0, edx = 0;
    if (__get_cpuid_max(0, nullptr) < 7) return false;
    __get_cpuid(1, &eax, &ebx, &ecx, &edx);
    if ((ecx & (1u << 27)) == 0) return false; // OSXSAVE
    const uint64_t xcr0 = read_xcr0();
    // Require AVX-512 bits (0xE6) plus AMX XTILECFG (bit 17) and XTILEDATA (bit 18)
    if ((xcr0 & ((1ULL << 17) | (1ULL << 18) | 0xE6ULL)) != ((1ULL << 17) | (1ULL << 18) | 0xE6ULL)) {
        return false;
    }
    __get_cpuid_count(7, 0, &eax, &ebx, &ecx, &edx);
    const bool avx512f  = (ebx & (1u << 16)) != 0;
    const bool avx512bw = (ebx & (1u << 30)) != 0;
    const bool avx512vl = (ebx & (1u << 31)) != 0;
    const bool amx_tile = (edx & (1u << 24)) != 0;
    const bool amx_int8 = (edx & (1u << 25)) != 0;
    if (!avx512f || !avx512bw || !avx512vl || !amx_tile || !amx_int8) return false;
#if defined(__linux__)
    // Request AMX kernel permission (ARCH_REQ_XCOMP_PERM = 0x1023, XFEATURE_XTILEDATA = 18)
    if (syscall(SYS_arch_prctl, 0x1023, 18) != 0) return false;
    return true;
#else
    return false;
#endif
}

struct alignas(64) TileCfg {
    uint8_t palette;
    uint8_t start_row;
    uint8_t reserved[14];
    uint16_t colsb[16];
    uint8_t rows[16];
};

__attribute__((target("amx-tile,amx-int8,avx512f,avx512bw,avx512vl")))
void amx_run_layer(const int8_t* x_cur,
                   const int8_t* w_packed,
                   const uint32_t* b_q,
                   int8_t* x_next,
                   int32_t acc[4][16][16],
                   int N_out,
                   int K_in,
                   int pairs,
                   bool is_head) {
    const int nb_total = N_out >> 5;
    const int kb_total = K_in >> 6;
    const int64_t stride64 = 64;
    const __m512i v_qmul = _mm512_set1_epi32(int32_t(tpow::Q_MUL));

    for (int nb = 0; nb < nb_total; ++nb) {
        const int8_t* w_nb = w_packed + size_t(nb) * size_t(kb_total) * 2048u;
        const __m512i bq0 = _mm512_loadu_si512(b_q + nb * 32);
        const __m512i bq1 = _mm512_loadu_si512(b_q + nb * 32 + 16);

        for (int p = 0; p < pairs; ++p) {
            asm volatile("tilezero %%tmm0\n\t"
                         "tilezero %%tmm1\n\t"
                         "tilezero %%tmm2\n\t"
                         "tilezero %%tmm3"
                         ::: "memory");

            for (int kb = 0; kb < kb_total; ++kb) {
                const int8_t* xp0 = buf_slot(const_cast<int8_t*>(x_cur), kb, p, 0, 0);
                const int8_t* xp1 = buf_slot(const_cast<int8_t*>(x_cur), kb, p, 1, 0);
                const int8_t* wb0 = w_nb + size_t(kb) * 2048u;
                const int8_t* wb1 = wb0 + 1024u;
                asm volatile("tileloadd (%0,%4,1), %%tmm4\n\t"
                             "tileloadd (%1,%4,1), %%tmm5\n\t"
                             "tileloadd (%2,%4,1), %%tmm6\n\t"
                             "tdpbssd %%tmm6, %%tmm4, %%tmm0\n\t"
                             "tileloadd (%3,%4,1), %%tmm7\n\t"
                             "tdpbssd %%tmm7, %%tmm4, %%tmm1\n\t"
                             "tdpbssd %%tmm6, %%tmm5, %%tmm2\n\t"
                             "tdpbssd %%tmm7, %%tmm5, %%tmm3"
                             :
                             : "r"(xp0), "r"(xp1), "r"(wb0), "r"(wb1), "r"(stride64)
                             : "memory");
            }

            asm volatile("tilestored %%tmm0, (%0,%4,1)\n\t"
                         "tilestored %%tmm1, (%1,%4,1)\n\t"
                         "tilestored %%tmm2, (%2,%4,1)\n\t"
                         "tilestored %%tmm3, (%3,%4,1)"
                         :
                         : "r"(&acc[0][0][0]), "r"(&acc[1][0][0]),
                           "r"(&acc[2][0][0]), "r"(&acc[3][0][0]), "r"(stride64)
                         : "memory");

            if (!is_head) {
                const int next_kb = nb >> 1;
                const int next_col = (nb & 1) * 32;
                for (int r = 0; r < 16; ++r) {
                    __m512i c0 = _mm512_loadu_si512(&acc[0][r][0]);
                    __m512i c1 = _mm512_loadu_si512(&acc[1][r][0]);
                    __m512i c2 = _mm512_loadu_si512(&acc[2][r][0]);
                    __m512i c3 = _mm512_loadu_si512(&acc[3][r][0]);
                    __m128i q0 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c0, v_qmul), bq0), 24));
                    __m128i q1 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c1, v_qmul), bq1), 24));
                    __m128i q2 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c2, v_qmul), bq0), 24));
                    __m128i q3 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c3, v_qmul), bq1), 24));
                    int8_t* dst0 = buf_slot(x_next, next_kb, p, 0, r, next_col);
                    int8_t* dst1 = buf_slot(x_next, next_kb, p, 1, r, next_col);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst0),      q0);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst0 + 16), q1);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst1),      q2);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst1 + 16), q3);
                }
            } else {
                for (int r = 0; r < 16; ++r) {
                    __m512i c0 = _mm512_loadu_si512(&acc[0][r][0]);
                    __m512i c1 = _mm512_loadu_si512(&acc[1][r][0]);
                    __m512i c2 = _mm512_loadu_si512(&acc[2][r][0]);
                    __m512i c3 = _mm512_loadu_si512(&acc[3][r][0]);
                    __m128i q0 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c0, v_qmul), bq0), 24));
                    __m128i q1 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c1, v_qmul), bq1), 24));
                    __m128i q2 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c2, v_qmul), bq0), 24));
                    __m128i q3 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(c3, v_qmul), bq1), 24));
                    int8_t* dst0 = x_next + ((size_t(p) * 2u + 0u) * 16u + size_t(r)) * 32u;
                    int8_t* dst1 = x_next + ((size_t(p) * 2u + 1u) * 16u + size_t(r)) * 32u;
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst0),      q0);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst0 + 16), q1);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst1),      q2);
                    _mm_storeu_si128(reinterpret_cast<__m128i*>(dst1 + 16), q3);
                }
            }
        }
    }
}

__attribute__((target("amx-tile,amx-int8,avx512f,avx512bw,avx512vl")))
void eval_block8_amx(const CpuModel* model,
                     const tpow::PrgMidstate& x_mid,
                     const tpow::DigestMidstate& d_mid,
                     uint64_t unit_base,
                     uint32_t valid_units,
                     WorkerScratch* ws,
                     uint8_t* out_digests) {
    TileCfg cfg{};
    cfg.palette = 1;
    for (int i = 0; i < 8; ++i) {
        cfg.colsb[i] = 64;
        cfg.rows[i]  = 16;
    }
    asm volatile("ldtilecfg (%0)" :: "r"(&cfg) : "memory");

    const int pairs = int((valid_units + 1u) >> 1);
    for (uint32_t u_rel = 0; u_rel < valid_units; ++u_rel) {
        const int p = int(u_rel >> 1), u = int(u_rel & 1u);
        const uint64_t row_base = (unit_base + u_rel) * 16ULL;
        for (int r = 0; r < 16; ++r) {
            uint32_t* dst = reinterpret_cast<uint32_t*>(buf_slot(ws->buf_a, 0, p, u, r));
            uint32_t w0[8], w1[8];
            const uint64_t blk = (row_base + uint64_t(r)) * 2ULL;
            tpow::prg_block_mid(x_mid, blk + 0ULL, w0);
            tpow::prg_block_mid(x_mid, blk + 1ULL, w1);
            for (int k = 0; k < 8; ++k) {
                dst[k]     = tpow::bswap32(w0[k]);
                dst[k + 8] = tpow::bswap32(w1[k]);
            }
        }
    }

    amx_run_layer(ws->buf_a, model->w0,    model->b0_q,    ws->buf_b, ws->acc, 4096, 64,   pairs, false);
    amx_run_layer(ws->buf_b, model->wh[0], model->bh_q[0], ws->buf_a, ws->acc, 4096, 4096, pairs, false);
    amx_run_layer(ws->buf_a, model->wh[1], model->bh_q[1], ws->buf_b, ws->acc, 4096, 4096, pairs, false);
    amx_run_layer(ws->buf_b, model->wh[2], model->bh_q[2], ws->buf_a, ws->acc, 4096, 4096, pairs, false);
    amx_run_layer(ws->buf_a, model->wh[3], model->bh_q[3], ws->buf_b, ws->acc, 4096, 4096, pairs, false);
    amx_run_layer(ws->buf_b, model->w5,    model->b5_q,    &ws->y_head[0][0][0][0], ws->acc, 32, 4096, pairs, true);

    asm volatile("tilerelease" ::: "memory");

    for (uint32_t u_rel = 0; u_rel < valid_units; ++u_rel) {
        const int p = int(u_rel >> 1), u = int(u_rel & 1u);
        tpow::unit_digest_512_mid(
            d_mid,
            unit_base + u_rel,
            reinterpret_cast<const uint32_t*>(&ws->y_head[p][u][0][0]),
            out_digests + size_t(u_rel) * 16u);
    }
}

__attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))
void vnni_run_layer(const int8_t* x_cur,
                    const int8_t* w_packed,
                    const uint32_t* b_vq,
                    int8_t* x_next,
                    int N_out,
                    int K_in,
                    uint32_t valid_units,
                    bool is_head) {
    const int nb_total = N_out >> 5;
    const int kb_total = K_in >> 6;
    const __m512i v_qmul = _mm512_set1_epi32(int32_t(tpow::Q_MUL));
    const __m128i v_80   = _mm_set1_epi8(char(0x80));

    for (int nb = 0; nb < nb_total; ++nb) {
        const int8_t* w_nb = w_packed + size_t(nb) * size_t(kb_total) * 2048u;
        const __m512i bq0 = _mm512_loadu_si512(b_vq + nb * 32);
        const __m512i bq1 = _mm512_loadu_si512(b_vq + nb * 32 + 16);
        const int next_kb  = nb >> 1;
        const int next_col = (nb & 1) * 32;

        for (uint32_t u_rel = 0; u_rel < valid_units; ++u_rel) {
            const int p = int(u_rel >> 1), u = int(u_rel & 1u);
            for (int r0 = 0; r0 < 16; r0 += 8) {
                __m512i acc0[8], acc1[8];
                for (int i = 0; i < 8; ++i) {
                    acc0[i] = _mm512_setzero_si512();
                    acc1[i] = _mm512_setzero_si512();
                }
                for (int kb = 0; kb < kb_total; ++kb) {
                    const uint32_t* xr0 = reinterpret_cast<const uint32_t*>(
                        buf_slot(const_cast<int8_t*>(x_cur), kb, p, u, r0));
                    const int8_t* wb0 = w_nb + size_t(kb) * 2048u;
                    const int8_t* wb1 = wb0 + 1024u;
                    for (int k16 = 0; k16 < 16; ++k16) {
                        const __m512i wv0 = _mm512_loadu_si512(wb0 + k16 * 64);
                        const __m512i wv1 = _mm512_loadu_si512(wb1 + k16 * 64);
                        for (int i = 0; i < 8; ++i) {
                            const __m512i xv = _mm512_set1_epi32(int32_t(xr0[i * 16 + k16]));
                            acc0[i] = _mm512_dpbusd_epi32(acc0[i], xv, wv0);
                            acc1[i] = _mm512_dpbusd_epi32(acc1[i], xv, wv1);
                        }
                    }
                }
                for (int i = 0; i < 8; ++i) {
                    __m128i q0 = _mm512_cvtepi32_epi8(
                        _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc0[i], v_qmul), bq0), 24));
                    __m128i q1 = _mm512_cvtepi32_epi8(
                        _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc1[i], v_qmul), bq1), 24));
                    if (!is_head) {
                        q0 = _mm_xor_si128(q0, v_80);
                        q1 = _mm_xor_si128(q1, v_80);
                        int8_t* dst = buf_slot(x_next, next_kb, p, u, r0 + i, next_col);
                        _mm_storeu_si128(reinterpret_cast<__m128i*>(dst),      q0);
                        _mm_storeu_si128(reinterpret_cast<__m128i*>(dst + 16), q1);
                    } else {
                        int8_t* dst = x_next + ((size_t(p) * 2u + size_t(u)) * 16u + size_t(r0 + i)) * 32u;
                        _mm_storeu_si128(reinterpret_cast<__m128i*>(dst),      q0);
                        _mm_storeu_si128(reinterpret_cast<__m128i*>(dst + 16), q1);
                    }
                }
            }
        }
    }
}

__attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))
void eval_block8_vnni(const CpuModel* model,
                      const tpow::PrgMidstate& x_mid,
                      const tpow::DigestMidstate& d_mid,
                      uint64_t unit_base,
                      uint32_t valid_units,
                      WorkerScratch* ws,
                      uint8_t* out_digests) {
    // Store X0 shifted to unsigned (byte ^ 0x80) directly so vpdpbusd needs no per-k XOR.
    for (uint32_t u_rel = 0; u_rel < valid_units; ++u_rel) {
        const int p = int(u_rel >> 1), u = int(u_rel & 1u);
        const uint64_t row_base = (unit_base + u_rel) * 16ULL;
        for (int r = 0; r < 16; ++r) {
            uint32_t* dst = reinterpret_cast<uint32_t*>(buf_slot(ws->buf_a, 0, p, u, r));
            uint32_t w0[8], w1[8];
            const uint64_t blk = (row_base + uint64_t(r)) * 2ULL;
            tpow::prg_block_mid(x_mid, blk + 0ULL, w0);
            tpow::prg_block_mid(x_mid, blk + 1ULL, w1);
            for (int k = 0; k < 8; ++k) {
                dst[k]     = tpow::bswap32(w0[k]) ^ 0x80808080u;
                dst[k + 8] = tpow::bswap32(w1[k]) ^ 0x80808080u;
            }
        }
    }

    vnni_run_layer(ws->buf_a, model->w0,    model->b0_vq,    ws->buf_b, 4096, 64,   valid_units, false);
    vnni_run_layer(ws->buf_b, model->wh[0], model->bh_vq[0], ws->buf_a, 4096, 4096, valid_units, false);
    vnni_run_layer(ws->buf_a, model->wh[1], model->bh_vq[1], ws->buf_b, 4096, 4096, valid_units, false);
    vnni_run_layer(ws->buf_b, model->wh[2], model->bh_vq[2], ws->buf_a, 4096, 4096, valid_units, false);
    vnni_run_layer(ws->buf_a, model->wh[3], model->bh_vq[3], ws->buf_b, 4096, 4096, valid_units, false);
    vnni_run_layer(ws->buf_b, model->w5,    model->b5_vq,    &ws->y_head[0][0][0][0], 32, 4096, valid_units, true);

    for (uint32_t u_rel = 0; u_rel < valid_units; ++u_rel) {
        const int p = int(u_rel >> 1), u = int(u_rel & 1u);
        tpow::unit_digest_512_mid(
            d_mid,
            unit_base + u_rel,
            reinterpret_cast<const uint32_t*>(&ws->y_head[p][u][0][0]),
            out_digests + size_t(u_rel) * 16u);
    }
}

#endif // __x86_64__

// ── Shared Co-Worker Pool & Dynamic Tail Stealing State ──────────────────────

struct PoolState {
    CpuBackend backend = CpuBackend::None;
    bool has_vnni = false;
    uint64_t chunk_units = kCpuChunk;
    const CpuModel* model = nullptr;
    uint8_t* tail_digests = nullptr; // kMaxCpuUnits * 16 bytes
#if defined(__x86_64__)
    WorkerScratch* scratch[kNumWorkers] = {};
#endif
    std::thread threads[kNumWorkers];

    std::mutex mu;
    std::condition_variable cv_work;
    std::condition_variable cv_done;

    uint64_t run_gen = 0;
    uint64_t done_workers = 0;
    bool dma_queued = false;
    bool dma_ready = false;
    WaitModelFn dma_wait_fn = nullptr;
    void* dma_wait_ctx = nullptr;

    tpow::PrgMidstate x_mid{};
    tpow::DigestMidstate d_mid{};
    uint64_t first_unit = 0;
    uint64_t n_units = 0;
    uint64_t gpu_claimed_end = 0;
    uint64_t cpu_tail = 0;
    bool cpu_stopped = true;
    uint64_t wall_t0_ns = 0;
    uint64_t cpu_t0_ns = 0;
    bool shutdown = false;

    ~PoolState() {
        {
            std::lock_guard<std::mutex> lk(mu);
            shutdown = true;
            cpu_stopped = true;
        }
        cv_work.notify_all();
        for (int i = 0; i < kNumWorkers; ++i) {
            if (threads[i].joinable()) threads[i].join();
        }
    }
};

PoolState P;

#if defined(__x86_64__)
void run_backend_block(int worker_idx, CpuBackend eff_backend, uint64_t u_rel, uint32_t cnt) {
    uint8_t* dst = P.tail_digests + (kMaxCpuUnits - (P.n_units - u_rel)) * 16u;
    if (eff_backend == CpuBackend::Amx) {
        eval_block8_amx(P.model, P.x_mid, P.d_mid, P.first_unit + u_rel, cnt, P.scratch[worker_idx], dst);
        return;
    }
    if (eff_backend == CpuBackend::Vnni) {
        eval_block8_vnni(P.model, P.x_mid, P.d_mid, P.first_unit + u_rel, cnt, P.scratch[worker_idx], dst);
        return;
    }
    (void)worker_idx;
    eval_block8_scalar(P.model, P.x_mid, P.d_mid, P.first_unit + u_rel, cnt, dst);
}

void worker_loop(int worker_idx) {
    CpuBackend my_backend = P.backend;
#if defined(__x86_64__) && defined(__linux__)
    if (my_backend == CpuBackend::Amx) {
        unsigned long perm = 0;
        if (syscall(SYS_arch_prctl, 0x1023, 18) != 0 &&
            (syscall(SYS_arch_prctl, 0x1022, &perm) != 0 || ((perm >> 18) & 1UL) == 0UL)) {
            my_backend = P.has_vnni ? CpuBackend::Vnni : CpuBackend::None;
        }
    }
#endif
    const uint64_t chunk_sz = (my_backend == CpuBackend::Vnni) ? 2ULL : P.chunk_units;
    uint64_t my_gen = 0;
    for (;;) {
        WaitModelFn local_wait = nullptr;
        void* local_ctx = nullptr;
        {
            std::unique_lock<std::mutex> lk(P.mu);
            P.cv_work.wait(lk, [&] { return P.run_gen > my_gen || P.shutdown; });
            if (P.shutdown) return;
            my_gen = P.run_gen;
            if (!P.dma_ready) {
                P.cv_work.wait(lk, [&] { return P.dma_queued || P.cpu_stopped || P.shutdown; });
                if (P.shutdown) return;
                if (!P.cpu_stopped && !P.dma_ready && worker_idx == 0) {
                    local_wait = P.dma_wait_fn;
                    local_ctx  = P.dma_wait_ctx;
                }
            }
        }

        if (local_wait != nullptr) {
            const bool ok = local_wait(local_ctx);
            std::lock_guard<std::mutex> lk(P.mu);
            if (!ok) P.cpu_stopped = true;
            P.dma_ready = true;
            P.cv_work.notify_all();
        } else {
            std::unique_lock<std::mutex> lk(P.mu);
            P.cv_work.wait(lk, [&] { return P.dma_ready || P.cpu_stopped || P.shutdown; });
            if (P.shutdown) return;
        }

        // Dynamic tail-stealing loop gated by strict kernel CPU-core budget.
        for (;;) {
            if (my_backend == CpuBackend::None) {
                std::lock_guard<std::mutex> lk(P.mu);
                P.cpu_stopped = true;
                break;
            }
            bool over_budget = false;
            {
                const uint64_t dt_wall = monotonic_ns() - P.wall_t0_ns;
                const uint64_t dt_cpu  = process_cpu_ns() - P.cpu_t0_ns;
                // 1.82-core rate + 24 ms startup burst bucket (~1.823 cores on 7.2 s trial, << 2.00 cap).
                const uint64_t budget  = uint64_t(kMaxCpuCores * double(dt_wall)) + 24000000ULL;
                if (dt_cpu + 8000000ULL > budget) over_budget = true;
            }
            if (over_budget) {
                {
                    std::lock_guard<std::mutex> lk(P.mu);
                    if (P.cpu_stopped) break;
                }
                std::this_thread::sleep_for(std::chrono::microseconds(600));
                continue;
            }

            uint64_t chunk_rel = 0;
            {
                std::lock_guard<std::mutex> lk(P.mu);
                if (P.cpu_stopped || P.shutdown) break;
                const uint64_t rem = P.cpu_tail - P.gpu_claimed_end;
                const uint64_t stolen = P.n_units - P.cpu_tail;
                if (rem < chunk_sz || stolen + chunk_sz > kMaxCpuUnits) {
                    P.cpu_stopped = true;
                    break;
                }
                P.cpu_tail -= chunk_sz;
                chunk_rel = P.cpu_tail;
            }
            run_backend_block(worker_idx, my_backend, chunk_rel, uint32_t(chunk_sz));
        }

        {
            std::lock_guard<std::mutex> lk(P.mu);
            ++P.done_workers;
            if (P.done_workers == kNumWorkers) P.cv_done.notify_all();
        }
    }
}

bool run_live_self_test(CpuModel* model_buf, CpuBackend cand, uint64_t* out_ns_per_unit) {
    if (!model_buf || cand == CpuBackend::None) return false;
    // Populate deterministic test weights & biases including -128/+127 extremes.
    auto pack_layer = [](int8_t* dst, int N_out, int K_in, const std::vector<int8_t>& raw) {
        for (int j = 0; j < N_out; ++j) {
            for (int k = 0; k < K_in; ++k) {
                const int nb = j >> 5, half = (j >> 4) & 1, n16 = j & 15;
                const int kb = k >> 6, k16 = (k >> 2) & 15, b4 = k & 3;
                const size_t idx = ((((size_t(nb) * size_t(K_in >> 6) + size_t(kb)) * 2u + size_t(half)) * 16u +
                                     size_t(k16)) * 16u + size_t(n16)) * 4u + size_t(b4);
                dst[idx] = raw[size_t(j) * size_t(K_in) + size_t(k)];
            }
        }
    };
    auto fill_biases = [](const std::vector<int8_t>& w, int N_out, int K_in,
                          uint32_t* b_q, uint32_t* b_vq, uint32_t salt) {
        for (int j = 0; j < N_out; ++j) {
            int32_t wsum = 0;
            for (int k = 0; k < K_in; ++k) wsum += int32_t(w[size_t(j) * size_t(K_in) + size_t(k)]);
            const uint32_t b_raw = (uint32_t(j) * 0x01010193u) ^ salt;
            b_q[j]  = b_raw * tpow::Q_MUL;
            b_vq[j] = b_q[j] - uint32_t(128 * wsum) * tpow::Q_MUL;
        }
    };
    auto gen_w = [](int N_out, int K_in, uint32_t seed_v) {
        std::vector<int8_t> raw(size_t(N_out) * size_t(K_in));
        uint64_t s = seed_v;
        for (size_t i = 0; i < raw.size(); ++i) {
            s = s * 6364136223846793005ULL + 1442695040888963407ULL;
            raw[i] = int8_t(uint8_t(s >> 56));
        }
        for (int k = 0; k < K_in; ++k) {
            raw[k] = -128;
            if (N_out > 1) raw[size_t(K_in) + size_t(k)] = 127;
        }
        return raw;
    };

    {
        auto w = gen_w(4096, 64, 101);
        pack_layer(model_buf->w0, 4096, 64, w);
        fill_biases(w, 4096, 64, model_buf->b0_q, model_buf->b0_vq, 0x11111111u);
    }
    for (int l = 0; l < 4; ++l) {
        auto w = gen_w(4096, 4096, uint32_t(202 + l));
        pack_layer(model_buf->wh[l], 4096, 4096, w);
        fill_biases(w, 4096, 4096, model_buf->bh_q[l], model_buf->bh_vq[l], uint32_t(0x22222222u + l));
    }
    {
        auto w = gen_w(32, 4096, 303);
        pack_layer(model_buf->w5, 32, 4096, w);
        fill_biases(w, 32, 4096, model_buf->b5_q, model_buf->b5_vq, 0x33333333u);
    }

    uint8_t seed[32];
    for (int i = 0; i < 32; ++i) seed[i] = uint8_t(i ^ 0x5Au);
    const tpow::SeedWords sw = tpow::seed_words(seed);
    const tpow::PrgMidstate x_mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    const tpow::DigestMidstate d_mid = tpow::make_digest_midstate(sw);

    WorkerScratch* ws = nullptr;
    if (posix_memalign(reinterpret_cast<void**>(&ws), 64, sizeof(WorkerScratch)) != 0 || !ws) {
        return false;
    }
    std::memset(ws, 0, sizeof(WorkerScratch));

    uint8_t ref_dig[10 * 16]{};
    uint8_t tst_dig[10 * 16]{};
    eval_block8_scalar(model_buf, x_mid, d_mid, 0ULL, 8u, ref_dig);
    eval_block8_scalar(model_buf, x_mid, d_mid, 8ULL, 2u, ref_dig + 8 * 16);
    if (cand == CpuBackend::Amx) {
        eval_block8_amx(model_buf, x_mid, d_mid, 0ULL, 8u, ws, tst_dig);
        eval_block8_amx(model_buf, x_mid, d_mid, 8ULL, 2u, ws, tst_dig + 8 * 16);
    } else {
        eval_block8_vnni(model_buf, x_mid, d_mid, 0ULL, 8u, ws, tst_dig);
        eval_block8_vnni(model_buf, x_mid, d_mid, 8ULL, 2u, ws, tst_dig + 8 * 16);
    }
    const bool ok = std::memcmp(ref_dig, tst_dig, sizeof(ref_dig)) == 0;
    if (ok && out_ns_per_unit) {
        const uint64_t t0 = monotonic_ns();
        if (cand == CpuBackend::Amx) {
            eval_block8_amx(model_buf, x_mid, d_mid, 0ULL, 8u, ws, tst_dig);
        } else {
            eval_block8_vnni(model_buf, x_mid, d_mid, 0ULL, 8u, ws, tst_dig);
        }
        const uint64_t t1 = monotonic_ns();
        *out_ns_per_unit = (t1 - t0) / 8ULL;
    }
    std::free(ws);
    return ok;
}
#endif // __x86_64__

} // namespace

void eval_block8_scalar(const CpuModel* model,
                        const tpow::PrgMidstate& x_mid,
                        const tpow::DigestMidstate& d_mid,
                        uint64_t unit_base,
                        uint32_t valid_units,
                        uint8_t* out_digests) {
    std::vector<int8_t> cur(4096), nxt(4096);
    std::vector<int8_t> y(32 * 16);
    for (uint32_t u_rel = 0; u_rel < valid_units; ++u_rel) {
        const uint64_t u_global = unit_base + u_rel;
        for (int r = 0; r < 16; ++r) {
            uint32_t w0[8], w1[8];
            const uint64_t blk = (u_global * 16ULL + uint64_t(r)) * 2ULL;
            tpow::prg_block_mid(x_mid, blk + 0ULL, w0);
            tpow::prg_block_mid(x_mid, blk + 1ULL, w1);
            int8_t x0[64];
            for (int i = 0; i < 8; ++i) {
                const uint32_t a = tpow::bswap32(w0[i]), b = tpow::bswap32(w1[i]);
                std::memcpy(x0 + i * 4,      &a, 4);
                std::memcpy(x0 + 32 + i * 4, &b, 4);
            }
            // L0: 4096 x 64
            for (int j = 0; j < 4096; ++j) {
                int32_t acc = 0;
                for (int k = 0; k < 64; ++k) {
                    acc += int32_t(x0[k]) * int32_t(unpack_w_at(model->w0, 64, j, k));
                }
                cur[j] = int8_t(uint8_t((uint32_t(acc) * tpow::Q_MUL + model->b0_q[j]) >> 24));
            }
            // L1..L4: 4096 x 4096
            for (int l = 0; l < 4; ++l) {
                for (int j = 0; j < 4096; ++j) {
                    int32_t acc = 0;
                    for (int k = 0; k < 4096; ++k) {
                        acc += int32_t(cur[k]) * int32_t(unpack_w_at(model->wh[l], 4096, j, k));
                    }
                    nxt[j] = int8_t(uint8_t((uint32_t(acc) * tpow::Q_MUL + model->bh_q[l][j]) >> 24));
                }
                cur.swap(nxt);
            }
            // L5: 32 x 4096
            for (int j = 0; j < 32; ++j) {
                int32_t acc = 0;
                for (int k = 0; k < 4096; ++k) {
                    acc += int32_t(cur[k]) * int32_t(unpack_w_at(model->w5, 4096, j, k));
                }
                y[r * 32 + j] = int8_t(uint8_t((uint32_t(acc) * tpow::Q_MUL + model->b5_q[j]) >> 24));
            }
        }
        tpow::unit_digest_512_mid(
            d_mid, u_global, reinterpret_cast<const uint32_t*>(y.data()),
            out_digests + size_t(u_rel) * 16u);
    }
}

bool cpu_worker_init(CpuModel* model_buf) {
#if !defined(__x86_64__)
    (void)model_buf;
    P.backend = CpuBackend::None;
    return false;
#else
    if (!model_buf) return false;
    P.model = model_buf;

    uint64_t ns_per_unit = 0;
    const bool vnni_ok = cpu_has_avx512_vnni();
    P.has_vnni = vnni_ok;
    CpuBackend chosen = CpuBackend::None;
    if (cpu_has_amx_int8() && run_live_self_test(model_buf, CpuBackend::Amx, &ns_per_unit)) {
        chosen = CpuBackend::Amx;
    } else if (vnni_ok && run_live_self_test(model_buf, CpuBackend::Vnni, &ns_per_unit)) {
        chosen = CpuBackend::Vnni;
    }
    if (chosen == CpuBackend::None || ns_per_unit > 8640000ULL) {
        P.backend = CpuBackend::None;
        return false;
    }
    P.chunk_units = (chosen == CpuBackend::Amx) ? 8ULL : 2ULL;

    if (posix_memalign(reinterpret_cast<void**>(&P.tail_digests), 64, kMaxCpuUnits * 16u) != 0) {
        P.backend = CpuBackend::None;
        return false;
    }
    for (int i = 0; i < kNumWorkers; ++i) {
        if (posix_memalign(reinterpret_cast<void**>(&P.scratch[i]), 64, sizeof(WorkerScratch)) != 0) {
            P.backend = CpuBackend::None;
            return false;
        }
        std::memset(P.scratch[i], 0, sizeof(WorkerScratch));
    }

    P.backend = chosen;
    for (int i = 0; i < kNumWorkers; ++i) {
        P.threads[i] = std::thread(worker_loop, i);
    }
    return true;
#endif
}

void cpu_worker_reset_run(const tpow::SeedWords& sw,
                          const tpow::DigestMidstate& dmid,
                          uint64_t first_unit,
                          uint64_t n_units,
                          unsigned initial_gpu_claimed) {
    std::lock_guard<std::mutex> lk(P.mu);
    P.wall_t0_ns = monotonic_ns();
    P.cpu_t0_ns  = process_cpu_ns();
    P.x_mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    P.d_mid = dmid;
    P.first_unit = first_unit;
    P.n_units = n_units;
    P.gpu_claimed_end = initial_gpu_claimed;
    P.cpu_tail = n_units;
    P.cpu_stopped = false;
    P.dma_queued = false;
    P.dma_ready = false;
    P.dma_wait_fn = nullptr;
    P.dma_wait_ctx = nullptr;
    P.done_workers = 0;
}

void cpu_worker_notify_dma_queued(WaitModelFn wait_fn, void* wait_ctx) {
    std::lock_guard<std::mutex> lk(P.mu);
    P.dma_wait_fn = wait_fn;
    P.dma_wait_ctx = wait_ctx;
    P.dma_queued = true;
    ++P.run_gen;
    P.cv_work.notify_all();
}

unsigned cpu_worker_claim_gpu_batch(unsigned max_batch_units, uint64_t* out_offset) {
    constexpr uint64_t kGrid = 12672ULL;
    std::lock_guard<std::mutex> lk(P.mu);
    const uint64_t rem = P.cpu_tail - P.gpu_claimed_end;
    *out_offset = P.gpu_claimed_end;
    if (rem == 0) {
        P.cpu_stopped = true;
        return 0;
    }
    uint64_t claim = uint64_t(max_batch_units);
    if (claim >= 16ULL * kGrid) {
        const uint64_t stop_thresh = (P.backend == CpuBackend::Amx) ? (kGrid + 1536ULL) : (4ULL * kGrid);
        if (rem <= stop_thresh) {
            P.cpu_stopped = true;
            P.gpu_claimed_end = P.cpu_tail;
            return unsigned(rem);
        }
        if (P.backend == CpuBackend::Amx && rem <= 8ULL * kGrid) {
            claim = kGrid;
        } else if (rem <= 2ULL * uint64_t(max_batch_units)) {
            claim = 4ULL * kGrid;
        }
    }
    if (rem <= claim) {
        P.cpu_stopped = true;
        P.gpu_claimed_end = P.cpu_tail;
        return unsigned(rem);
    }
    P.gpu_claimed_end += claim;
    return unsigned(claim);
}

uint64_t cpu_worker_finish_and_get_tail(const uint8_t** out_digests) {
    std::unique_lock<std::mutex> lk(P.mu);
    P.cpu_stopped = true;
    P.cv_work.notify_all();
    P.cv_done.wait(lk, [] { return P.done_workers == kNumWorkers; });
    const uint64_t tail_cnt = P.n_units - P.cpu_tail;
    *out_digests = P.tail_digests + (kMaxCpuUnits - tail_cnt) * 16u;
    return tail_cnt;
}

} // namespace tpow_cpu
