#include "amx_policy.h"
#include "tpow_device.cuh"

#if defined(__linux__) && defined(__x86_64__) && !defined(T8_EMULATE) && \
    ((defined(__GNUC__) && __GNUC__ >= 11) || (defined(__clang__) && __clang_major__ >= 15))
#define T8_NATIVE 1
#include <cpuid.h>
#include <immintrin.h>
#else
#define T8_NATIVE 0
#endif

#if defined(T8_EMULATE) && defined(__ARM_FEATURE_DOTPROD)
#include <arm_neon.h>
#endif
#if T8_NATIVE || defined(T8_EMULATE)
#ifndef T8_FREESTANDING
#include <pthread.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>
#if T8_NATIVE
#include <sched.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#if defined(TPOW_AMX_BENCH) && defined(TPOW_PERF)
#include <linux/perf_event.h>
#endif
#endif
#endif

#if T8_NATIVE
// SHA extensions compute the same SHA-256 words as the scalar helpers.
// Include only in the x86 host translation unit, after tpow_device.cuh.
namespace amx_sha {

#define AMX_HASH __attribute__((target("sha,ssse3")))

struct State {
    __m128i abef, cdgh;
};

AMX_HASH inline State initial() {
    return {_mm_setr_epi32(0x9b05688cu, 0x510e527fu, 0xbb67ae85u, 0x6a09e667u),
            _mm_setr_epi32(0x5be0cd19u, 0x1f83d9abu, 0xa54ff53au, 0x3c6ef372u)};
}

AMX_HASH inline __m128i byteswap(__m128i a) {
    return _mm_shuffle_epi8(a, _mm_setr_epi8(3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12));
}

// Each input register holds four consecutive big-endian SHA words.
AMX_HASH inline void block(State& s, __m128i a, __m128i b, __m128i c, __m128i d) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    __m128i w[4] = {a, b, c, d};
    __m128i abef = s.abef, cdgh = s.cdgh;
    #pragma GCC unroll 16
    for (int t = 0; t < 16; ++t) {
        const int i = t & 3;
        if (t >= 4) {
            __m128i x = _mm_sha256msg1_epu32(w[i], w[(i+1)&3]);
            x = _mm_add_epi32(x, _mm_alignr_epi8(w[(i+3)&3], w[(i+2)&3], 4));
            w[i] = _mm_sha256msg2_epu32(x, w[(i+3)&3]);
        }
        const auto k = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
        const auto wk = _mm_add_epi32(w[i], k);
        cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk);
        abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk, 8));
    }
    s.abef = _mm_add_epi32(s.abef, abef);
    s.cdgh = _mm_add_epi32(s.cdgh, cdgh);
}

AMX_HASH inline __m128i load(const uint32_t* p) {
    return _mm_loadu_si128(reinterpret_cast<const __m128i*>(p));
}

AMX_HASH inline void write16(uint8_t* out, __m128i words) {
    // Registers contain D,C,B,A (or H,G,F,E), least-significant lane first.
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out),
                     _mm_shuffle_epi8(words, _mm_setr_epi8(15,14,13,12,11,10,9,8,7,6,5,4,3,2,1,0)));
}

AMX_HASH inline void prg(const tpow::PrgMidstate& prefix, uint64_t ctr, uint8_t* out) {
    State s = initial();
    block(s, load(prefix.w), load(prefix.w + 4),
          _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr))),
          _mm_setr_epi32(tpow::bswap32(uint32_t(ctr >> 32)), 0x80000000u, 0, 52 * 8));
    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
    write16(out + 16, _mm_unpacklo_epi64(s.cdgh, s.abef));
}

// 10-round midstate + 2-way interleaved pure-SSE SHA-NI PRG (zero AVX/ZMM state touched).
struct alignas(16) PrgShaMid {
    uint32_t w0[4], w1[4], w0_msg1[4];
    uint32_t abef_r10[4], cdgh_r10[4];
    uint32_t m8, m9, m10, pad;
};

AMX_HASH __attribute__((noinline))
PrgShaMid make_prg_sha_mid(const tpow::PrgMidstate& prefix) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    PrgShaMid r{};
    __m128i w0 = load(prefix.w);
    __m128i w1 = load(prefix.w + 4);
    __m128i w0m1 = _mm_sha256msg1_epu32(w0, w1);
    r.m8 = prefix.w[8]; r.m9 = prefix.w[9]; r.m10 = prefix.w[10];
    State s = initial();
    __m128i abef = s.abef, cdgh = s.cdgh;
    __m128i wk0 = _mm_add_epi32(w0, _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 0)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk0);
    abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk0, 8));
    __m128i wk1 = _mm_add_epi32(w1, _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk1);
    abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk1, 8));
    __m128i wk2 = _mm_add_epi32(_mm_setr_epi32(r.m8, r.m9, r.m10, 0),
                                _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 8)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk2);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w0), w0);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w1), w1);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w0_msg1), w0m1);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.abef_r10), abef);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.cdgh_r10), cdgh);
    return r;
}

template<bool Xor80>
AMX_HASH inline void prg2_inline(const PrgShaMid& mid, uint64_t ctr0, uint64_t ctr1, uint8_t* out0, uint8_t* out1) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    const __m128i mw0 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w0));
    const __m128i mw1 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w1));
    const __m128i mw0m1 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w0_msg1));
    __m128i wa[4] = {
        mw0, mw1,
        _mm_setr_epi32(mid.m8, mid.m9, mid.m10, tpow::bswap32(uint32_t(ctr0))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr0 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i wb[4] = {
        mw0, mw1,
        _mm_setr_epi32(mid.m8, mid.m9, mid.m10, tpow::bswap32(uint32_t(ctr1))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr1 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i abef_a = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.abef_r10));
    __m128i cdgh_a = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.cdgh_r10));
    __m128i abef_b = abef_a, cdgh_b = cdgh_a;
    {
        const __m128i k2 = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 8));
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(_mm_add_epi32(wa[2], k2), 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(_mm_add_epi32(wb[2], k2), 8));
    }
    {
        const __m128i k3 = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 12));
        __m128i wka = _mm_add_epi32(wa[3], k3), wkb = _mm_add_epi32(wb[3], k3);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    {
        wa[0] = _mm_sha256msg2_epu32(_mm_add_epi32(mw0m1, _mm_alignr_epi8(wa[3], wa[2], 4)), wa[3]);
        wb[0] = _mm_sha256msg2_epu32(_mm_add_epi32(mw0m1, _mm_alignr_epi8(wb[3], wb[2], 4)), wb[3]);
        const __m128i k4 = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 16));
        __m128i wka = _mm_add_epi32(wa[0], k4), wkb = _mm_add_epi32(wb[0], k4);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    #pragma GCC unroll 11
    for (int t = 5; t < 16; ++t) {
        const int i = t & 3, ip1 = (i + 1) & 3, ip2 = (i + 2) & 3, ip3 = (i + 3) & 3;
        wa[i] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wa[i], wa[ip1]), _mm_alignr_epi8(wa[ip3], wa[ip2], 4)), wa[ip3]);
        wb[i] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wb[i], wb[ip1]), _mm_alignr_epi8(wb[ip3], wb[ip2], 4)), wb[ip3]);
        const __m128i kt = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
        __m128i wka = _mm_add_epi32(wa[i], kt), wkb = _mm_add_epi32(wb[i], kt);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    const State iv = initial();
    abef_a = _mm_add_epi32(iv.abef, abef_a); cdgh_a = _mm_add_epi32(iv.cdgh, cdgh_a);
    abef_b = _mm_add_epi32(iv.abef, abef_b); cdgh_b = _mm_add_epi32(iv.cdgh, cdgh_b);
    const __m128i shuf = _mm_setr_epi8(15,14,13,12, 11,10,9,8, 7,6,5,4, 3,2,1,0);
    __m128i a0 = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh_a, abef_a), shuf);
    __m128i a1 = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh_a, abef_a), shuf);
    __m128i b0 = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh_b, abef_b), shuf);
    __m128i b1 = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh_b, abef_b), shuf);
    if constexpr (Xor80) {
        const __m128i x80 = _mm_set1_epi8(char(0x80));
        a0 = _mm_xor_si128(a0, x80); a1 = _mm_xor_si128(a1, x80);
        b0 = _mm_xor_si128(b0, x80); b1 = _mm_xor_si128(b1, x80);
    }
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out0), a0);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out0 + 16), a1);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out1), b0);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out1 + 16), b1);
}

AMX_HASH __attribute__((noinline))
void gen_16x64(const PrgShaMid& mw, unsigned row_base, unsigned stripes, unsigned k64, uint32_t* out16x16) {
    for (unsigned r = 0; r < 16; ++r) {
        const uint64_t c0 = uint64_t(row_base + r) * stripes + uint64_t(k64) * 2ull;
        uint8_t* dst = reinterpret_cast<uint8_t*>(out16x16 + r * 16);
        prg2_inline<false>(mw, c0, c0 + 1ull, dst, dst + 32);
    }
}

AMX_HASH __attribute__((noinline))
void gen_biases_16(const PrgShaMid& mb, unsigned j0, uint32_t* out16) {
    const uint64_t bc = uint64_t(j0) / 8ull;
    uint8_t* dst = reinterpret_cast<uint8_t*>(out16);
    prg2_inline<false>(mb, bc, bc + 1ull, dst, dst + 32);
}

AMX_HASH __attribute__((noinline))
void gen_x0_xor80(const PrgShaMid& xsha, uint64_t first_unit, unsigned n_units, uint8_t* out) {
    for (unsigned i = 0; i < n_units * 32u; i += 2) {
        const uint64_t ctr = first_unit * 32ull + i;
        prg2_inline<true>(xsha, ctr, ctr + 1ull, out + size_t(i) * 32u, out + size_t(i + 1u) * 32u);
    }
}

AMX_HASH inline void digest(const tpow::DigestMidstate& prefix, uint64_t unit,
                            const uint32_t* y, uint8_t* out) {
    State s = initial();
    block(s, load(prefix.w), load(prefix.w + 4),
          _mm_setr_epi32(prefix.w[8], prefix.w[9], tpow::bswap32(uint32_t(unit)),
                         tpow::bswap32(uint32_t(unit >> 32))),
          byteswap(load(y)));
    y += 4;
    for (int i = 0; i < 7; ++i, y += 16)
        block(s, byteswap(load(y)), byteswap(load(y + 4)), byteswap(load(y + 8)), byteswap(load(y + 12)));
    block(s, byteswap(load(y)), byteswap(load(y + 4)), byteswap(load(y + 8)),
          _mm_setr_epi32(0x80000000u, 0, 0, 560 * 8));
    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
}

// 8-round midstate + 2-way interleaved pure-SSE SHA-NI unit digest (rsp_vec=0, vzeroupper=0).
struct alignas(16) DigestShaMid {
    uint32_t w0[4], w1[4], w0_msg1[4];
    uint32_t abef_r8[4], cdgh_r8[4];
    uint32_t m8, m9, pad0, pad1;
};

AMX_HASH __attribute__((noinline))
DigestShaMid make_digest_sha_mid(const tpow::DigestMidstate& m) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    DigestShaMid r{};
    __m128i w0 = load(m.w);
    __m128i w1 = load(m.w + 4);
    __m128i w0m1 = _mm_sha256msg1_epu32(w0, w1);
    r.m8 = m.w[8]; r.m9 = m.w[9];
    State s = initial();
    __m128i abef = s.abef, cdgh = s.cdgh;
    __m128i wk0 = _mm_add_epi32(w0, _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 0)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk0);
    abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk0, 8));
    __m128i wk1 = _mm_add_epi32(w1, _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk1);
    abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk1, 8));
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w0), w0);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w1), w1);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w0_msg1), w0m1);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.abef_r8), abef);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.cdgh_r8), cdgh);
    return r;
}

AMX_HASH inline void block2(__m128i& abef_a, __m128i& cdgh_a, __m128i& abef_b, __m128i& cdgh_b,
                            __m128i wa0, __m128i wa1, __m128i wa2, __m128i wa3,
                            __m128i wb0, __m128i wb1, __m128i wb2, __m128i wb3) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    __m128i wa[4] = {wa0, wa1, wa2, wa3}, wb[4] = {wb0, wb1, wb2, wb3};
    __m128i sa0 = abef_a, sc0 = cdgh_a, sb0 = abef_b, sd0 = cdgh_b;
    #pragma GCC unroll 16
    for (int t = 0; t < 16; ++t) {
        const int i = t & 3;
        if (t >= 4) {
            wa[i] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wa[i], wa[(i+1)&3]),
                                                       _mm_alignr_epi8(wa[(i+3)&3], wa[(i+2)&3], 4)), wa[(i+3)&3]);
            wb[i] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wb[i], wb[(i+1)&3]),
                                                       _mm_alignr_epi8(wb[(i+3)&3], wb[(i+2)&3], 4)), wb[(i+3)&3]);
        }
        const __m128i k = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
        __m128i wka = _mm_add_epi32(wa[i], k), wkb = _mm_add_epi32(wb[i], k);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    abef_a = _mm_add_epi32(sa0, abef_a); cdgh_a = _mm_add_epi32(sc0, cdgh_a);
    abef_b = _mm_add_epi32(sb0, abef_b); cdgh_b = _mm_add_epi32(sd0, cdgh_b);
}

AMX_HASH __attribute__((noinline))
void digest_batch_sha2(const DigestShaMid& mid, const tpow::DigestMidstate& raw_mid,
                       uint64_t first_u, unsigned count, const uint32_t* head_base, uint8_t* out_base) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    const State iv = initial();
    unsigned i = 0;
    for (; i + 1u < count; i += 2u) {
        const uint64_t u0 = first_u + i, u1 = first_u + i + 1u;
        const uint32_t* ya = head_base + size_t(i) * 128u;
        const uint32_t* yb = head_base + size_t(i + 1u) * 128u;
        __m128i wa[4] = {
            _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w0)),
            _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w1)),
            _mm_setr_epi32(mid.m8, mid.m9, tpow::bswap32(uint32_t(u0)), tpow::bswap32(uint32_t(u0 >> 32))),
            byteswap(load(ya))
        };
        __m128i wb[4] = {
            wa[0], wa[1],
            _mm_setr_epi32(mid.m8, mid.m9, tpow::bswap32(uint32_t(u1)), tpow::bswap32(uint32_t(u1 >> 32))),
            byteswap(load(yb))
        };
        __m128i abef_a = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.abef_r8));
        __m128i cdgh_a = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.cdgh_r8));
        __m128i abef_b = abef_a, cdgh_b = cdgh_a;
        const __m128i mw0m1 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w0_msg1));
        #pragma GCC unroll 14
        for (int t = 2; t < 16; ++t) {
            const int k = t & 3;
            if (t == 4) {
                wa[0] = _mm_sha256msg2_epu32(_mm_add_epi32(mw0m1, _mm_alignr_epi8(wa[3], wa[2], 4)), wa[3]);
                wb[0] = _mm_sha256msg2_epu32(_mm_add_epi32(mw0m1, _mm_alignr_epi8(wb[3], wb[2], 4)), wb[3]);
            } else if (t > 4) {
                wa[k] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wa[k], wa[(k+1)&3]),
                                                           _mm_alignr_epi8(wa[(k+3)&3], wa[(k+2)&3], 4)), wa[(k+3)&3]);
                wb[k] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wb[k], wb[(k+1)&3]),
                                                           _mm_alignr_epi8(wb[(k+3)&3], wb[(k+2)&3], 4)), wb[(k+3)&3]);
            }
            const __m128i kt = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
            __m128i wka = _mm_add_epi32(wa[k], kt), wkb = _mm_add_epi32(wb[k], kt);
            cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
            cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
            abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
            abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
        }
        abef_a = _mm_add_epi32(iv.abef, abef_a); cdgh_a = _mm_add_epi32(iv.cdgh, cdgh_a);
        abef_b = _mm_add_epi32(iv.abef, abef_b); cdgh_b = _mm_add_epi32(iv.cdgh, cdgh_b);
        ya += 4; yb += 4;
        for (int blk = 0; blk < 7; ++blk, ya += 16, yb += 16) {
            block2(abef_a, cdgh_a, abef_b, cdgh_b,
                   byteswap(load(ya + 0)), byteswap(load(ya + 4)), byteswap(load(ya + 8)), byteswap(load(ya + 12)),
                   byteswap(load(yb + 0)), byteswap(load(yb + 4)), byteswap(load(yb + 8)), byteswap(load(yb + 12)));
        }
        const __m128i pad = _mm_setr_epi32(0x80000000u, 0, 0, 560 * 8);
        block2(abef_a, cdgh_a, abef_b, cdgh_b,
               byteswap(load(ya + 0)), byteswap(load(ya + 4)), byteswap(load(ya + 8)), pad,
               byteswap(load(yb + 0)), byteswap(load(yb + 4)), byteswap(load(yb + 8)), pad);
        write16(out_base + size_t(i) * 16u,      _mm_unpackhi_epi64(cdgh_a, abef_a));
        write16(out_base + size_t(i + 1u) * 16u, _mm_unpackhi_epi64(cdgh_b, abef_b));
    }
    if (i < count) {
        digest(raw_mid, first_u + i, head_base + size_t(i) * 128u, out_base + size_t(i) * 16u);
    }
}

#undef AMX_HASH
} // namespace amx_sha

#endif
namespace amx {
namespace {
constexpr unsigned grain=policy::grain;
#ifdef TPOW_AMX_BENCH
Plan plan=defaults;
constexpr unsigned max_job=24, max_batch=8;
constexpr int max_threads=threads;
Mode mode=Mode::exact;
int allowed=0;
#else
constexpr Plan plan=defaults;
constexpr unsigned max_job=(defaults.big+1)&~1u, max_batch=defaults.batch;
constexpr int max_threads=threads;
struct Profile { uint64_t part[5]; };
#endif
template<bool active> inline uint64_t tick() {
    if constexpr(!active) return 0;
#if T8_NATIVE
    unsigned a,d;
    asm volatile("lfence; rdtsc; lfence" : "=a"(a),"=d"(d) :: "memory");
    return uint64_t(d)<<32|a;
#else
    timespec t{}; clock_gettime(CLOCK_MONOTONIC,&t);
    return uint64_t(t.tv_sec)*1000000000ull+t.tv_nsec;
#endif
}
constexpr int rows=16*max_job;

// All shared state accessed by multiple workers uses acquire/release.
// Use the compiler primitives so the worker also builds freestanding.
template<class T> struct Atomic {
    T x{};
    T load() const { return __atomic_load_n(&x,__ATOMIC_ACQUIRE); }
    void store(T v) { __atomic_store_n(&x,v,__ATOMIC_RELEASE); }
    bool claim(T& expected,T value) {
        return __atomic_compare_exchange_n(&x,&expected,value,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE);
    }
};
struct alignas(64) Scratch {
    union {
        int8_t buf[max_batch+1][rows*width];
        alignas(64) uint8_t vnni_buf[2u * (96u * 16u * width)]; // 12 MiB 2-page ping-pong arena for 96-unit VNNI claims
    };
    alignas(64) uint32_t head[(max_job > 15u ? max_job : 15u) * 128];
    alignas(64) uint32_t row_corr[96u * 16u];      // 6 KiB L1-hot input -128*sum(A_s8) correction
    alignas(64) uint32_t row_corr_next[96u * 16u]; // 6 KiB L1-hot stripe-fused output row_corr accumulator
    int32_t sums[2][32*32];
};
struct alignas(64) Args {
    bool reverse;
    int cpu;
    unsigned id, physical;
    Atomic<unsigned> phase;
    uint64_t cost;
    Profile stats;
    Scratch batch;
};
struct Job { unsigned delta,count; };
Args args[max_threads];
pthread_t pool[max_threads];
int active;
const Model* model;
Model* mutable_model;
tpow::SeedWords cpu_seed;
bool do_cpu_pack;
bool vnni_mode;
bool vnni_split_ccd;
tpow::PrgMidstate inputs;
#if T8_NATIVE
amx_sha::PrgShaMid inputs_sha;
amx_sha::DigestShaMid digest_sha;
#endif
tpow::DigestMidstate digest;
uint64_t end_unit, wall_start, cpu_start, deadline;
unsigned capacity;
bool unlimited;
alignas(64) Atomic<bool> stop, closing, approaching;
#if TPOW_LATE_JOIN
alignas(64) Atomic<unsigned> drain_stage;
alignas(64) Atomic<uint64_t> eta_end_ns;
#endif
unsigned vnni_claim0 = 24u;
constexpr unsigned kLockBit = 0x80000000u;
alignas(64) Atomic<unsigned> next;
alignas(64) Atomic<unsigned> claim_limit;
alignas(64) Atomic<bool> tail_locked;
#if T8_NATIVE && TPOW_VNNI_SUFFIX
constexpr unsigned kPipeSlots = 2u;
constexpr unsigned kPipeMask  = kPipeSlots - 1u;
constexpr unsigned kPipeMaxU  = 15u;
struct alignas(64) VnniPipeSlot {
    alignas(64) uint8_t  y2[kPipeMaxU * 16u * width];
    alignas(64) uint32_t rc2[kPipeMaxU * 16u];
    uint64_t first;
    unsigned delta;
    unsigned count;
};
alignas(64) VnniPipeSlot pipe_slots[kPipeSlots];
alignas(64) Atomic<uint64_t> pipe_head, pipe_tail;
alignas(64) Atomic<bool> pipe_eof;
#endif
Atomic<unsigned> ready[max_units / grain];
alignas(64) uint8_t results[max_units*16];


uint64_t now(clockid_t id) {
    timespec ts{};
    if (clock_gettime(id,&ts)) return 0;
    return uint64_t(ts.tv_sec)*1000000000ull+uint64_t(ts.tv_nsec);
}
bool cancel() { stop.store(true); return false; }

bool budget() {
    while (!stop.load()) {
        const uint64_t wall=now(CLOCK_MONOTONIC);
        if (deadline && wall>=deadline) return cancel();
        if (unlimited) return true;
        int delay=policy::pause_ns(wall_start,cpu_start,wall,now(CLOCK_PROCESS_CPUTIME_ID),vnni_mode);
        if (delay<0) return cancel();
        if (!delay) return true;
        if (closing.load()) return false;
        if (vnni_mode && approaching.load() && delay > 20000) delay = 20000;
        const timespec ts={0,delay};
        if (nanosleep(&ts,nullptr)!=0) return cancel();
    }
    return false;
}

bool synchronize(Args& arg) {
    // One writer per monotone phase counter. Reaching generation g+1
    // requires observing every worker at g. Acquire of any later value
    // still sees that worker's writes before g. No wrap in max_units.
    const unsigned phase=arg.phase.load()+1;
    arg.phase.store(phase);
    for(int i=0;i<plan.workers;++i) {
        auto& peer=args[i];
        unsigned spins=0;
        while (peer.phase.load()<phase) {
            if (stop.load()) return false;
#if T8_NATIVE
            _mm_pause();
#endif
            if (++spins==65536) {
                spins=0;
                if (!budget()) return false;
            }
        }
    }
    return !stop.load();
}

#if T8_NATIVE
bool sha_ni;
struct alignas(64) TileConfig {
    uint8_t palette=1, start=0, reserved[14]={};
    uint16_t cols[16]={64,64,64,64,64,64,64,64};
    uint8_t height[16]={16,16,16,16,16,16,16,16};
};
static_assert(sizeof(TileConfig)==64);
alignas(64) constexpr TileConfig config{};
#else
inline void emulated_dot(const int8_t* a,const int8_t* b,int blocks,int32_t* sums) {
    constexpr bool reset=true;
#if defined(__ARM_FEATURE_DOTPROD)
    // Each 4-byte VNNI group is a lane. Emulate the four AMX
    // accumulator tiles with independent 4-row by 16-column NEON dots.
    for (int r=0;r<32;r+=4) for (int j=0;j<32;j+=16) {
        int32x4_t d[4][4];
        #pragma GCC unroll 4
        for(int i=0;i<4;++i) {
            #pragma GCC unroll 4
            for(int l=0;l<4;++l)
                d[i][l]=reset ? vdupq_n_s32(0) : vld1q_s32(sums+(r+i)*32+j+4*l);
        }
        for(int k=0;k<blocks;++k) for(int q=0;q<4;++q) {
            auto* x=a+k*2048+r*64+16*q;
            auto* w=b+k*2048+(j/16)*1024+256*q;
            int8x16_t z[4]={vld1q_s8(x),vld1q_s8(x+64),vld1q_s8(x+128),vld1q_s8(x+192)};
            #pragma GCC unroll 4
            for(int t=0;t<4;++t) {
                #pragma GCC unroll 4
                for(int l=0;l<4;++l) {
                    auto y=vld1q_s8(w+64*t+16*l);
                    #pragma GCC unroll 4
                    for(int i=0;i<4;++i) {
                        // Lane intrinsics require immediate arguments.
                        switch(t) {
#define DOT_LANE(L) case L: d[i][l]=vdotq_laneq_s32(d[i][l],y,z[i],L); break
                            DOT_LANE(0); DOT_LANE(1); DOT_LANE(2); DOT_LANE(3);
#undef DOT_LANE
                        }
                    }
                }
            }
        }
        for(int i=0;i<4;++i) for(int l=0;l<4;++l)
            vst1q_s32(sums+(r+i)*32+j+4*l,d[i][l]);
    }
#else
    if (reset) __builtin_memset(sums,0,4096);
    for (int k=0;k<blocks;++k,a+=2048,b+=2048)
        for (int r=0;r<32;++r) for (int j=0;j<32;++j) {
            const int8_t* x=a+r*64;
            const int8_t* w=b+j/16*1024+j%16*4;
            int z=0;
            for (int q=0;q<16;++q) for (int p=0;p<4;++p) z+=x[q*4+p]*w[q*64+p];
            sums[r*32+j]+=z;
        }
#endif
}
#endif
struct Pending {const int32_t* sums;const uint32_t* bias;int8_t* dst;};
#if TPOW_AMX_REQ_AVX2
#define T11_ENGINE narrow
#define T11_AVX2 1
#if T8_NATIVE
#define T11_ISA __attribute__((target("amx-int8,amx-tile,avx2")))
#else
#define T11_ISA
#endif
#include "engine.cuh"
#endif
#if !TPOW_AMX_REQ_AVX2
#define T11_ENGINE wide
#define T11_AVX2 0
#if T8_NATIVE
#define T11_ISA __attribute__((target("amx-int8,amx-tile,avx512f,avx512bw,avx512vl")))
#else
#define T11_ISA
#endif
#include "engine.cuh"
#endif
template<int K,int N,bool profile=false>
bool layer(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* bias,int8_t* y) {
#if TPOW_AMX_REQ_AVX2
    return narrow::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#else
    return wide::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#endif
}
#if T8_NATIVE && TPOW_VNNI_SUFFIX
#define VNNI_ISA __attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))

static constexpr uint32_t kVnniQMul = tpow::Q_MUL;

inline void prg_block_scalar(const tpow::PrgMidstate& mid, uint64_t ctr, uint8_t* out) {
    uint32_t words[8];
    tpow::prg_block_mid(mid, ctr, words);
    for (auto& v : words) v = tpow::bswap32(v);
    __builtin_memcpy(out, words, 32);
}

#if TPOW_VNNI_PACK16
static inline uint32_t vnni_s0_32(uint32_t x) { return tpow::rotr(x, 7) ^ tpow::rotr(x, 18) ^ (x >> 3); }
static inline uint32_t vnni_s1_32(uint32_t x) { return tpow::rotr(x, 17) ^ tpow::rotr(x, 19) ^ (x >> 10); }

// Precomputed 11-round + w[12]==0 constant-folded schedule for weight PRG (ctr < 2^19 << 2^32).
// Precomputes idx_stripes[16] = i * stripes to eliminate inner-loop vpmulld and ensure rsp_vec = 0.
struct alignas(64) FastWeightPrg512 {
    uint32_t idx_stripes[16];
    uint32_t act[8];
    uint32_t wk11, wk12, wk13, wk14, wk15, wk16, wk17, wk19, wk21, wk23;
    uint32_t c18, c20, c22, c23, c24, c25, c26, c28, c29, c30, c31, c32, c33;
    uint32_t w19_val, w21_val;
};

static inline FastWeightPrg512 make_fast_wprg512(const tpow::PrgMidstate& m, uint32_t stripes) {
    static constexpr uint32_t K[64] = TPOW_SHA256_K;
    FastWeightPrg512 f{};
    for (uint32_t i = 0; i < 16; ++i) f.idx_stripes[i] = i * stripes;
    for (int i = 0; i < 8; ++i) f.act[i] = m.act[i];
    const uint32_t w19 = m.w[3] + vnni_s0_32(m.w[4]) + vnni_s1_32(m.w17);
    const uint32_t w21 = m.w[5] + vnni_s0_32(m.w[6]) + vnni_s1_32(w19);
    const uint32_t w23 = m.w[7] + vnni_s0_32(m.w[8]) + m.w16 + vnni_s1_32(w21);
    f.w19_val = w19;
    f.w21_val = w21;
    f.wk11 = K[11];
    f.wk12 = K[12];
    f.wk13 = K[13] + 0x80000000u;
    f.wk14 = K[14];
    f.wk15 = K[15] + (52u * 8u);
    f.wk16 = K[16] + m.w16;
    f.wk17 = K[17] + m.w17;
    f.wk19 = K[19] + w19;
    f.wk21 = K[21] + w21;
    f.wk23 = K[23] + w23;
    f.c18  = m.w[2] + vnni_s0_32(m.w[3]) + vnni_s1_32(m.w16);
    f.c20  = m.w[4] + vnni_s0_32(m.w[5]) + 0x80000000u;
    f.c22  = m.w[6] + vnni_s0_32(m.w[7]) + (52u * 8u);
    f.c23  = w23;
    f.c24  = m.w[8] + vnni_s0_32(m.w[9]) + m.w17;
    f.c25  = m.w[9] + vnni_s0_32(m.w[10]) + vnni_s1_32(w23);
    f.c26  = m.w[10] + w19;
    f.c28  = vnni_s0_32(0x80000000u) + w21;
    f.c29  = 0x80000000u;
    f.c30  = vnni_s0_32(52u * 8u) + w23;
    f.c31  = (52u * 8u) + vnni_s0_32(m.w16);
    f.c32  = m.w16 + vnni_s0_32(m.w17);
    f.c33  = m.w17;
    return f;
}

// Precomputed 11-round schedule for 16-way AVX-512 X0 input PRG (arbitrary 64-bit counter).
struct alignas(64) FastX0Prg512 {
    uint32_t idx[16];
    uint32_t act[8];
    uint32_t w9, w10, w16, w17;
    uint32_t w18_c, w19_c, w20_c, w21_c, w22_c, w23_c, w24_c;
    uint32_t wk11, wk13, wk14, wk15, wk16, wk17;
};

static inline FastX0Prg512 make_fast_x0prg512(const tpow::PrgMidstate& m) {
    static constexpr uint32_t K[64] = TPOW_SHA256_K;
    FastX0Prg512 f{};
    for (uint32_t i = 0; i < 16; ++i) f.idx[i] = i;
    for (int i = 0; i < 8; ++i) f.act[i] = m.act[i];
    f.w9 = m.w[9]; f.w10 = m.w[10]; f.w16 = m.w16; f.w17 = m.w17;
    f.w18_c = m.w[2] + vnni_s0_32(m.w[3]) + vnni_s1_32(m.w16);
    f.w19_c = m.w[3] + vnni_s0_32(m.w[4]) + vnni_s1_32(m.w17);
    f.w20_c = m.w[4] + vnni_s0_32(m.w[5]) + 0x80000000u;
    f.w21_c = m.w[5] + vnni_s0_32(m.w[6]);
    f.w22_c = m.w[6] + vnni_s0_32(m.w[7]) + (52u * 8u);
    f.w23_c = m.w[7] + vnni_s0_32(m.w[8]) + m.w16;
    f.w24_c = m.w[8] + vnni_s0_32(m.w[9]) + m.w17;
    f.wk11 = K[11];
    f.wk13 = K[13] + 0x80000000u;
    f.wk14 = K[14];
    f.wk15 = K[15] + (52u * 8u);
    f.wk16 = K[16] + m.w16;
    f.wk17 = K[17] + m.w17;
    return f;
}

FastX0Prg512 inputs_fast512;

static inline VNNI_ISA __m512i vnni_add_bcst32(__m512i v, const uint32_t* p) {
    __m512i out;
    asm("vpaddd %2%{1to16%}, %1, %0" : "=v"(out) : "v"(v), "m"(*p));
    return out;
}
static inline VNNI_ISA __m512i vnni_load_bcst32(const uint32_t* p) {
    __m512i out;
    asm("vpbroadcastd %1, %0" : "=v"(out) : "m"(*p));
    return out;
}
static inline VNNI_ISA __m512i vnni_add_reg32(__m512i v, uint32_t scalar) {
    __m512i b;
    asm("vpbroadcastd %1, %0" : "=v"(b) : "r"(scalar));
    return _mm512_add_epi32(v, b);
}

#define VNNI_S0_512(x) _mm512_ternarylogic_epi32(_mm512_ror_epi32(x, 7),  _mm512_ror_epi32(x, 18), _mm512_srli_epi32(x, 3),  0x96)
#define VNNI_S1_512(x) _mm512_ternarylogic_epi32(_mm512_ror_epi32(x, 17), _mm512_ror_epi32(x, 19), _mm512_srli_epi32(x, 10), 0x96)
// Critical-path-reassociated SHA-256 round: hw = (h + K[i]) + w is ready before e,
// overlapping (hw + ch) with S1 to cut serial round latency by 1 cycle.
#define VNNI_RND_W_512(a,b,c,d,e,f,g,h, wv, kp) do { \
    const __m512i hw_ = _mm512_add_epi32(vnni_add_bcst32(h, kp), wv); \
    const __m512i ch_ = _mm512_ternarylogic_epi32(e, f, g, 0xCA); \
    const __m512i S1_ = _mm512_ternarylogic_epi32(_mm512_ror_epi32(e, 6), _mm512_ror_epi32(e, 11), _mm512_ror_epi32(e, 25), 0x96); \
    const __m512i t1_ = _mm512_add_epi32(_mm512_add_epi32(hw_, ch_), S1_); \
    const __m512i S0_ = _mm512_ternarylogic_epi32(_mm512_ror_epi32(a, 2), _mm512_ror_epi32(a, 13), _mm512_ror_epi32(a, 22), 0x96); \
    const __m512i mj_ = _mm512_ternarylogic_epi32(a, b, c, 0xE8); \
    h = g; g = f; f = e; e = _mm512_add_epi32(d, t1_); \
    d = c; c = b; b = a; a = _mm512_add_epi32(t1_, _mm512_add_epi32(S0_, mj_)); \
} while (0)
#define VNNI_RND_C_512(a,b,c,d,e,f,g,h, kp) do { \
    const __m512i hw_ = vnni_add_bcst32(h, kp); \
    const __m512i ch_ = _mm512_ternarylogic_epi32(e, f, g, 0xCA); \
    const __m512i S1_ = _mm512_ternarylogic_epi32(_mm512_ror_epi32(e, 6), _mm512_ror_epi32(e, 11), _mm512_ror_epi32(e, 25), 0x96); \
    const __m512i t1_ = _mm512_add_epi32(_mm512_add_epi32(hw_, ch_), S1_); \
    const __m512i S0_ = _mm512_ternarylogic_epi32(_mm512_ror_epi32(a, 2), _mm512_ror_epi32(a, 13), _mm512_ror_epi32(a, 22), 0x96); \
    const __m512i mj_ = _mm512_ternarylogic_epi32(a, b, c, 0xE8); \
    h = g; g = f; f = e; e = _mm512_add_epi32(d, t1_); \
    d = c; c = b; b = a; a = _mm512_add_epi32(t1_, _mm512_add_epi32(S0_, mj_)); \
} while (0)
#define VNNI_RND_SC_512(a,b,c,d,e,f,g,h, sc) do { \
    const __m512i hw_ = vnni_add_reg32(h, sc); \
    const __m512i ch_ = _mm512_ternarylogic_epi32(e, f, g, 0xCA); \
    const __m512i S1_ = _mm512_ternarylogic_epi32(_mm512_ror_epi32(e, 6), _mm512_ror_epi32(e, 11), _mm512_ror_epi32(e, 25), 0x96); \
    const __m512i t1_ = _mm512_add_epi32(_mm512_add_epi32(hw_, ch_), S1_); \
    const __m512i S0_ = _mm512_ternarylogic_epi32(_mm512_ror_epi32(a, 2), _mm512_ror_epi32(a, 13), _mm512_ror_epi32(a, 22), 0x96); \
    const __m512i mj_ = _mm512_ternarylogic_epi32(a, b, c, 0xE8); \
    h = g; g = f; f = e; e = _mm512_add_epi32(d, t1_); \
    d = c; c = b; b = a; a = _mm512_add_epi32(t1_, _mm512_add_epi32(S0_, mj_)); \
} while (0)

// Zero-spill (rsp_vec=0) 16-way vertical AVX-512 SHA-256 weight panel packer + direct unsigned-W (w^0x80)
// VNNI store for nr_layer=16 (8 contiguous 64B cache lines = 512B burst per h2!).
// StreamStore=true uses non-temporal _mm512_stream_si512 on cold layers L5..L2 (halves startup RFO DRAM traffic
// and keeps L1/L0 100% warm in each worker's 32 MiB CCD L3 cache).
template<bool StreamStore>
VNNI_ISA __attribute__((noinline))
void pack_vnni_panel_fast512(const FastWeightPrg512& fm, unsigned j0, uint32_t stripes,
                             unsigned k64_blocks, uint8_t* panel_w) {
    alignas(64) static constexpr uint32_t K[64] = TPOW_SHA256_K;
    alignas(16) static constexpr uint8_t kBswap[16] = {3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12};
    alignas(64) static constexpr uint32_t kIv[8] = {
        0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
        0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u
    };

    for (unsigned k64 = 0; k64 < k64_blocks; ++k64) {
        uint8_t* k64_dst = panel_w + size_t(k64) * 1024u;
        for (unsigned h2 = 0; h2 < 2u; ++h2) {
            const uint32_t base_c = j0 * stripes + k64 * 2u + h2;
            uint8_t* dst_base = k64_dst + size_t(h2) * 512u;

            __m512i w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, w11, w12, w13, w14, w15;
            {
                const __m512i c_vec = vnni_add_reg32(_mm512_load_si512(fm.idx_stripes), base_c);
                w11 = _mm512_shuffle_epi8(c_vec, _mm512_broadcast_i32x4(_mm_load_si128(reinterpret_cast<const __m128i*>(kBswap))));
            }

            __m512i a = vnni_load_bcst32(&fm.act[0]), b = vnni_load_bcst32(&fm.act[1]);
            __m512i c = vnni_load_bcst32(&fm.act[2]), d = vnni_load_bcst32(&fm.act[3]);
            __m512i e = vnni_load_bcst32(&fm.act[4]), f = vnni_load_bcst32(&fm.act[5]);
            __m512i g_s = vnni_load_bcst32(&fm.act[6]), h = vnni_load_bcst32(&fm.act[7]);

            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w11, &fm.wk11);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk12);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk13);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk14);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk15);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk16);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk17);

            w2  = vnni_add_bcst32(w11, &fm.c18);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w2, &K[18]);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk19);
            w4  = vnni_add_bcst32(VNNI_S1_512(w2), &fm.c20);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w4, &K[20]);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk21);
            w6  = vnni_add_bcst32(VNNI_S1_512(w4), &fm.c22);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w6, &K[22]);
            VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fm.wk23);
            w8  = vnni_add_bcst32(VNNI_S1_512(w6), &fm.c24);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w8, &K[24]);
            w9  = vnni_add_bcst32(w2, &fm.c25);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w9, &K[25]);
            w10 = vnni_add_bcst32(_mm512_add_epi32(VNNI_S0_512(w11), VNNI_S1_512(w8)), &fm.c26);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w10, &K[26]);
            w11 = _mm512_add_epi32(w11, _mm512_add_epi32(w4, VNNI_S1_512(w9)));
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w11, &K[27]);
            w12 = vnni_add_bcst32(VNNI_S1_512(w10), &fm.c28);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w12, &K[28]);
            w13 = vnni_add_bcst32(_mm512_add_epi32(w6, VNNI_S1_512(w11)), &fm.c29);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w13, &K[29]);
            w14 = vnni_add_bcst32(VNNI_S1_512(w12), &fm.c30);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w14, &K[30]);
            w15 = vnni_add_bcst32(_mm512_add_epi32(w8, VNNI_S1_512(w13)), &fm.c31);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w15, &K[31]);
            w0  = vnni_add_bcst32(_mm512_add_epi32(w9, VNNI_S1_512(w14)), &fm.c32);
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w0, &K[32]);
            w1  = _mm512_add_epi32(vnni_add_bcst32(VNNI_S0_512(w2), &fm.c33), _mm512_add_epi32(w10, VNNI_S1_512(w15)));
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w1, &K[33]);

            w3 = vnni_load_bcst32(&fm.w19_val);
            w5 = vnni_load_bcst32(&fm.w21_val);
            w7 = vnni_load_bcst32(&fm.c23);

            #define VNNI_STEP34(idx, wi, wm15, wm7, wm2) \
                wi = _mm512_add_epi32(_mm512_add_epi32(wi, VNNI_S0_512(wm15)), _mm512_add_epi32(wm7, VNNI_S1_512(wm2))); \
                VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, wi, &K[idx])

            VNNI_STEP34(34, w2,  w3,  w11, w0);  VNNI_STEP34(35, w3,  w4,  w12, w1);
            VNNI_STEP34(36, w4,  w5,  w13, w2);  VNNI_STEP34(37, w5,  w6,  w14, w3);
            VNNI_STEP34(38, w6,  w7,  w15, w4);  VNNI_STEP34(39, w7,  w8,  w0,  w5);
            VNNI_STEP34(40, w8,  w9,  w1,  w6);  VNNI_STEP34(41, w9,  w10, w2,  w7);
            VNNI_STEP34(42, w10, w11, w3,  w8);  VNNI_STEP34(43, w11, w12, w4,  w9);
            VNNI_STEP34(44, w12, w13, w5,  w10); VNNI_STEP34(45, w13, w14, w6,  w11);
            VNNI_STEP34(46, w14, w15, w7,  w12); VNNI_STEP34(47, w15, w0,  w8,  w13);
            VNNI_STEP34(48, w0,  w1,  w9,  w14); VNNI_STEP34(49, w1,  w2,  w10, w15);
            VNNI_STEP34(50, w2,  w3,  w11, w0);  VNNI_STEP34(51, w3,  w4,  w12, w1);
            VNNI_STEP34(52, w4,  w5,  w13, w2);  VNNI_STEP34(53, w5,  w6,  w14, w3);
            VNNI_STEP34(54, w6,  w7,  w15, w4);  VNNI_STEP34(55, w7,  w8,  w0,  w5);
            VNNI_STEP34(56, w8,  w9,  w1,  w6);  VNNI_STEP34(57, w9,  w10, w2,  w7);
            VNNI_STEP34(58, w10, w11, w3,  w8);  VNNI_STEP34(59, w11, w12, w4,  w9);
            VNNI_STEP34(60, w12, w13, w5,  w10); VNNI_STEP34(61, w13, w14, w6,  w11);
            VNNI_STEP34(62, w14, w15, w7,  w12); VNNI_STEP34(63, w15, w0,  w8,  w13);
            #undef VNNI_STEP34

            const __m512i bswap_mask = _mm512_broadcast_i32x4(_mm_load_si128(reinterpret_cast<const __m128i*>(kBswap)));
            const __m512i x80 = _mm512_set1_epi32(int(0x80808080u));

            const __m512i o0 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(a,   &kIv[0]), bswap_mask), x80);
            const __m512i o1 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(b,   &kIv[1]), bswap_mask), x80);
            const __m512i o2 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(c,   &kIv[2]), bswap_mask), x80);
            const __m512i o3 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(d,   &kIv[3]), bswap_mask), x80);
            const __m512i o4 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(e,   &kIv[4]), bswap_mask), x80);
            const __m512i o5 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(f,   &kIv[5]), bswap_mask), x80);
            const __m512i o6 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(g_s, &kIv[6]), bswap_mask), x80);
            const __m512i o7 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(h,   &kIv[7]), bswap_mask), x80);

            if constexpr (StreamStore) {
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 0u * 64u), o0);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 1u * 64u), o1);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 2u * 64u), o2);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 3u * 64u), o3);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 4u * 64u), o4);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 5u * 64u), o5);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 6u * 64u), o6);
                _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 7u * 64u), o7);
            } else {
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 0u * 64u), o0);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 1u * 64u), o1);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 2u * 64u), o2);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 3u * 64u), o3);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 4u * 64u), o4);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 5u * 64u), o5);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 6u * 64u), o6);
                _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 7u * 64u), o7);
            }
        }
    }
}

// Zero-spill (rsp_vec=0) 16-way vertical AVX-512 SHA-256 X0 input generator + fused ^0x80
// + in-register 8x16 ZMM transpose directly into 64B-aligned [row][0..63] layout.
// Every 16-block group starts at ctr = first_unit * 32 + g16 * 16 (divisible by 16), so
// lo32(ctr) + [0..15] never carries into hi32(ctr) across the entire 64-bit domain.
VNNI_ISA __attribute__((noinline))
void gen_x0_fast512(const FastX0Prg512& fx, uint64_t first_unit, unsigned n_units, uint8_t* out) {
    alignas(64) static constexpr uint32_t K[64] = TPOW_SHA256_K;
    alignas(16) static constexpr uint8_t kBswap[16] = {3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12};
    alignas(64) static constexpr uint32_t kIv[8] = {
        0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
        0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u
    };
    const unsigned total_g16 = n_units * 2u;
    for (unsigned g16 = 0; g16 < total_g16; ++g16) {
        const uint64_t ctr = first_unit * 32ull + uint64_t(g16) * 16ull;
        const uint32_t lo32 = uint32_t(ctr);
        const uint32_t w12_s  = tpow::bswap32(uint32_t(ctr >> 32));
        const uint32_t wk12_s = K[12] + w12_s;
        const uint32_t w19_s  = fx.w19_c + w12_s;
        const uint32_t wk19_s = K[19] + w19_s;
        const uint32_t w21_s  = fx.w21_c + vnni_s1_32(w19_s);
        const uint32_t wk21_s = K[21] + w21_s;
        const uint32_t w23_s  = fx.w23_c + vnni_s1_32(w21_s);
        const uint32_t wk23_s = K[23] + w23_s;
        const uint32_t c25_s  = fx.w9 + vnni_s0_32(fx.w10) + vnni_s1_32(w23_s);
        const uint32_t c26_s  = fx.w10 + w19_s;
        const uint32_t c27_s  = vnni_s0_32(w12_s);
        const uint32_t c28_s  = w12_s + vnni_s0_32(0x80000000u) + w21_s;
        const uint32_t c29_s  = 0x80000000u;
        const uint32_t c30_s  = vnni_s0_32(52u * 8u) + w23_s;
        const uint32_t c31_s  = (52u * 8u) + vnni_s0_32(fx.w16);
        const uint32_t c32_s  = fx.w16 + vnni_s0_32(fx.w17);
        const uint32_t c33_s  = fx.w17;

        __m512i w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, w11, w12, w13, w14, w15;
        {
            const __m512i c_vec = vnni_add_reg32(_mm512_load_si512(fx.idx), lo32);
            w11 = _mm512_shuffle_epi8(c_vec, _mm512_broadcast_i32x4(_mm_load_si128(reinterpret_cast<const __m128i*>(kBswap))));
        }

        __m512i a = vnni_load_bcst32(&fx.act[0]), b = vnni_load_bcst32(&fx.act[1]);
        __m512i c = vnni_load_bcst32(&fx.act[2]), d = vnni_load_bcst32(&fx.act[3]);
        __m512i e = vnni_load_bcst32(&fx.act[4]), f = vnni_load_bcst32(&fx.act[5]);
        __m512i g_s = vnni_load_bcst32(&fx.act[6]), h = vnni_load_bcst32(&fx.act[7]);

        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w11, &fx.wk11);
        VNNI_RND_SC_512(a,b,c,d,e,f,g_s,h, wk12_s);
        VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fx.wk13);
        VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fx.wk14);
        VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fx.wk15);
        VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fx.wk16);
        VNNI_RND_C_512(a,b,c,d,e,f,g_s,h, &fx.wk17);

        w2  = vnni_add_bcst32(w11, &fx.w18_c);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w2, &K[18]);
        VNNI_RND_SC_512(a,b,c,d,e,f,g_s,h, wk19_s);
        w4  = vnni_add_bcst32(VNNI_S1_512(w2), &fx.w20_c);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w4, &K[20]);
        VNNI_RND_SC_512(a,b,c,d,e,f,g_s,h, wk21_s);
        w6  = vnni_add_bcst32(VNNI_S1_512(w4), &fx.w22_c);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w6, &K[22]);
        VNNI_RND_SC_512(a,b,c,d,e,f,g_s,h, wk23_s);
        w8  = vnni_add_bcst32(VNNI_S1_512(w6), &fx.w24_c);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w8, &K[24]);
        w9  = vnni_add_reg32(w2, c25_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w9, &K[25]);
        w10 = vnni_add_reg32(_mm512_add_epi32(VNNI_S0_512(w11), VNNI_S1_512(w8)), c26_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w10, &K[26]);
        w11 = vnni_add_reg32(_mm512_add_epi32(w11, _mm512_add_epi32(w4, VNNI_S1_512(w9))), c27_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w11, &K[27]);
        w12 = vnni_add_reg32(VNNI_S1_512(w10), c28_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w12, &K[28]);
        w13 = vnni_add_reg32(_mm512_add_epi32(w6, VNNI_S1_512(w11)), c29_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w13, &K[29]);
        w14 = vnni_add_reg32(VNNI_S1_512(w12), c30_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w14, &K[30]);
        w15 = vnni_add_reg32(_mm512_add_epi32(w8, VNNI_S1_512(w13)), c31_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w15, &K[31]);
        w0  = vnni_add_reg32(_mm512_add_epi32(w9, VNNI_S1_512(w14)), c32_s);
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w0, &K[32]);
        w1  = _mm512_add_epi32(vnni_add_reg32(VNNI_S0_512(w2), c33_s), _mm512_add_epi32(w10, VNNI_S1_512(w15)));
        VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, w1, &K[33]);

        asm("vpbroadcastd %1, %0" : "=v"(w3) : "r"(w19_s));
        asm("vpbroadcastd %1, %0" : "=v"(w5) : "r"(w21_s));
        asm("vpbroadcastd %1, %0" : "=v"(w7) : "r"(w23_s));

        #define VNNI_STEP34(idx, wi, wm15, wm7, wm2) \
            wi = _mm512_add_epi32(_mm512_add_epi32(wi, VNNI_S0_512(wm15)), _mm512_add_epi32(wm7, VNNI_S1_512(wm2))); \
            VNNI_RND_W_512(a,b,c,d,e,f,g_s,h, wi, &K[idx])

        VNNI_STEP34(34, w2,  w3,  w11, w0);  VNNI_STEP34(35, w3,  w4,  w12, w1);
        VNNI_STEP34(36, w4,  w5,  w13, w2);  VNNI_STEP34(37, w5,  w6,  w14, w3);
        VNNI_STEP34(38, w6,  w7,  w15, w4);  VNNI_STEP34(39, w7,  w8,  w0,  w5);
        VNNI_STEP34(40, w8,  w9,  w1,  w6);  VNNI_STEP34(41, w9,  w10, w2,  w7);
        VNNI_STEP34(42, w10, w11, w3,  w8);  VNNI_STEP34(43, w11, w12, w4,  w9);
        VNNI_STEP34(44, w12, w13, w5,  w10); VNNI_STEP34(45, w13, w14, w6,  w11);
        VNNI_STEP34(46, w14, w15, w7,  w12); VNNI_STEP34(47, w15, w0,  w8,  w13);
        VNNI_STEP34(48, w0,  w1,  w9,  w14); VNNI_STEP34(49, w1,  w2,  w10, w15);
        VNNI_STEP34(50, w2,  w3,  w11, w0);  VNNI_STEP34(51, w3,  w4,  w12, w1);
        VNNI_STEP34(52, w4,  w5,  w13, w2);  VNNI_STEP34(53, w5,  w6,  w14, w3);
        VNNI_STEP34(54, w6,  w7,  w15, w4);  VNNI_STEP34(55, w7,  w8,  w0,  w5);
        VNNI_STEP34(56, w8,  w9,  w1,  w6);  VNNI_STEP34(57, w9,  w10, w2,  w7);
        VNNI_STEP34(58, w10, w11, w3,  w8);  VNNI_STEP34(59, w11, w12, w4,  w9);
        VNNI_STEP34(60, w12, w13, w5,  w10); VNNI_STEP34(61, w13, w14, w6,  w11);
        VNNI_STEP34(62, w14, w15, w7,  w12); VNNI_STEP34(63, w15, w0,  w8,  w13);
        #undef VNNI_STEP34

        const __m512i bswap_mask = _mm512_broadcast_i32x4(_mm_load_si128(reinterpret_cast<const __m128i*>(kBswap)));
        const __m512i o0 = _mm512_shuffle_epi8(vnni_add_bcst32(a,   &kIv[0]), bswap_mask);
        const __m512i o1 = _mm512_shuffle_epi8(vnni_add_bcst32(b,   &kIv[1]), bswap_mask);
        const __m512i o2 = _mm512_shuffle_epi8(vnni_add_bcst32(c,   &kIv[2]), bswap_mask);
        const __m512i o3 = _mm512_shuffle_epi8(vnni_add_bcst32(d,   &kIv[3]), bswap_mask);
        const __m512i o4 = _mm512_shuffle_epi8(vnni_add_bcst32(e,   &kIv[4]), bswap_mask);
        const __m512i o5 = _mm512_shuffle_epi8(vnni_add_bcst32(f,   &kIv[5]), bswap_mask);
        const __m512i o6 = _mm512_shuffle_epi8(vnni_add_bcst32(g_s, &kIv[6]), bswap_mask);
        const __m512i o7 = _mm512_shuffle_epi8(vnni_add_bcst32(h,   &kIv[7]), bswap_mask);

        const __m512i t0 = _mm512_unpacklo_epi32(o0, o1), t1 = _mm512_unpackhi_epi32(o0, o1);
        const __m512i t2 = _mm512_unpacklo_epi32(o2, o3), t3 = _mm512_unpackhi_epi32(o2, o3);
        const __m512i t4 = _mm512_unpacklo_epi32(o4, o5), t5 = _mm512_unpackhi_epi32(o4, o5);
        const __m512i t6 = _mm512_unpacklo_epi32(o6, o7), t7 = _mm512_unpackhi_epi32(o6, o7);

        const __m512i u0 = _mm512_unpacklo_epi64(t0, t2), u1 = _mm512_unpackhi_epi64(t0, t2);
        const __m512i u2 = _mm512_unpacklo_epi64(t1, t3), u3 = _mm512_unpackhi_epi64(t1, t3);
        const __m512i u4 = _mm512_unpacklo_epi64(t4, t6), u5 = _mm512_unpackhi_epi64(t4, t6);
        const __m512i u6 = _mm512_unpacklo_epi64(t5, t7), u7 = _mm512_unpackhi_epi64(t5, t7);

        uint8_t* dst = out + size_t(g16) * 512u;
        {
            const __m512i a04 = _mm512_shuffle_i32x4(u0, u4, 0x44);
            const __m512i b15 = _mm512_shuffle_i32x4(u1, u5, 0x44);
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 0u * 64u), _mm512_shuffle_i32x4(a04, b15, 0x88));
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 2u * 64u), _mm512_shuffle_i32x4(a04, b15, 0xDD));
            const __m512i a8c = _mm512_shuffle_i32x4(u0, u4, 0xEE);
            const __m512i b9d = _mm512_shuffle_i32x4(u1, u5, 0xEE);
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 4u * 64u), _mm512_shuffle_i32x4(a8c, b9d, 0x88));
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 6u * 64u), _mm512_shuffle_i32x4(a8c, b9d, 0xDD));
        }
        {
            const __m512i a26 = _mm512_shuffle_i32x4(u2, u6, 0x44);
            const __m512i b37 = _mm512_shuffle_i32x4(u3, u7, 0x44);
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 1u * 64u), _mm512_shuffle_i32x4(a26, b37, 0x88));
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 3u * 64u), _mm512_shuffle_i32x4(a26, b37, 0xDD));
            const __m512i aae = _mm512_shuffle_i32x4(u2, u6, 0xEE);
            const __m512i bbf = _mm512_shuffle_i32x4(u3, u7, 0xEE);
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 5u * 64u), _mm512_shuffle_i32x4(aae, bbf, 0x88));
            _mm512_store_si512(reinterpret_cast<__m512i*>(dst + 7u * 64u), _mm512_shuffle_i32x4(aae, bbf, 0xDD));
        }
    }
}
#undef VNNI_S0_512
#undef VNNI_S1_512
#undef VNNI_RND_W_512
#undef VNNI_RND_C_512
#undef VNNI_RND_SC_512
#endif

[[maybe_unused]] VNNI_ISA __attribute__((noinline))
void transpose16x16_u8(const uint32_t* src16x16, uint8_t* dst_base, size_t k4_stride_bytes) {
    __m512i r[16];
    #pragma GCC unroll 16
    for (int i = 0; i < 16; ++i) r[i] = _mm512_load_si512(src16x16 + i * 16);
    __m512i t0[16];
    #pragma GCC unroll 8
    for (int i = 0; i < 16; i += 2) {
        t0[i]     = _mm512_unpacklo_epi32(r[i], r[i + 1]);
        t0[i + 1] = _mm512_unpackhi_epi32(r[i], r[i + 1]);
    }
    __m512i u[16];
    #pragma GCC unroll 4
    for (int g = 0; g < 16; g += 4) {
        u[g + 0] = _mm512_unpacklo_epi64(t0[g + 0], t0[g + 2]);
        u[g + 1] = _mm512_unpackhi_epi64(t0[g + 0], t0[g + 2]);
        u[g + 2] = _mm512_unpacklo_epi64(t0[g + 1], t0[g + 3]);
        u[g + 3] = _mm512_unpackhi_epi64(t0[g + 1], t0[g + 3]);
    }
    const __m512i x80 = _mm512_set1_epi32(int(0x80808080u));
    #pragma GCC unroll 4
    for (int c = 0; c < 4; ++c) {
        __m512i v0 = _mm512_shuffle_i32x4(u[0 + c],  u[4 + c],  0x44);
        __m512i v1 = _mm512_shuffle_i32x4(u[0 + c],  u[4 + c],  0xEE);
        __m512i v2 = _mm512_shuffle_i32x4(u[8 + c],  u[12 + c], 0x44);
        __m512i v3 = _mm512_shuffle_i32x4(u[8 + c],  u[12 + c], 0xEE);
        __m512i w0 = _mm512_xor_si512(_mm512_shuffle_i32x4(v0, v2, 0x88), x80);
        __m512i w1 = _mm512_xor_si512(_mm512_shuffle_i32x4(v0, v2, 0xDD), x80);
        __m512i w2 = _mm512_xor_si512(_mm512_shuffle_i32x4(v1, v3, 0x88), x80);
        __m512i w3 = _mm512_xor_si512(_mm512_shuffle_i32x4(v1, v3, 0xDD), x80);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(0 + c)  * k4_stride_bytes), w0);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(4 + c)  * k4_stride_bytes), w1);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(8 + c)  * k4_stride_bytes), w2);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(12 + c) * k4_stride_bytes), w3);
    }
    _mm256_zeroupper();
}

[[maybe_unused]] VNNI_ISA __attribute__((noinline)) void vnni_zeroupper() { _mm256_zeroupper(); }

// Contiguous 16-col panel packer (nr_layer=16 across ALL L0..L5):
// - In Split-CCD mode, Worker 0 packs L2..L0 (32.25 MiB) and Worker 1 packs L5..L3 (32.125 MiB)
//   using normal stores so each worker's weights are born 100% hot in its own 32 MiB CCD L3!
// - In single-CCD mode, both workers stripe panels across L5..L0 with NT stores on L5..L2.
bool pack_vnni_worker(Model* dst, const tpow::SeedWords& sw, unsigned worker_id, unsigned n_workers) {
    const bool split_pack = vnni_split_ccd && (n_workers == 2u);
    const int layer_order_w0[3] = {2, 1, 0};
    const int layer_order_w1[3] = {5, 4, 3};
    const int layer_order_all[6] = {5, 4, 3, 2, 1, 0};
    const int* order = split_pack ? (worker_id == 0u ? layer_order_w0 : layer_order_w1) : layer_order_all;
    const int n_layers = split_pack ? 3 : 6;
    for (int li = 0; li < n_layers; ++li) {
        const int l = order[li];
        const unsigned in = in_width(l), out = out_width(l);
        const unsigned stripes = in / 32u, k64_blocks = in / 64u;
        constexpr unsigned nr_layer = 16u;
        const unsigned n_panels = out / nr_layer;
        const auto mw_raw = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        const auto mb_raw = tpow::make_prg_midstate(sw, tpow::stream_b(l));
        const auto mb_sha = sha_ni ? amx_sha::make_prg_sha_mid(mb_raw) : amx_sha::PrgShaMid{};
        uint8_t* dst_w = reinterpret_cast<uint8_t*>(dst->w + start(l));
        uint32_t* dst_b = dst->b + size_t(l) * width;
#if TPOW_VNNI_PACK16
        const auto fm_w = make_fast_wprg512(mw_raw, stripes);
#else
        const auto mw_sha = sha_ni ? amx_sha::make_prg_sha_mid(mw_raw) : amx_sha::PrgShaMid{};
#endif
        const unsigned p_begin = split_pack ? 0u : worker_id;
        const unsigned p_step  = split_pack ? 1u : n_workers;
        for (unsigned p = p_begin; p < n_panels; p += p_step) {
            if (closing.load() || stop.load()) return false;
            const unsigned j0 = p * nr_layer;
            uint8_t* panel_w = dst_w + size_t(j0) * in;
#if TPOW_VNNI_PACK16
            if (!split_pack && l >= 2) pack_vnni_panel_fast512<true>(fm_w, j0, stripes, k64_blocks, panel_w);
            else                       pack_vnni_panel_fast512<false>(fm_w, j0, stripes, k64_blocks, panel_w);
#else
            alignas(64) uint32_t tmp[16][16];
            for (unsigned k64 = 0; k64 < k64_blocks; ++k64) {
                uint8_t* k64_dst = panel_w + size_t(k64) * 1024u;
                if (sha_ni) {
                    amx_sha::gen_16x64(mw_sha, j0, stripes, k64, &tmp[0][0]);
                } else {
                    for (unsigned r = 0; r < 16; ++r) {
                        const uint64_t c0 = uint64_t(j0 + r) * stripes + uint64_t(k64) * 2ull;
                        uint8_t* row_dst = reinterpret_cast<uint8_t*>(tmp[r]);
                        prg_block_scalar(mw_raw, c0, row_dst);
                        prg_block_scalar(mw_raw, c0 + 1ull, row_dst + 32);
                    }
                }
                transpose16x16_u8(&tmp[0][0], k64_dst, 64u);
            }
#endif
            alignas(64) uint32_t braw[16];
            if (sha_ni) {
                amx_sha::gen_biases_16(mb_sha, j0, braw);
            } else {
                const uint64_t bc = uint64_t(j0) / 8ull;
                prg_block_scalar(mb_raw, bc, reinterpret_cast<uint8_t*>(braw));
                prg_block_scalar(mb_raw, bc + 1ull, reinterpret_cast<uint8_t*>(braw + 8));
            }
            for (unsigned r = 0; r < 16; ++r) {
                dst_b[j0 + r] = braw[r] * tpow::Q_MUL;
            }
        }
    }
#if TPOW_VNNI_PACK16
    if (!split_pack) _mm_sfence();
#endif
    return true;
}

[[maybe_unused]] VNNI_ISA __attribute__((noinline))
void xor80_inplace(uint8_t* ptr, size_t n_bytes) {
    const __m512i mask = _mm512_set1_epi8(char(0x80));
    for (size_t i = 0; i < n_bytes; i += 64) {
        __m512i v = _mm512_loadu_si512(ptr + i);
        _mm512_storeu_si512(ptr + i, _mm512_xor_si512(v, mask));
    }
    _mm256_zeroupper();
}

// Zero-spill AVX-512 row-sum correction: row_corr[r] = uint32_t(-128 * sum_{k=0}^{K-1} int8_t(A[r, k])).
// Computed ONCE per layer per pi block (~0.024% of L1..L4 compute) so ALL 128 panels execute pure
// embedded-broadcast `vpdpbusd disp(%[ap]){1to16}, %zmmW_u8, %zmmC` with 0 vpbroadcastd in K-loops!
VNNI_ISA __attribute__((noinline))
void compute_rowcorr_k64(unsigned total_rows, const uint8_t* xbuf, uint32_t* rc) {
    const __m512i ones = _mm512_set1_epi8(1);
    const __m512i zero = _mm512_setzero_si512();
    for (unsigned r = 0; r < total_rows; ++r) {
        const __m512i v = _mm512_dpbusd_epi32(zero, ones, _mm512_load_si512(xbuf + size_t(r) * 64u));
        rc[r] = uint32_t(-128 * _mm512_reduce_add_epi32(v));
    }
}

#define VNNI_RC_ZERO(I) "vpxord %%zmm" #I ", %%zmm" #I ", %%zmm" #I "\n\t"
#define VNNI_RC_ACC(I)  "vpdpbusd " #I "*64(%[ak]), %%zmm30, %%zmm" #I "\n\t"

// 4-row SIMD horizontal fold: zmmA..zmmD (each 16x int32) -> xmmA = [S_A, S_B, S_C, S_D]
#define VNNI_RC_FOLD4(A, B, C, D) \
    "vextracti64x4 $1, %%zmm" #A ", %%ymm30\n\t" \
    "vpaddd %%ymm30, %%ymm" #A ", %%ymm" #A "\n\t" \
    "vextracti64x4 $1, %%zmm" #B ", %%ymm31\n\t" \
    "vpaddd %%ymm31, %%ymm" #B ", %%ymm" #B "\n\t" \
    "vextracti64x4 $1, %%zmm" #C ", %%ymm30\n\t" \
    "vpaddd %%ymm30, %%ymm" #C ", %%ymm" #C "\n\t" \
    "vextracti64x4 $1, %%zmm" #D ", %%ymm31\n\t" \
    "vpaddd %%ymm31, %%ymm" #D ", %%ymm" #D "\n\t" \
    "vextracti32x4 $1, %%ymm" #A ", %%xmm30\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vextracti32x4 $1, %%ymm" #B ", %%xmm31\n\t" \
    "vpaddd %%xmm31, %%xmm" #B ", %%xmm" #B "\n\t" \
    "vextracti32x4 $1, %%ymm" #C ", %%xmm30\n\t" \
    "vpaddd %%xmm30, %%xmm" #C ", %%xmm" #C "\n\t" \
    "vextracti32x4 $1, %%ymm" #D ", %%xmm31\n\t" \
    "vpaddd %%xmm31, %%xmm" #D ", %%xmm" #D "\n\t" \
    "vpunpckldq %%xmm" #B ", %%xmm" #A ", %%xmm30\n\t" \
    "vpunpckhdq %%xmm" #B ", %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpunpckldq %%xmm" #D ", %%xmm" #C ", %%xmm31\n\t" \
    "vpunpckhdq %%xmm" #D ", %%xmm" #C ", %%xmm" #C "\n\t" \
    "vpaddd %%xmm31, %%xmm" #C ", %%xmm" #C "\n\t" \
    "vpunpcklqdq %%xmm" #C ", %%xmm" #A ", %%xmm30\n\t" \
    "vpunpckhqdq %%xmm" #C ", %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t"

// 2-row SIMD horizontal fold (tail rows 28,29 of MR=30): low 64b of xmmA = [S_A, S_B]
#define VNNI_RC_FOLD2(A, B) \
    "vextracti64x4 $1, %%zmm" #A ", %%ymm30\n\t" \
    "vpaddd %%ymm30, %%ymm" #A ", %%ymm" #A "\n\t" \
    "vextracti64x4 $1, %%zmm" #B ", %%ymm31\n\t" \
    "vpaddd %%ymm31, %%ymm" #B ", %%ymm" #B "\n\t" \
    "vextracti32x4 $1, %%ymm" #A ", %%xmm30\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vextracti32x4 $1, %%ymm" #B ", %%xmm31\n\t" \
    "vpaddd %%xmm31, %%xmm" #B ", %%xmm" #B "\n\t" \
    "vpunpckldq %%xmm" #B ", %%xmm" #A ", %%xmm30\n\t" \
    "vpunpckhdq %%xmm" #B ", %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpsrldq $8, %%xmm" #A ", %%xmm30\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t"

#define VNNI_RC_OUT4_M0(A, OFF) \
    "vmovdqu32 %%xmm" #A ", " #OFF "(%[rc])\n\t"
#define VNNI_RC_OUT4_M1(A, OFF) \
    "vpaddd " #OFF "(%[rc]), %%xmm" #A ", %%xmm" #A "\n\t" \
    "vmovdqu32 %%xmm" #A ", " #OFF "(%[rc])\n\t"
#define VNNI_RC_OUT4_M2(A, OFF) \
    "vpaddd " #OFF "(%[rc]), %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpslld $7, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpxord %%xmm30, %%xmm30, %%xmm30\n\t" \
    "vpsubd %%xmm" #A ", %%xmm30, %%xmm" #A "\n\t" \
    "vmovdqu32 %%xmm" #A ", " #OFF "(%[rc])\n\t"
#define VNNI_RC_OUT4_M3(A, OFF) \
    "vpslld $7, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpxord %%xmm30, %%xmm30, %%xmm30\n\t" \
    "vpsubd %%xmm" #A ", %%xmm30, %%xmm" #A "\n\t" \
    "vmovdqu32 %%xmm" #A ", " #OFF "(%[rc])\n\t"

#define VNNI_RC_OUT2_M0(A, OFF) \
    "vmovq %%xmm" #A ", " #OFF "(%[rc])\n\t"
#define VNNI_RC_OUT2_M1(A, OFF) \
    "vmovq " #OFF "(%[rc]), %%xmm30\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vmovq %%xmm" #A ", " #OFF "(%[rc])\n\t"
#define VNNI_RC_OUT2_M2(A, OFF) \
    "vmovq " #OFF "(%[rc]), %%xmm30\n\t" \
    "vpaddd %%xmm30, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpslld $7, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpxord %%xmm30, %%xmm30, %%xmm30\n\t" \
    "vpsubd %%xmm" #A ", %%xmm30, %%xmm" #A "\n\t" \
    "vmovq %%xmm" #A ", " #OFF "(%[rc])\n\t"
#define VNNI_RC_OUT2_M3(A, OFF) \
    "vpslld $7, %%xmm" #A ", %%xmm" #A "\n\t" \
    "vpxord %%xmm30, %%xmm30, %%xmm30\n\t" \
    "vpsubd %%xmm" #A ", %%xmm30, %%xmm" #A "\n\t" \
    "vmovq %%xmm" #A ", " #OFF "(%[rc])\n\t"

#define VNNI_RC_G4(A, B, C, D, OFF, OUT4) VNNI_RC_FOLD4(A, B, C, D) OUT4(A, OFF)
#define VNNI_RC_G2(A, B, OFF, OUT2)       VNNI_RC_FOLD2(A, B)       OUT2(A, OFF)

#define VNNI_RC_16(M) \
    M(0) M(1) M(2) M(3) M(4) M(5) M(6) M(7) \
    M(8) M(9) M(10) M(11) M(12) M(13) M(14) M(15)
#define VNNI_RC_24(M) VNNI_RC_16(M) M(16) M(17) M(18) M(19) M(20) M(21) M(22) M(23)
#define VNNI_RC_30(M) VNNI_RC_24(M) M(24) M(25) M(26) M(27) M(28) M(29)

#define VNNI_RC_FIN_16(OUT4, OUT2) \
    VNNI_RC_G4(0,  1,  2,  3,   0, OUT4) \
    VNNI_RC_G4(4,  5,  6,  7,  16, OUT4) \
    VNNI_RC_G4(8,  9, 10, 11,  32, OUT4) \
    VNNI_RC_G4(12,13, 14, 15,  48, OUT4)
#define VNNI_RC_FIN_24(OUT4, OUT2) \
    VNNI_RC_FIN_16(OUT4, OUT2) \
    VNNI_RC_G4(16,17, 18, 19,  64, OUT4) \
    VNNI_RC_G4(20,21, 22, 23,  80, OUT4)
#define VNNI_RC_FIN_30(OUT4, OUT2) \
    VNNI_RC_FIN_24(OUT4, OUT2) \
    VNNI_RC_G4(24,25, 26, 27,  96, OUT4) \
    VNNI_RC_G2(28,29,         112, OUT2)

// Wave #62 L1D/L2-hot stripe-fused zero-spill AVX-512 row-sum correction (4-row SIMD horizontal fold!):
//   Mode 0: first stripe (store partial sums)
//   Mode 1: middle stripe (accumulate partial sums)
//   Mode 2: last stripe (accumulate + finalize -128*sum)
//   Mode 3: single-pass full layer (e.g., L0 Y0_pi 120 KiB L2-hot -> finalize -128*sum)
// Eliminates ALL 5 post-layer 5.625 MiB L3-miss sweeps (-28.125 MiB L3 reads per 90u batch, 0 ZMM spills!).
template<unsigned MR, int Mode>
VNNI_ISA __attribute__((noinline))
void accum_rowcorr_stripe(uint64_t k64_cnt, const uint8_t* y_stripe, uint32_t* rc) {
    static_assert(MR == 16u || MR == 24u || MR == 30u);
    static_assert(Mode >= 0 && Mode <= 3);
    if (!k64_cnt) return;
    uint64_t tmp;
    const uint8_t* ak = y_stripe;
#define VNNI_RC_BODY(ROWS_MAC, FIN_MAC, STRIDE_STR, OUT4, OUT2) \
    asm volatile( \
        "movl $0x01010101, %k[tmp]\n\t" \
        "vpbroadcastd %k[tmp], %%zmm30\n\t" \
        ROWS_MAC(VNNI_RC_ZERO) \
        ".p2align 5\n\t" \
        "1:\n\t" \
        ROWS_MAC(VNNI_RC_ACC) \
        "addq $" STRIDE_STR ", %[ak]\n\t" \
        "decq %[kcnt]\n\t" \
        "jnz 1b\n\t" \
        FIN_MAC(OUT4, OUT2) \
        : [ak]"+r"(ak), [kcnt]"+r"(k64_cnt), [tmp]"=&r"(tmp) \
        : [rc]"r"(rc) \
        : "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5","zmm6","zmm7", \
          "zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14","zmm15", \
          "zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
          "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30","zmm31", \
          "cc","memory" \
    )
    if constexpr (MR == 30u) {
        if constexpr (Mode == 0)      { VNNI_RC_BODY(VNNI_RC_30, VNNI_RC_FIN_30, "1920", VNNI_RC_OUT4_M0, VNNI_RC_OUT2_M0); }
        else if constexpr (Mode == 1) { VNNI_RC_BODY(VNNI_RC_30, VNNI_RC_FIN_30, "1920", VNNI_RC_OUT4_M1, VNNI_RC_OUT2_M1); }
        else if constexpr (Mode == 2) { VNNI_RC_BODY(VNNI_RC_30, VNNI_RC_FIN_30, "1920", VNNI_RC_OUT4_M2, VNNI_RC_OUT2_M2); }
        else                          { VNNI_RC_BODY(VNNI_RC_30, VNNI_RC_FIN_30, "1920", VNNI_RC_OUT4_M3, VNNI_RC_OUT2_M3); }
    } else if constexpr (MR == 24u) {
        if constexpr (Mode == 0)      { VNNI_RC_BODY(VNNI_RC_24, VNNI_RC_FIN_24, "1536", VNNI_RC_OUT4_M0, VNNI_RC_OUT2_M0); }
        else if constexpr (Mode == 1) { VNNI_RC_BODY(VNNI_RC_24, VNNI_RC_FIN_24, "1536", VNNI_RC_OUT4_M1, VNNI_RC_OUT2_M1); }
        else if constexpr (Mode == 2) { VNNI_RC_BODY(VNNI_RC_24, VNNI_RC_FIN_24, "1536", VNNI_RC_OUT4_M2, VNNI_RC_OUT2_M2); }
        else                          { VNNI_RC_BODY(VNNI_RC_24, VNNI_RC_FIN_24, "1536", VNNI_RC_OUT4_M3, VNNI_RC_OUT2_M3); }
    } else {
        if constexpr (Mode == 0)      { VNNI_RC_BODY(VNNI_RC_16, VNNI_RC_FIN_16, "1024", VNNI_RC_OUT4_M0, VNNI_RC_OUT2_M0); }
        else if constexpr (Mode == 1) { VNNI_RC_BODY(VNNI_RC_16, VNNI_RC_FIN_16, "1024", VNNI_RC_OUT4_M1, VNNI_RC_OUT2_M1); }
        else if constexpr (Mode == 2) { VNNI_RC_BODY(VNNI_RC_16, VNNI_RC_FIN_16, "1024", VNNI_RC_OUT4_M2, VNNI_RC_OUT2_M2); }
        else                          { VNNI_RC_BODY(VNNI_RC_16, VNNI_RC_FIN_16, "1024", VNNI_RC_OUT4_M3, VNNI_RC_OUT2_M3); }
    }
#undef VNNI_RC_BODY
}
#undef VNNI_RC_ZERO
#undef VNNI_RC_ACC
#undef VNNI_RC_FOLD4
#undef VNNI_RC_FOLD2
#undef VNNI_RC_OUT4_M0
#undef VNNI_RC_OUT4_M1
#undef VNNI_RC_OUT4_M2
#undef VNNI_RC_OUT4_M3
#undef VNNI_RC_OUT2_M0
#undef VNNI_RC_OUT2_M1
#undef VNNI_RC_OUT2_M2
#undef VNNI_RC_OUT2_M3
#undef VNNI_RC_G4
#undef VNNI_RC_G2
#undef VNNI_RC_16
#undef VNNI_RC_24
#undef VNNI_RC_30
#undef VNNI_RC_FIN_16
#undef VNNI_RC_FIN_24
#undef VNNI_RC_FIN_30

// =================================================================================================
// Wave #60 Zero-spill (0 ZMM spills, 0 GPR spills, 0 vpbroadcastd in K-loops!) Unsigned-W + Signed-A
// {1to16} Zen-4 AVX-512 VNNI STEP16_PIPE Microkernels (nr_layer = 16):
//   - 30x16 (90u/45u/30u/15u steady-state): zmm0..29 = 30 accs, zmm30..31 = 2 SW-pipelined W ZMMs,
//     full 16x k64 unroll (0 inner qcnt loop!), 1.053 insns/vpdp (-6.3% vs 15x32 STEP4),
//     -50% W L2 reads (34.13 vs 68.27 MiB/u), 30-cycle W load hide (2x Zen-4 L2 hit!),
//     -50% epilogue insns (0 vinserti32x4!), 100% EVEX disp8*4/disp8*64/disp8*16, 0 OOB bytes!
//   - 24x16 (3u/6u/9u/12u drain tail): 24 accs + 2 SW-pipelined W ZMMs, full 16x k64 unroll!
//   - 16x16 (1u ultra-fine drain & arbitrary rem): 16 accs + 2 SW-pipelined W ZMMs, full 16x k64 unroll!
// =================================================================================================

#define VNNI_CLOBBER_ALL_ZMM \
    "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5","zmm6","zmm7", \
    "zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14","zmm15", \
    "zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
    "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30","zmm31", \
    "cc","memory"

#define VNNI_EPI16_PROLOGUE \
    "vpbroadcastd (%[qm]), %%zmm30\n\t" \
    "vmovdqu32 0(%[bias]), %%zmm31\n\t"

#define VNNI_EPI16_MUL(I) \
    "vpmulld %%zmm30, %%zmm" #I ", %%zmm" #I "\n\t"

#define VNNI_EPI16_ADD(I) \
    "vpaddd  %%zmm31, %%zmm" #I ", %%zmm" #I "\n\t"

// Phase-3 zero-microcoded paired pack+store (zmm30/31 freed after Phase 2; 0 vpmovdb-to-mem, 0 ZMM spills).
#define VNNI_EPI16_PACK2(R0, R1, STRIDE, I0, I1) \
    "vpsrld  $24, %%zmm" #I0 ", %%zmm" #I0 "\n\t" \
    "vpsrld  $24, %%zmm" #I1 ", %%zmm" #I1 "\n\t" \
    "vpmovdb %%zmm" #I0 ", %%xmm30\n\t" \
    "vpmovdb %%zmm" #I1 ", %%xmm31\n\t" \
    "vmovdqu32 %%xmm30, " #R0 "*" #STRIDE "(%[y])\n\t" \
    "vmovdqu32 %%xmm31, " #R1 "*" #STRIDE "(%[y])\n\t"

#define VNNI_EPI_16_M(M) \
    M(0) M(1) M(2) M(3) M(4) M(5) M(6) M(7) \
    M(8) M(9) M(10) M(11) M(12) M(13) M(14) M(15)
#define VNNI_EPI_24_M(M) VNNI_EPI_16_M(M) M(16) M(17) M(18) M(19) M(20) M(21) M(22) M(23)
#define VNNI_EPI_30_M(M) VNNI_EPI_24_M(M) M(24) M(25) M(26) M(27) M(28) M(29)

#define VNNI_EPI_16_P(STRIDE) \
    VNNI_EPI16_PACK2( 0,  1, STRIDE,  0,  1) VNNI_EPI16_PACK2( 2,  3, STRIDE,  2,  3) \
    VNNI_EPI16_PACK2( 4,  5, STRIDE,  4,  5) VNNI_EPI16_PACK2( 6,  7, STRIDE,  6,  7) \
    VNNI_EPI16_PACK2( 8,  9, STRIDE,  8,  9) VNNI_EPI16_PACK2(10, 11, STRIDE, 10, 11) \
    VNNI_EPI16_PACK2(12, 13, STRIDE, 12, 13) VNNI_EPI16_PACK2(14, 15, STRIDE, 14, 15)
#define VNNI_EPI_24_P(STRIDE) \
    VNNI_EPI_16_P(STRIDE) \
    VNNI_EPI16_PACK2(16, 17, STRIDE, 16, 17) VNNI_EPI16_PACK2(18, 19, STRIDE, 18, 19) \
    VNNI_EPI16_PACK2(20, 21, STRIDE, 20, 21) VNNI_EPI16_PACK2(22, 23, STRIDE, 22, 23)
#define VNNI_EPI_30_P(STRIDE) \
    VNNI_EPI_24_P(STRIDE) \
    VNNI_EPI16_PACK2(24, 25, STRIDE, 24, 25) VNNI_EPI16_PACK2(26, 27, STRIDE, 26, 27) \
    VNNI_EPI16_PACK2(28, 29, STRIDE, 28, 29)

#define VNNI_Mx16_STEP2_PIPE(FMA_MAC, WOFF0, QOFF0) \
    "vmovdqa64 " #WOFF0 "+0(%[wp]), %%zmm31\n\t" \
    FMA_MAC(zmm30, QOFF0+0) \
    "vmovdqa64 " #WOFF0 "+64(%[wp]), %%zmm30\n\t" \
    FMA_MAC(zmm31, QOFF0+4)

#define VNNI_Mx16_STEP2_LAST(FMA_MAC, WOFF0, QOFF0) \
    "vmovdqa64 " #WOFF0 "+0(%[wp]), %%zmm31\n\t" \
    FMA_MAC(zmm30, QOFF0+0) \
    FMA_MAC(zmm31, QOFF0+4)

#define VNNI_Mx16_STEP16_PIPE(FMA_MAC) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC,   0,  0) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 128,  8) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 256, 16) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 384, 24) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 512, 32) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 640, 40) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 768, 48) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 896, 56)

#define VNNI_Mx16_STEP16_LAST(FMA_MAC) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC,   0,  0) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 128,  8) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 256, 16) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 384, 24) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 512, 32) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 640, 40) \
    VNNI_Mx16_STEP2_PIPE(FMA_MAC, 768, 48) \
    VNNI_Mx16_STEP2_LAST(FMA_MAC, 896, 56)

// --- 16x16 {1to16} STEP16_PIPE (1u ultra-fine drain & arbitrary rem fallback) ---
#define VNNI_16x16_INIT \
    "vpbroadcastd  0(%[rc]), %%zmm0\n\t"  "vpbroadcastd  4(%[rc]), %%zmm1\n\t" \
    "vpbroadcastd  8(%[rc]), %%zmm2\n\t"  "vpbroadcastd 12(%[rc]), %%zmm3\n\t" \
    "vpbroadcastd 16(%[rc]), %%zmm4\n\t"  "vpbroadcastd 20(%[rc]), %%zmm5\n\t" \
    "vpbroadcastd 24(%[rc]), %%zmm6\n\t"  "vpbroadcastd 28(%[rc]), %%zmm7\n\t" \
    "vpbroadcastd 32(%[rc]), %%zmm8\n\t"  "vpbroadcastd 36(%[rc]), %%zmm9\n\t" \
    "vpbroadcastd 40(%[rc]), %%zmm10\n\t" "vpbroadcastd 44(%[rc]), %%zmm11\n\t" \
    "vpbroadcastd 48(%[rc]), %%zmm12\n\t" "vpbroadcastd 52(%[rc]), %%zmm13\n\t" \
    "vpbroadcastd 56(%[rc]), %%zmm14\n\t" "vpbroadcastd 60(%[rc]), %%zmm15\n\t"

// Centered-A addressing (ap0 = a_pi + 512 covers rows 0..15 in [-512..+508]; ap1 = a_pi + 1536 covers rows 16..29
// in [-512..+380]): 100% 1-byte EVEX disp8*4, cuts A pointers 4->2 in 30x16 (-126 ALU insns/panel), 3->2 in 24x16, 2->1 in 16x16!
#define VNNI_16x16_FMA(WREG, QOFF) \
    "vpdpbusd -512+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm0\n\t" \
    "vpdpbusd -448+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm1\n\t" \
    "vpdpbusd -384+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm2\n\t" \
    "vpdpbusd -320+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm3\n\t" \
    "vpdpbusd -256+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm4\n\t" \
    "vpdpbusd -192+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm5\n\t" \
    "vpdpbusd -128+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm6\n\t" \
    "vpdpbusd  -64+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm7\n\t" \
    "vpdpbusd    0+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm8\n\t" \
    "vpdpbusd   64+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm9\n\t" \
    "vpdpbusd  128+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm10\n\t" \
    "vpdpbusd  192+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm11\n\t" \
    "vpdpbusd  256+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm12\n\t" \
    "vpdpbusd  320+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm13\n\t" \
    "vpdpbusd  384+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm14\n\t" \
    "vpdpbusd  448+" #QOFF "(%[ap0])%{1to16%}, %%" #WREG ", %%zmm15\n\t"

#define VNNI_EPI_16x16_ALL(STRIDE) \
    VNNI_EPI16_PROLOGUE \
    VNNI_EPI_16_M(VNNI_EPI16_MUL) \
    VNNI_EPI_16_M(VNNI_EPI16_ADD) \
    VNNI_EPI_16_P(STRIDE)

// Wave #62 L2-hot pi-outer / p-inner L0: 256 KiB W0 + 1.0 KiB X0_pi + 64 KiB Y0_pi = 321 KiB << 1 MiB L2!
// Writes Y0_pi 100% sequentially (zero 64 KiB/120 KiB strided DTLB misses), leaving Y0_pi L2-hot for immediate rowcorr.
VNNI_ISA __attribute__((noinline))
void panel_l0_16x16_pi(const uint8_t* a_pi, const uint8_t* w0,
                       const uint32_t* b0, uint8_t* y_pi, const uint32_t* rc_pi) {
    const uint8_t* ap0 = a_pi + 512u;
    const uint8_t* wp  = w0 + 64u;
    const uint32_t* bias = b0;
    uint8_t* y = y_pi;
    const uint32_t* qm = &kVnniQMul;
    uint64_t gcnt = 64ull, qcnt;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "movq $4, %[qcnt]\n\t"
        ".p2align 5\n\t"
        "1:\n\t"
        "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
        VNNI_16x16_INIT
        VNNI_Mx16_STEP16_LAST(VNNI_16x16_FMA)
        VNNI_EPI_16x16_ALL(64)
        "addq $1024, %[wp]\n\t"
        "addq $64, %[bias]\n\t"
        "addq $16, %[y]\n\t"
        "decq %[qcnt]\n\t"
        "jnz 1b\n\t"
        "addq $960, %[y]\n\t"
        "decq %[gcnt]\n\t"
        "jnz 0b\n\t"
        : [wp]"+r"(wp), [bias]"+r"(bias), [y]"+r"(y), [gcnt]"+r"(gcnt), [qcnt]"=&r"(qcnt)
        : [ap0]"r"(ap0), [rc]"r"(rc_pi), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

template<int PfMode, bool LocalStripe = false>
VNNI_ISA __attribute__((noinline))
void panel_hidden_16x16_stripe(int p_start, int p_step, unsigned cnt,
                               const uint8_t* a_pi, const uint8_t* w_layer,
                               const uint32_t* b_layer, uint8_t* y_pi,
                               const uint8_t* pf_nxt, const uint32_t* rc, int p_js = 0) {
    const uint32_t* qm = &kVnniQMul;
    int p = p_start;
    for (unsigned idx = 0; idx < cnt; ++idx, p += p_step) {
        const uint8_t* ap0 = a_pi + 512u;
        const uint8_t* wp  = w_layer + size_t(p) * 65536u;
        const uint32_t* bias = b_layer + size_t(p) * 16u;
        const int pr = LocalStripe ? (p - p_js) : p;
        uint8_t* y = y_pi + size_t(pr >> 2) * 1024u + size_t(pr & 3) * 16u;
        uint64_t kcnt;
        if constexpr (PfMode == 1) {
            if (idx + 1u == cnt) {
                asm volatile(
                    "vmovdqa64 0(%[wp]), %%zmm30\n\t"
                    "addq $64, %[wp]\n\t"
                    "movq $63, %[kcnt]\n\t"
                    VNNI_16x16_INIT
                    ".p2align 5\n\t"
                    "1:\n\t"
                    "prefetcht1   0(%[pfn])\n\t"
                    "prefetcht1  64(%[pfn])\n\t"
                    "prefetcht1 128(%[pfn])\n\t"
                    "prefetcht1 192(%[pfn])\n\t"
                    "addq $256, %[pfn]\n\t"
                    VNNI_Mx16_STEP16_PIPE(VNNI_16x16_FMA)
                    "addq $1024, %[ap0]\n\t"
                    "addq $1024, %[wp]\n\t"
                    "decq %[kcnt]\n\t"
                    "jnz 1b\n\t"
                    "prefetcht1   0(%[pfn])\n\t"
                    "prefetcht1  64(%[pfn])\n\t"
                    "prefetcht1 128(%[pfn])\n\t"
                    "prefetcht1 192(%[pfn])\n\t"
                    VNNI_Mx16_STEP16_LAST(VNNI_16x16_FMA)
                    VNNI_EPI_16x16_ALL(64)
                    : [ap0]"+r"(ap0), [wp]"+r"(wp), [kcnt]"=&r"(kcnt), [pfn]"+r"(pf_nxt)
                    : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
                    : VNNI_CLOBBER_ALL_ZMM
                );
                continue;
            }
        }
        asm volatile(
            "vmovdqa64 0(%[wp]), %%zmm30\n\t"
            "addq $64, %[wp]\n\t"
            "movq $63, %[kcnt]\n\t"
            VNNI_16x16_INIT
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_16x16_FMA)
            "addq $1024, %[ap0]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_16x16_FMA)
            VNNI_EPI_16x16_ALL(64)
            : [ap0]"+r"(ap0), [wp]"+r"(wp), [kcnt]"=&r"(kcnt)
            : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    }
}

VNNI_ISA __attribute__((noinline))
void panel_head_16x16(uint64_t pi_cnt, const uint8_t* a_base, const uint8_t* wp_base,
                      const uint32_t* bias, uint8_t* y, const uint32_t* rc) {
    if (!pi_cnt) return;
    const uint8_t* ap0 = a_base + 512u;
    uint64_t kcnt;
    const uint8_t* wp;
    const uint32_t* qm = &kVnniQMul;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "vmovdqa64 0(%[wpb]), %%zmm30\n\t"
        "leaq 64(%[wpb]), %[wp]\n\t"
        "movq $63, %[kcnt]\n\t"
        VNNI_16x16_INIT
        ".p2align 5\n\t"
        "1:\n\t"
        VNNI_Mx16_STEP16_PIPE(VNNI_16x16_FMA)
        "addq $1024, %[ap0]\n\t"
        "addq $1024, %[wp]\n\t"
        "decq %[kcnt]\n\t"
        "jnz 1b\n\t"
        VNNI_Mx16_STEP16_LAST(VNNI_16x16_FMA)
        VNNI_EPI_16x16_ALL(32)
        "addq $1024, %[ap0]\n\t"
        "addq $512, %[y]\n\t"
        "addq $64, %[rc]\n\t"
        "decq %[pic]\n\t"
        "jnz 0b\n\t"
        : [ap0]"+r"(ap0), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [rc]"+r"(rc), [kcnt]"=&r"(kcnt)
        : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

// --- 24x16 {1to16} STEP16_PIPE (3u/6u/9u/12u drain tail: 48 rows = 2x24) ---
#define VNNI_24x16_INIT \
    VNNI_16x16_INIT \
    "vpbroadcastd 64(%[rc]), %%zmm16\n\t" "vpbroadcastd 68(%[rc]), %%zmm17\n\t" \
    "vpbroadcastd 72(%[rc]), %%zmm18\n\t" "vpbroadcastd 76(%[rc]), %%zmm19\n\t" \
    "vpbroadcastd 80(%[rc]), %%zmm20\n\t" "vpbroadcastd 84(%[rc]), %%zmm21\n\t" \
    "vpbroadcastd 88(%[rc]), %%zmm22\n\t" "vpbroadcastd 92(%[rc]), %%zmm23\n\t"

#define VNNI_24x16_FMA(WREG, QOFF) \
    VNNI_16x16_FMA(WREG, QOFF) \
    "vpdpbusd -512+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm16\n\t" \
    "vpdpbusd -448+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm17\n\t" \
    "vpdpbusd -384+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm18\n\t" \
    "vpdpbusd -320+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm19\n\t" \
    "vpdpbusd -256+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm20\n\t" \
    "vpdpbusd -192+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm21\n\t" \
    "vpdpbusd -128+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm22\n\t" \
    "vpdpbusd  -64+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm23\n\t"

#define VNNI_EPI_24x16_ALL(STRIDE) \
    VNNI_EPI16_PROLOGUE \
    VNNI_EPI_24_M(VNNI_EPI16_MUL) \
    VNNI_EPI_24_M(VNNI_EPI16_ADD) \
    VNNI_EPI_24_P(STRIDE)

VNNI_ISA __attribute__((noinline))
void panel_l0_24x16_pi(const uint8_t* a_pi, const uint8_t* w0,
                       const uint32_t* b0, uint8_t* y_pi, const uint32_t* rc_pi) {
    const uint8_t* ap0 = a_pi + 512u;
    const uint8_t* ap1 = a_pi + 1536u;
    const uint8_t* wp  = w0 + 64u;
    const uint32_t* bias = b0;
    uint8_t* y = y_pi;
    const uint32_t* qm = &kVnniQMul;
    uint64_t gcnt = 64ull, qcnt;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "movq $4, %[qcnt]\n\t"
        ".p2align 5\n\t"
        "1:\n\t"
        "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
        VNNI_24x16_INIT
        VNNI_Mx16_STEP16_LAST(VNNI_24x16_FMA)
        VNNI_EPI_24x16_ALL(64)
        "addq $1024, %[wp]\n\t"
        "addq $64, %[bias]\n\t"
        "addq $16, %[y]\n\t"
        "decq %[qcnt]\n\t"
        "jnz 1b\n\t"
        "addq $1472, %[y]\n\t"
        "decq %[gcnt]\n\t"
        "jnz 0b\n\t"
        : [wp]"+r"(wp), [bias]"+r"(bias), [y]"+r"(y), [gcnt]"+r"(gcnt), [qcnt]"=&r"(qcnt)
        : [ap0]"r"(ap0), [ap1]"r"(ap1), [rc]"r"(rc_pi), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

template<int PfMode, bool LocalStripe = false>
VNNI_ISA __attribute__((noinline))
void panel_hidden_24x16_stripe(int p_start, int p_step, unsigned cnt,
                               const uint8_t* a_pi, const uint8_t* w_layer,
                               const uint32_t* b_layer, uint8_t* y_pi,
                               const uint8_t* pf_nxt, const uint32_t* rc, int p_js = 0) {
    const uint32_t* qm = &kVnniQMul;
    int p = p_start;
    for (unsigned idx = 0; idx < cnt; ++idx, p += p_step) {
        const uint8_t* ap0 = a_pi + 512u;
        const uint8_t* ap1 = a_pi + 1536u;
        const uint8_t* wp  = w_layer + size_t(p) * 65536u;
        const uint32_t* bias = b_layer + size_t(p) * 16u;
        const int pr = LocalStripe ? (p - p_js) : p;
        uint8_t* y = y_pi + size_t(pr >> 2) * 1536u + size_t(pr & 3) * 16u;
        uint64_t kcnt;
        if constexpr (PfMode == 1) {
            if (idx + 1u == cnt) {
                asm volatile(
                    "vmovdqa64 0(%[wp]), %%zmm30\n\t"
                    "addq $64, %[wp]\n\t"
                    "movq $63, %[kcnt]\n\t"
                    VNNI_24x16_INIT
                    ".p2align 5\n\t"
                    "1:\n\t"
                    "prefetcht1   0(%[pfn])\n\t"
                    "prefetcht1  64(%[pfn])\n\t"
                    "prefetcht1 128(%[pfn])\n\t"
                    "prefetcht1 192(%[pfn])\n\t"
                    "addq $256, %[pfn]\n\t"
                    VNNI_Mx16_STEP16_PIPE(VNNI_24x16_FMA)
                    "addq $1536, %[ap0]\n\t"
                    "addq $1536, %[ap1]\n\t"
                    "addq $1024, %[wp]\n\t"
                    "decq %[kcnt]\n\t"
                    "jnz 1b\n\t"
                    "prefetcht1   0(%[pfn])\n\t"
                    "prefetcht1  64(%[pfn])\n\t"
                    "prefetcht1 128(%[pfn])\n\t"
                    "prefetcht1 192(%[pfn])\n\t"
                    VNNI_Mx16_STEP16_LAST(VNNI_24x16_FMA)
                    VNNI_EPI_24x16_ALL(64)
                    : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"=&r"(kcnt), [pfn]"+r"(pf_nxt)
                    : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
                    : VNNI_CLOBBER_ALL_ZMM
                );
                continue;
            }
        }
        asm volatile(
            "vmovdqa64 0(%[wp]), %%zmm30\n\t"
            "addq $64, %[wp]\n\t"
            "movq $63, %[kcnt]\n\t"
            VNNI_24x16_INIT
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_24x16_FMA)
            "addq $1536, %[ap0]\n\t"
            "addq $1536, %[ap1]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_24x16_FMA)
            VNNI_EPI_24x16_ALL(64)
            : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"=&r"(kcnt)
            : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    }
}

VNNI_ISA __attribute__((noinline))
void panel_head_24x16(uint64_t pi_cnt, const uint8_t* a_base, const uint8_t* wp_base,
                      const uint32_t* bias, uint8_t* y, const uint32_t* rc) {
    if (!pi_cnt) return;
    const uint8_t* ap0 = a_base + 512u;
    const uint8_t* ap1 = a_base + 1536u;
    uint64_t kcnt;
    const uint8_t* wp;
    const uint32_t* qm = &kVnniQMul;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "vmovdqa64 0(%[wpb]), %%zmm30\n\t"
        "leaq 64(%[wpb]), %[wp]\n\t"
        "movq $63, %[kcnt]\n\t"
        VNNI_24x16_INIT
        ".p2align 5\n\t"
        "1:\n\t"
        VNNI_Mx16_STEP16_PIPE(VNNI_24x16_FMA)
        "addq $1536, %[ap0]\n\t"
        "addq $1536, %[ap1]\n\t"
        "addq $1024, %[wp]\n\t"
        "decq %[kcnt]\n\t"
        "jnz 1b\n\t"
        VNNI_Mx16_STEP16_LAST(VNNI_24x16_FMA)
        VNNI_EPI_24x16_ALL(32)
        "addq $1536, %[ap0]\n\t"
        "addq $1536, %[ap1]\n\t"
        "addq $768, %[y]\n\t"
        "addq $96, %[rc]\n\t"
        "decq %[pic]\n\t"
        "jnz 0b\n\t"
        : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [rc]"+r"(rc), [kcnt]"=&r"(kcnt)
        : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

// --- 30x16 {1to16} PRIMARY STEADY-STATE KERNEL (90u/45u/30u/15u, 30 accs + 2 SW-pipelined W ZMMs, 2 centered A ptrs, 0 spills!) ---
#define VNNI_30x16_INIT \
    VNNI_24x16_INIT \
    "vpbroadcastd  96(%[rc]), %%zmm24\n\t" "vpbroadcastd 100(%[rc]), %%zmm25\n\t" \
    "vpbroadcastd 104(%[rc]), %%zmm26\n\t" "vpbroadcastd 108(%[rc]), %%zmm27\n\t" \
    "vpbroadcastd 112(%[rc]), %%zmm28\n\t" "vpbroadcastd 116(%[rc]), %%zmm29\n\t"

#define VNNI_30x16_FMA(WREG, QOFF) \
    VNNI_24x16_FMA(WREG, QOFF) \
    "vpdpbusd    0+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm24\n\t" \
    "vpdpbusd   64+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm25\n\t" \
    "vpdpbusd  128+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm26\n\t" \
    "vpdpbusd  192+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm27\n\t" \
    "vpdpbusd  256+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm28\n\t" \
    "vpdpbusd  320+" #QOFF "(%[ap1])%{1to16%}, %%" #WREG ", %%zmm29\n\t"

#define VNNI_EPI_30x16_ALL(STRIDE) \
    VNNI_EPI16_PROLOGUE \
    VNNI_EPI_30_M(VNNI_EPI16_MUL) \
    VNNI_EPI_30_M(VNNI_EPI16_ADD) \
    VNNI_EPI_30_P(STRIDE)

VNNI_ISA __attribute__((noinline))
void panel_l0_30x16_pi(const uint8_t* a_pi, const uint8_t* w0,
                       const uint32_t* b0, uint8_t* y_pi, const uint32_t* rc_pi) {
    const uint8_t* ap0 = a_pi + 512u;
    const uint8_t* ap1 = a_pi + 1536u;
    const uint8_t* wp  = w0 + 64u;
    const uint32_t* bias = b0;
    uint8_t* y = y_pi;
    const uint32_t* qm = &kVnniQMul;
    uint64_t gcnt = 64ull, qcnt;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "movq $4, %[qcnt]\n\t"
        ".p2align 5\n\t"
        "1:\n\t"
        "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
        VNNI_30x16_INIT
        VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
        VNNI_EPI_30x16_ALL(64)
        "addq $1024, %[wp]\n\t"
        "addq $64, %[bias]\n\t"
        "addq $16, %[y]\n\t"
        "decq %[qcnt]\n\t"
        "jnz 1b\n\t"
        "addq $1856, %[y]\n\t"
        "decq %[gcnt]\n\t"
        "jnz 0b\n\t"
        : [wp]"+r"(wp), [bias]"+r"(bias), [y]"+r"(y), [gcnt]"+r"(gcnt), [qcnt]"=&r"(qcnt)
        : [ap0]"r"(ap0), [ap1]"r"(ap1), [rc]"r"(rc_pi), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

template<int PfMode, bool LocalStripe = false>
VNNI_ISA __attribute__((noinline))
void panel_hidden_30x16_stripe(int p_start, int p_step, unsigned cnt,
                               const uint8_t* a_pi, const uint8_t* w_layer,
                               const uint32_t* b_layer, uint8_t* y_pi,
                               const uint8_t* pf_nxt, const uint32_t* rc, int p_js = 0) {
    const uint32_t* qm = &kVnniQMul;
    int p = p_start;
    for (unsigned idx = 0; idx < cnt; ++idx, p += p_step) {
        const uint8_t* ap0 = a_pi + 512u;
        const uint8_t* ap1 = a_pi + 1536u;
        const uint8_t* wp  = w_layer + size_t(p) * 65536u;
        const uint32_t* bias = b_layer + size_t(p) * 16u;
        const int pr = LocalStripe ? (p - p_js) : p;
        uint8_t* y = y_pi + size_t(pr >> 2) * 1920u + size_t(pr & 3) * 16u;
        uint64_t kcnt;
        if constexpr (PfMode == 1) {
            if (idx + 1u == cnt) {
                asm volatile(
                    "vmovdqa64 0(%[wp]), %%zmm30\n\t"
                    "addq $64, %[wp]\n\t"
                    "movq $63, %[kcnt]\n\t"
                    VNNI_30x16_INIT
                    ".p2align 5\n\t"
                    "1:\n\t"
                    "prefetcht1   0(%[pfn])\n\t"
                    "prefetcht1  64(%[pfn])\n\t"
                    "prefetcht1 128(%[pfn])\n\t"
                    "prefetcht1 192(%[pfn])\n\t"
                    "addq $256, %[pfn]\n\t"
                    VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
                    "addq $1920, %[ap0]\n\t"
                    "addq $1920, %[ap1]\n\t"
                    "addq $1024, %[wp]\n\t"
                    "decq %[kcnt]\n\t"
                    "jnz 1b\n\t"
                    "prefetcht1   0(%[pfn])\n\t"
                    "prefetcht1  64(%[pfn])\n\t"
                    "prefetcht1 128(%[pfn])\n\t"
                    "prefetcht1 192(%[pfn])\n\t"
                    VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
                    VNNI_EPI_30x16_ALL(64)
                    : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"=&r"(kcnt), [pfn]"+r"(pf_nxt)
                    : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
                    : VNNI_CLOBBER_ALL_ZMM
                );
                continue;
            }
        }
        asm volatile(
            "vmovdqa64 0(%[wp]), %%zmm30\n\t"
            "addq $64, %[wp]\n\t"
            "movq $63, %[kcnt]\n\t"
            VNNI_30x16_INIT
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
            "addq $1920, %[ap0]\n\t"
            "addq $1920, %[ap1]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
            VNNI_EPI_30x16_ALL(64)
            : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"=&r"(kcnt)
            : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    }
}

VNNI_ISA __attribute__((noinline))
void panel_head_30x16(uint64_t pi_cnt, const uint8_t* a_base, const uint8_t* wp_base,
                      const uint32_t* bias, uint8_t* y, const uint32_t* rc) {
    if (!pi_cnt) return;
    const uint8_t* ap0 = a_base + 512u;
    const uint8_t* ap1 = a_base + 1536u;
    uint64_t kcnt;
    const uint8_t* wp;
    const uint32_t* qm = &kVnniQMul;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "vmovdqa64 0(%[wpb]), %%zmm30\n\t"
        "leaq 64(%[wpb]), %[wp]\n\t"
        "movq $63, %[kcnt]\n\t"
        VNNI_30x16_INIT
        ".p2align 5\n\t"
        "1:\n\t"
        VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
        "addq $1920, %[ap0]\n\t"
        "addq $1920, %[ap1]\n\t"
        "addq $1024, %[wp]\n\t"
        "decq %[kcnt]\n\t"
        "jnz 1b\n\t"
        VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
        VNNI_EPI_30x16_ALL(32)
        "addq $1920, %[ap0]\n\t"
        "addq $1920, %[ap1]\n\t"
        "addq $960, %[y]\n\t"
        "addq $120, %[rc]\n\t"
        "decq %[pic]\n\t"
        "jnz 0b\n\t"
        : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [rc]"+r"(rc), [kcnt]"=&r"(kcnt)
        : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

#define VNNI_HACC_ZERO(I) "vpxord %%zmm" #I ", %%zmm" #I ", %%zmm" #I "\n\t"
#define VNNI_HACC_LOAD(I) "vmovdqa64 " #I "*64(%[acc]), %%zmm" #I "\n\t"
#define VNNI_HACC_LOAD_RC(I) \
    "vmovdqa64 " #I "*64(%[acc]), %%zmm" #I "\n\t" \
    "vpaddd " #I "*4(%[rc])%{1to16%}, %%zmm" #I ", %%zmm" #I "\n\t"
#define VNNI_HACC_STORE(I) "vmovdqa64 %%zmm" #I ", " #I "*64(%[acc])\n\t"

// Fused L4 -> L5 stripe accumulator for 30x16 Split-CCD Worker 1 (eliminates 960 KiB y4 page!).
// HeadMode: 0 = first stripe (zero->acc), 1 = middle (acc->acc), 2 = last (acc+rc->epi->head), 3 = single (rc->epi->head).
template<int HeadMode>
VNNI_ISA __attribute__((noinline))
void panel_head_stripe_30x16(uint64_t k64_cnt, const uint8_t* a_stripe, const uint8_t* wp_stripe,
                             const uint32_t* bias, uint32_t* acc, uint8_t* y, const uint32_t* rc) {
    static_assert(HeadMode >= 0 && HeadMode <= 3);
    if (!k64_cnt) return;
    const uint8_t* ap0 = a_stripe + 512u;
    const uint8_t* ap1 = a_stripe + 1536u;
    const uint8_t* wp  = wp_stripe + 64u;
    uint64_t kcnt = k64_cnt - 1ull;
    const uint32_t* qm = &kVnniQMul;
    if constexpr (HeadMode == 0) {
        (void)bias; (void)y; (void)rc; (void)qm;
        asm volatile(
            "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
            VNNI_EPI_30_M(VNNI_HACC_ZERO)
            "testq %[kcnt], %[kcnt]\n\t"
            "jz 2f\n\t"
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
            "addq $1920, %[ap0]\n\t"
            "addq $1920, %[ap1]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            "2:\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
            VNNI_EPI_30_M(VNNI_HACC_STORE)
            : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"+r"(kcnt)
            : [acc]"r"(acc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    } else if constexpr (HeadMode == 1) {
        (void)bias; (void)y; (void)rc; (void)qm;
        asm volatile(
            "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
            VNNI_EPI_30_M(VNNI_HACC_LOAD)
            "testq %[kcnt], %[kcnt]\n\t"
            "jz 2f\n\t"
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
            "addq $1920, %[ap0]\n\t"
            "addq $1920, %[ap1]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            "2:\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
            VNNI_EPI_30_M(VNNI_HACC_STORE)
            : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"+r"(kcnt)
            : [acc]"r"(acc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    } else if constexpr (HeadMode == 2) {
        asm volatile(
            "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
            VNNI_EPI_30_M(VNNI_HACC_LOAD_RC)
            "testq %[kcnt], %[kcnt]\n\t"
            "jz 2f\n\t"
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
            "addq $1920, %[ap0]\n\t"
            "addq $1920, %[ap1]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            "2:\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
            VNNI_EPI_30x16_ALL(32)
            : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"+r"(kcnt)
            : [acc]"r"(acc), [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    } else {
        (void)acc;
        asm volatile(
            "vmovdqa64 -64(%[wp]), %%zmm30\n\t"
            VNNI_30x16_INIT
            "testq %[kcnt], %[kcnt]\n\t"
            "jz 2f\n\t"
            ".p2align 5\n\t"
            "1:\n\t"
            VNNI_Mx16_STEP16_PIPE(VNNI_30x16_FMA)
            "addq $1920, %[ap0]\n\t"
            "addq $1920, %[ap1]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            "2:\n\t"
            VNNI_Mx16_STEP16_LAST(VNNI_30x16_FMA)
            VNNI_EPI_30x16_ALL(32)
            : [ap0]"+r"(ap0), [ap1]"+r"(ap1), [wp]"+r"(wp), [kcnt]"+r"(kcnt)
            : [y]"r"(y), [bias]"r"(bias), [qm]"r"(qm), [rc]"r"(rc)
            : VNNI_CLOBBER_ALL_ZMM
        );
    }
}

// 64B-aligned non-temporal stream copy from L1D-hot stripe to cross-CCD ring slot (0 CCD-0 L3 pollution).
VNNI_ISA __attribute__((noinline))
void stream_copy_64b(uint8_t* dst, const uint8_t* src, size_t n_bytes) {
    size_t i = 0;
    for (; i + 256u <= n_bytes; i += 256u) {
        const __m512i v0 = _mm512_load_si512(reinterpret_cast<const __m512i*>(src + i + 0u));
        const __m512i v1 = _mm512_load_si512(reinterpret_cast<const __m512i*>(src + i + 64u));
        const __m512i v2 = _mm512_load_si512(reinterpret_cast<const __m512i*>(src + i + 128u));
        const __m512i v3 = _mm512_load_si512(reinterpret_cast<const __m512i*>(src + i + 192u));
        _mm512_stream_si512(reinterpret_cast<__m512i*>(dst + i + 0u),   v0);
        _mm512_stream_si512(reinterpret_cast<__m512i*>(dst + i + 64u),  v1);
        _mm512_stream_si512(reinterpret_cast<__m512i*>(dst + i + 128u), v2);
        _mm512_stream_si512(reinterpret_cast<__m512i*>(dst + i + 192u), v3);
    }
    for (; i < n_bytes; i += 64u) {
        const __m512i v = _mm512_load_si512(reinterpret_cast<const __m512i*>(src + i));
        _mm512_stream_si512(reinterpret_cast<__m512i*>(dst + i), v);
    }
}

#undef VNNI_HACC_ZERO
#undef VNNI_HACC_LOAD
#undef VNNI_HACC_LOAD_RC
#undef VNNI_HACC_STORE
#undef VNNI_30x16_INIT
#undef VNNI_30x16_FMA
#undef VNNI_EPI_30x16_ALL
#undef VNNI_24x16_INIT
#undef VNNI_24x16_FMA
#undef VNNI_EPI_24x16_ALL
#undef VNNI_16x16_INIT
#undef VNNI_16x16_FMA
#undef VNNI_EPI_16x16_ALL
#undef VNNI_Mx16_STEP16_PIPE
#undef VNNI_Mx16_STEP16_LAST
#undef VNNI_Mx16_STEP2_PIPE
#undef VNNI_Mx16_STEP2_LAST
#undef VNNI_EPI16_PROLOGUE
#undef VNNI_EPI16_MUL
#undef VNNI_EPI16_ADD
#undef VNNI_EPI16_PACK2
#undef VNNI_EPI_16_M
#undef VNNI_EPI_24_M
#undef VNNI_EPI_30_M
#undef VNNI_EPI_16_P
#undef VNNI_EPI_24_P
#undef VNNI_EPI_30_P
#undef VNNI_CLOBBER_ALL_ZMM

// Exact 8-way/16-way L2-calibrated W-stationary stripe tiling for 30x16 {1to16} AVX-512 VNNI:
//   - Zen 4 (1 MiB 8-way L2, 32 MiB CCD L3): stripe=12 panels (768 KiB W -> -7.8% total L2 misses, exact 64B Y lines!)
//   - Xeon SPR (2 MiB 16-way L2):            stripe=24 panels (1.50 MiB W -> 0 W L2 evictions, 3.57 MiB/u tot L3!)
struct VnniTile { unsigned chunk_u, stripe; };
VnniTile vnni_tile = {3u, 12u};

constexpr unsigned kVnniClaimMax = 90u;
constexpr size_t kVnniPageBytes = size_t(96u * 16u) * width; // 6,291,456 B (6.00 MiB)
static_assert(2u * kVnniPageBytes <= sizeof(Scratch::vnni_buf));
static_assert(12u <= max_job);

bool calculate_vnni(Args& arg, uint64_t first, unsigned units, uint8_t* output) {
    auto& s = arg.batch;
    uint8_t* base_arena = s.vnni_buf;
    uint8_t* page[2] = { base_arena, base_arena + kVnniPageBytes };
    uint32_t* rc_buf[2] = { s.row_corr, s.row_corr_next };
    const unsigned stripe = vnni_tile.stripe;

    for (unsigned u0 = 0; u0 < units; u0 += kVnniClaimMax) {
        if (closing.load() || stop.load()) return false;
        const unsigned rem = (units - u0 < kVnniClaimMax) ? (units - u0) : kVnniClaimMax;

        uint8_t* xbuf = page[1];
#if TPOW_VNNI_PACK16
        gen_x0_fast512(inputs_fast512, first + u0, rem, xbuf);
#else
        if (sha_ni) {
            amx_sha::gen_x0_xor80(inputs_sha, first + u0, rem, xbuf);
            xor80_inplace(xbuf, size_t(rem) * 1024u);
        } else {
            for (unsigned i = 0; i < rem * 32u; ++i)
                prg_block_scalar(inputs, (first + u0) * 32ull + i, xbuf + size_t(i) * 32u);
        }
#endif
        compute_rowcorr_k64(rem * 16u, xbuf, rc_buf[0]);
        constexpr unsigned n_panels = width / 16u; // 256 panels of 16 cols
        const uint8_t* w0_base = reinterpret_cast<const uint8_t*>(model->w);
        const uint32_t* b0_base = model->b;
        const bool use_30 = ((rem % 15u) == 0u);
        const bool use_24 = !use_30 && ((rem % 3u) == 0u);
        if (use_30) {
            const unsigned n_pi30 = (rem / 15u) * 8u; // 8x30 = 240 rows per 15 units
            // Wave #62 L2-hot pi-outer L0 + immediate L2-hot Y0 rowcorr (0 L3 reads, 0 DTLB thrash!)
            for (unsigned pi = 0; pi < n_pi30; ++pi) {
                if (closing.load() || stop.load()) return false;
                uint8_t* y_pi = page[0] + size_t(pi) * 122880u;
                panel_l0_30x16_pi(xbuf + size_t(pi) * 1920u, w0_base, b0_base, y_pi, rc_buf[0] + size_t(pi) * 30u);
                accum_rowcorr_stripe<30u, 3>(64ull, y_pi, rc_buf[1] + size_t(pi) * 30u);
            }
            bool pi_rev = true;
            for (int l = 1; l <= 4; ++l) {
                const uint8_t* src_page = page[(l - 1) & 1];
                uint8_t*       dst_page = page[l & 1];
                const uint32_t* rc_in   = rc_buf[l & 1];
                uint32_t*       rc_out  = rc_buf[(l + 1) & 1];
                const uint8_t* w_layer  = reinterpret_cast<const uint8_t*>(model->w + start(l));
                const uint32_t* b_layer = model->b + size_t(l) * width;
                unsigned stripe_idx = 0u;
                for (unsigned js = 0; js < n_panels; js += stripe, ++stripe_idx) {
                    if ((stripe_idx & 1u) == 0u && !budget()) return false;
                    const unsigned hi = (js + stripe < n_panels) ? (js + stripe) : n_panels;
                    const unsigned cnt = hi - js;
                    const uint64_t k64_cnt = uint64_t(cnt >> 2);
                    const size_t y_stripe_off = size_t(js >> 2) * 1920u;
                    const bool is_first = (js == 0u);
                    const bool is_last  = (hi == n_panels);
                    const uint8_t* pf_base = nullptr;
                    if (hi < n_panels) {
                        pf_base = w_layer + size_t(hi) * 65536u;
                    } else if (l < 4) {
                        pf_base = reinterpret_cast<const uint8_t*>(model->w + start(l + 1));
                    }
                    const unsigned pf_taps = (n_pi30 >= 4u) ? 4u : n_pi30;
                    const unsigned pf_start = n_pi30 - pf_taps;
                    for (unsigned pi_i = 0; pi_i < n_pi30; ++pi_i) {
                        if (closing.load() || stop.load()) return false;
                        const unsigned pi = pi_rev ? (n_pi30 - 1u - pi_i) : pi_i;
                        const bool p_rev = ((pi_i & 1u) != 0u);
                        const int p_start = p_rev ? int(hi - 1u) : int(js);
                        const int p_step  = p_rev ? -1 : 1;
                        const uint8_t* a_pi = src_page + size_t(pi) * 122880u;
                        uint8_t*       y_pi = dst_page + size_t(pi) * 122880u;
                        const uint32_t* rc_pi = rc_in + size_t(pi) * 30u;
                        uint32_t* rco_pi = rc_out + size_t(pi) * 30u;
                        if (pf_base && pi_i >= pf_start) {
                            const uint8_t* pfn = pf_base + size_t(pi_i - pf_start) * 16384u;
                            panel_hidden_30x16_stripe<1>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, pfn, rc_pi);
                        } else {
                            panel_hidden_30x16_stripe<0>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, nullptr, rc_pi);
                        }
                        // Wave #62 L1D-hot stripe-fused rowcorr (y_pi + y_stripe_off = 5.625 KiB just written!)
                        if (is_first && is_last)      accum_rowcorr_stripe<30u, 3>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else if (is_first)            accum_rowcorr_stripe<30u, 0>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else if (is_last)             accum_rowcorr_stripe<30u, 2>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else                          accum_rowcorr_stripe<30u, 1>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                    }
                    pi_rev = !pi_rev;
                }
            }
            constexpr unsigned kHeadSub30 = 15u; // 15 units = 8 x 30-row pi = 7.5 KiB in s.head (L1-hot)
            static_assert(kHeadSub30 <= (max_job > 15u ? max_job : 15u));
            const unsigned n_sub = rem / kHeadSub30;
            const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
            const uint32_t* b5 = model->b + 5u * width;
            for (unsigned si = 0; si < n_sub; ++si) {
                if (closing.load() || stop.load()) return false;
                const unsigned sb = pi_rev ? (n_sub - 1u - si) : si;
                const unsigned off = sb * kHeadSub30;
                const uint8_t* a_sub = page[0] + size_t(off) * 65536u;
                const uint32_t* rc_sub = rc_buf[1] + size_t(off) * 16u;
                uint8_t* h_dst = reinterpret_cast<uint8_t*>(s.head);
                for (unsigned pi = 0u; pi < 8u; ++pi) {
                    const uint8_t* a_p = a_sub + size_t(pi) * 122880u;
                    const uint32_t* rc_p = rc_sub + size_t(pi) * 30u;
                    uint8_t* h_p = h_dst + size_t(pi) * 960u;
                    if ((pi & 1u) == 0u) {
                        panel_head_30x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                        panel_head_30x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                    } else {
                        panel_head_30x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                        panel_head_30x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                    }
                }
                if (sha_ni) {
                    amx_sha::digest_batch_sha2(digest_sha, digest, first + u0 + off, kHeadSub30,
                                               s.head, output + (u0 + off) * 16u);
                } else {
                    for (unsigned i = 0; i < kHeadSub30; ++i)
                        tpow::unit_digest_512_mid(digest, first + u0 + off + i,
                                                  s.head + i * 128u, output + (u0 + off + i) * 16u);
                }
            }
        } else if (use_24) {
            const unsigned n_pi24 = (rem / 3u) * 2u; // 2x24 = 48 rows per 3 units
            for (unsigned pi = 0; pi < n_pi24; ++pi) {
                if (closing.load() || stop.load()) return false;
                uint8_t* y_pi = page[0] + size_t(pi) * 98304u;
                panel_l0_24x16_pi(xbuf + size_t(pi) * 1536u, w0_base, b0_base, y_pi, rc_buf[0] + size_t(pi) * 24u);
                accum_rowcorr_stripe<24u, 3>(64ull, y_pi, rc_buf[1] + size_t(pi) * 24u);
            }
            bool pi_rev = true;
            for (int l = 1; l <= 4; ++l) {
                const uint8_t* src_page = page[(l - 1) & 1];
                uint8_t*       dst_page = page[l & 1];
                const uint32_t* rc_in   = rc_buf[l & 1];
                uint32_t*       rc_out  = rc_buf[(l + 1) & 1];
                const uint8_t* w_layer  = reinterpret_cast<const uint8_t*>(model->w + start(l));
                const uint32_t* b_layer = model->b + size_t(l) * width;
                unsigned stripe_idx = 0u;
                for (unsigned js = 0; js < n_panels; js += stripe, ++stripe_idx) {
                    if ((stripe_idx & 1u) == 0u && !budget()) return false;
                    const unsigned hi = (js + stripe < n_panels) ? (js + stripe) : n_panels;
                    const unsigned cnt = hi - js;
                    const uint64_t k64_cnt = uint64_t(cnt >> 2);
                    const size_t y_stripe_off = size_t(js >> 2) * 1536u;
                    const bool is_first = (js == 0u);
                    const bool is_last  = (hi == n_panels);
                    const uint8_t* pf_base = nullptr;
                    if (hi < n_panels) {
                        pf_base = w_layer + size_t(hi) * 65536u;
                    } else if (l < 4) {
                        pf_base = reinterpret_cast<const uint8_t*>(model->w + start(l + 1));
                    }
                    const unsigned pf_taps = (n_pi24 >= 4u) ? 4u : n_pi24;
                    const unsigned pf_start = n_pi24 - pf_taps;
                    for (unsigned pi_i = 0; pi_i < n_pi24; ++pi_i) {
                        if (closing.load() || stop.load()) return false;
                        const unsigned pi = pi_rev ? (n_pi24 - 1u - pi_i) : pi_i;
                        const bool p_rev = ((pi_i & 1u) != 0u);
                        const int p_start = p_rev ? int(hi - 1u) : int(js);
                        const int p_step  = p_rev ? -1 : 1;
                        const uint8_t* a_pi = src_page + size_t(pi) * 98304u;
                        uint8_t*       y_pi = dst_page + size_t(pi) * 98304u;
                        const uint32_t* rc_pi = rc_in + size_t(pi) * 24u;
                        uint32_t* rco_pi = rc_out + size_t(pi) * 24u;
                        if (pf_base && pi_i >= pf_start) {
                            const uint8_t* pfn = pf_base + size_t(pi_i - pf_start) * 16384u;
                            panel_hidden_24x16_stripe<1>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, pfn, rc_pi);
                        } else {
                            panel_hidden_24x16_stripe<0>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, nullptr, rc_pi);
                        }
                        if (is_first && is_last)      accum_rowcorr_stripe<24u, 3>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else if (is_first)            accum_rowcorr_stripe<24u, 0>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else if (is_last)             accum_rowcorr_stripe<24u, 2>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else                          accum_rowcorr_stripe<24u, 1>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                    }
                    pi_rev = !pi_rev;
                }
            }
            constexpr unsigned kHeadSub24 = 9u; // 9 units = 6 x 24-row pi = 4.5 KiB in s.head (L1-hot)
            static_assert(kHeadSub24 <= max_job && (kHeadSub24 % 3u) == 0u);
            const unsigned n_sub = (rem + kHeadSub24 - 1u) / kHeadSub24;
            const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
            const uint32_t* b5 = model->b + 5u * width;
            for (unsigned si = 0; si < n_sub; ++si) {
                if (closing.load() || stop.load()) return false;
                const unsigned sb = pi_rev ? (n_sub - 1u - si) : si;
                const unsigned off = sb * kHeadSub24;
                const unsigned nu = (rem - off < kHeadSub24) ? (rem - off) : kHeadSub24;
                const uint8_t* a_sub = page[0] + size_t(off) * 65536u;
                const uint32_t* rc_sub = rc_buf[1] + size_t(off) * 16u;
                uint8_t* h_dst = reinterpret_cast<uint8_t*>(s.head);
                const unsigned n_pi_h = (nu / 3u) * 2u;
                for (unsigned pi = 0u; pi < n_pi_h; ++pi) {
                    const uint8_t* a_p = a_sub + size_t(pi) * 98304u;
                    const uint32_t* rc_p = rc_sub + size_t(pi) * 24u;
                    uint8_t* h_p = h_dst + size_t(pi) * 768u;
                    if ((pi & 1u) == 0u) {
                        panel_head_24x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                        panel_head_24x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                    } else {
                        panel_head_24x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                        panel_head_24x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                    }
                }
                if (sha_ni) {
                    amx_sha::digest_batch_sha2(digest_sha, digest, first + u0 + off, nu,
                                               s.head, output + (u0 + off) * 16u);
                } else {
                    for (unsigned i = 0; i < nu; ++i)
                        tpow::unit_digest_512_mid(digest, first + u0 + off + i,
                                                  s.head + i * 128u, output + (u0 + off + i) * 16u);
                }
            }
        } else {
            const unsigned n_pi16 = rem; // 1x16 = 16 rows per unit
            for (unsigned pi = 0; pi < n_pi16; ++pi) {
                if (closing.load() || stop.load()) return false;
                uint8_t* y_pi = page[0] + size_t(pi) * 65536u;
                panel_l0_16x16_pi(xbuf + size_t(pi) * 1024u, w0_base, b0_base, y_pi, rc_buf[0] + size_t(pi) * 16u);
                accum_rowcorr_stripe<16u, 3>(64ull, y_pi, rc_buf[1] + size_t(pi) * 16u);
            }
            bool pi_rev = true;
            for (int l = 1; l <= 4; ++l) {
                const uint8_t* src_page = page[(l - 1) & 1];
                uint8_t*       dst_page = page[l & 1];
                const uint32_t* rc_in   = rc_buf[l & 1];
                uint32_t*       rc_out  = rc_buf[(l + 1) & 1];
                const uint8_t* w_layer  = reinterpret_cast<const uint8_t*>(model->w + start(l));
                const uint32_t* b_layer = model->b + size_t(l) * width;
                unsigned stripe_idx = 0u;
                for (unsigned js = 0; js < n_panels; js += stripe, ++stripe_idx) {
                    if ((stripe_idx & 1u) == 0u && !budget()) return false;
                    const unsigned hi = (js + stripe < n_panels) ? (js + stripe) : n_panels;
                    const unsigned cnt = hi - js;
                    const uint64_t k64_cnt = uint64_t(cnt >> 2);
                    const size_t y_stripe_off = size_t(js >> 2) * 1024u;
                    const bool is_first = (js == 0u);
                    const bool is_last  = (hi == n_panels);
                    const uint8_t* pf_base = nullptr;
                    if (hi < n_panels) {
                        pf_base = w_layer + size_t(hi) * 65536u;
                    } else if (l < 4) {
                        pf_base = reinterpret_cast<const uint8_t*>(model->w + start(l + 1));
                    }
                    const unsigned pf_taps = (n_pi16 >= 4u) ? 4u : n_pi16;
                    const unsigned pf_start = n_pi16 - pf_taps;
                    for (unsigned pi_i = 0; pi_i < n_pi16; ++pi_i) {
                        if (closing.load() || stop.load()) return false;
                        const unsigned pi = pi_rev ? (n_pi16 - 1u - pi_i) : pi_i;
                        const bool p_rev = ((pi_i & 1u) != 0u);
                        const int p_start = p_rev ? int(hi - 1u) : int(js);
                        const int p_step  = p_rev ? -1 : 1;
                        const uint8_t* a_pi = src_page + size_t(pi) * 65536u;
                        uint8_t*       y_pi = dst_page + size_t(pi) * 65536u;
                        const uint32_t* rc_pi = rc_in + size_t(pi) * 16u;
                        uint32_t* rco_pi = rc_out + size_t(pi) * 16u;
                        if (pf_base && pi_i >= pf_start) {
                            const uint8_t* pfn = pf_base + size_t(pi_i - pf_start) * 16384u;
                            panel_hidden_16x16_stripe<1>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, pfn, rc_pi);
                        } else {
                            panel_hidden_16x16_stripe<0>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, nullptr, rc_pi);
                        }
                        if (is_first && is_last)      accum_rowcorr_stripe<16u, 3>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else if (is_first)            accum_rowcorr_stripe<16u, 0>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else if (is_last)             accum_rowcorr_stripe<16u, 2>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                        else                          accum_rowcorr_stripe<16u, 1>(k64_cnt, y_pi + y_stripe_off, rco_pi);
                    }
                    pi_rev = !pi_rev;
                }
            }
            constexpr unsigned kHeadSub16 = 8u;
            static_assert(kHeadSub16 <= max_job);
            const unsigned n_sub = (rem + kHeadSub16 - 1u) / kHeadSub16;
            const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
            const uint32_t* b5 = model->b + 5u * width;
            for (unsigned si = 0; si < n_sub; ++si) {
                if (closing.load() || stop.load()) return false;
                const unsigned sb = pi_rev ? (n_sub - 1u - si) : si;
                const unsigned off = sb * kHeadSub16;
                const unsigned nu = (rem - off < kHeadSub16) ? (rem - off) : kHeadSub16;
                const uint8_t* a_sub = page[0] + size_t(off) * 65536u;
                const uint32_t* rc_sub = rc_buf[1] + size_t(off) * 16u;
                uint8_t* h_dst = reinterpret_cast<uint8_t*>(s.head);
                for (unsigned pi = 0u; pi < nu; ++pi) {
                    const uint8_t* a_p = a_sub + size_t(pi) * 65536u;
                    const uint32_t* rc_p = rc_sub + size_t(pi) * 16u;
                    uint8_t* h_p = h_dst + size_t(pi) * 512u;
                    if ((pi & 1u) == 0u) {
                        panel_head_16x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                        panel_head_16x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                    } else {
                        panel_head_16x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                        panel_head_16x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                    }
                }
                if (sha_ni) {
                    amx_sha::digest_batch_sha2(digest_sha, digest, first + u0 + off, nu,
                                               s.head, output + (u0 + off) * 16u);
                } else {
                    for (unsigned i = 0; i < nu; ++i)
                        tpow::unit_digest_512_mid(digest, first + u0 + off + i,
                                                  s.head + i * 128u, output + (u0 + off + i) * 16u);
                }
            }
        }
    }
    return true;
}

// Split-CCD L3-resident hidden-layer sweep with serpentine stripe direction across slots
// so W1+W2 (32 MiB on CCD 0) and W3+W4 (32 MiB on CCD 1) stay ~90% resident in 32 MiB L3.
// When NtOut == true (Worker 0 L2 -> ring), each stripe lands in L1D-hot nt_tmp (5.6 KiB),
// computes rowcorr hot in L1D, then streams out via 64B-aligned vmovntdq (0 CCD-0 L3 eviction!).
template<unsigned MR, bool NtOut = false>
bool vnni_hidden_layer_split(int l, unsigned n_pi, const uint8_t* src_page, uint8_t* dst_page,
                             const uint32_t* rc_in, uint32_t* rc_out,
                             bool& pi_rev, bool rev_stripe, bool pf_next_layer,
                             uint8_t* nt_tmp = nullptr) {
    constexpr unsigned n_panels = width / 16u;
    constexpr size_t kPiBytes = size_t(MR) * 4096u;
    constexpr size_t kK64Bytes = size_t(MR) * 64u;
    const unsigned stripe = vnni_tile.stripe;
    const unsigned n_stripes = (n_panels + stripe - 1u) / stripe;
    const uint8_t* w_layer = reinterpret_cast<const uint8_t*>(model->w + start(l));
    const uint32_t* b_layer = model->b + size_t(l) * width;
    for (unsigned si = 0u; si < n_stripes; ++si) {
        if ((si & 1u) == 0u && !budget()) return false;
        const unsigned s_idx = rev_stripe ? (n_stripes - 1u - si) : si;
        const unsigned js = s_idx * stripe;
        const unsigned hi = (js + stripe < n_panels) ? (js + stripe) : n_panels;
        const unsigned cnt = hi - js;
        const uint64_t k64_cnt = uint64_t(cnt >> 2);
        const size_t y_stripe_off = size_t(js >> 2) * kK64Bytes;
        const bool is_first = (si == 0u);
        const bool is_last  = (si + 1u == n_stripes);
        const uint8_t* pf_base = nullptr;
        if (si + 1u < n_stripes) {
            const unsigned nxt_idx = rev_stripe ? (n_stripes - 2u - si) : (si + 1u);
            pf_base = w_layer + size_t(nxt_idx * stripe) * 65536u;
        } else if (pf_next_layer) {
            const unsigned nxt_js = rev_stripe ? ((n_stripes - 1u) * stripe) : 0u;
            pf_base = reinterpret_cast<const uint8_t*>(model->w + start(l + 1)) + size_t(nxt_js) * 65536u;
        }
        const unsigned pf_taps = (n_pi >= 4u) ? 4u : n_pi;
        const unsigned pf_start = n_pi - pf_taps;
        for (unsigned pi_i = 0u; pi_i < n_pi; ++pi_i) {
            if (closing.load() || stop.load()) return false;
            const unsigned pi = pi_rev ? (n_pi - 1u - pi_i) : pi_i;
            const bool p_rev = ((pi_i & 1u) != 0u);
            const int p_start = p_rev ? int(hi - 1u) : int(js);
            const int p_step  = p_rev ? -1 : 1;
            const uint8_t* a_pi = src_page + size_t(pi) * kPiBytes;
            uint8_t*       y_pi = NtOut ? nt_tmp : (dst_page + size_t(pi) * kPiBytes);
            const uint32_t* rc_pi = rc_in + size_t(pi) * MR;
            uint32_t* rco_pi = rc_out + size_t(pi) * MR;
            const uint8_t* pfn = (pf_base && pi_i >= pf_start) ? (pf_base + size_t(pi_i - pf_start) * 16384u) : nullptr;
            if constexpr (MR == 30u) {
                if (pfn) panel_hidden_30x16_stripe<1, NtOut>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, pfn, rc_pi, int(js));
                else     panel_hidden_30x16_stripe<0, NtOut>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, nullptr, rc_pi, int(js));
            } else if constexpr (MR == 24u) {
                if (pfn) panel_hidden_24x16_stripe<1, NtOut>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, pfn, rc_pi, int(js));
                else     panel_hidden_24x16_stripe<0, NtOut>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, nullptr, rc_pi, int(js));
            } else {
                if (pfn) panel_hidden_16x16_stripe<1, NtOut>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, pfn, rc_pi, int(js));
                else     panel_hidden_16x16_stripe<0, NtOut>(p_start, p_step, cnt, a_pi, w_layer, b_layer, y_pi, nullptr, rc_pi, int(js));
            }
            const uint8_t* y_st = NtOut ? nt_tmp : (y_pi + y_stripe_off);
            if (is_first && is_last)      accum_rowcorr_stripe<MR, 3>(k64_cnt, y_st, rco_pi);
            else if (is_first)            accum_rowcorr_stripe<MR, 0>(k64_cnt, y_st, rco_pi);
            else if (is_last)             accum_rowcorr_stripe<MR, 2>(k64_cnt, y_st, rco_pi);
            else                          accum_rowcorr_stripe<MR, 1>(k64_cnt, y_st, rco_pi);
            if constexpr (NtOut) {
                stream_copy_64b(dst_page + size_t(pi) * kPiBytes + y_stripe_off, nt_tmp, size_t(k64_cnt) * kK64Bytes);
            }
        }
        pi_rev = !pi_rev;
    }
    if constexpr (NtOut) _mm_sfence();
    return true;
}

// Worker 0 (CCD 0): L0 -> L1 -> NT-streamed L2 directly into SPSC ring slot (y2_out, rc2_out).
bool vnni_run_front_012(Args& arg, uint64_t first, unsigned rem, uint8_t* y2_out, uint32_t* rc2_out, bool rev_stripe) {
    auto& s = arg.batch;
    uint8_t* page0 = s.vnni_buf;
    uint8_t* page1 = s.vnni_buf + kVnniPageBytes;
    uint32_t* rc0 = s.row_corr;
    uint32_t* rc1 = s.row_corr_next;
    if (closing.load() || stop.load()) return false;
#if TPOW_VNNI_PACK16
    gen_x0_fast512(inputs_fast512, first, rem, page1);
#else
    if (sha_ni) {
        amx_sha::gen_x0_xor80(inputs_sha, first, rem, page1);
        xor80_inplace(page1, size_t(rem) * 1024u);
    } else {
        for (unsigned i = 0; i < rem * 32u; ++i)
            prg_block_scalar(inputs, first * 32ull + i, page1 + size_t(i) * 32u);
    }
#endif
    compute_rowcorr_k64(rem * 16u, page1, rc0);
    const uint8_t* w0_base = reinterpret_cast<const uint8_t*>(model->w);
    const uint32_t* b0_base = model->b;
    const bool use_30 = ((rem % 15u) == 0u);
    const bool use_24 = !use_30 && ((rem % 3u) == 0u);
    bool pi_rev = true;
    if (use_30) {
        const unsigned n_pi = (rem / 15u) * 8u;
        for (unsigned pi = 0u; pi < n_pi; ++pi) {
            if (closing.load() || stop.load()) return false;
            uint8_t* y_pi = page0 + size_t(pi) * 122880u;
            panel_l0_30x16_pi(page1 + size_t(pi) * 1920u, w0_base, b0_base, y_pi, rc0 + size_t(pi) * 30u);
            accum_rowcorr_stripe<30u, 3>(64ull, y_pi, rc1 + size_t(pi) * 30u);
        }
        if (!vnni_hidden_layer_split<30u, false>(1, n_pi, page0, page1, rc1, rc0, pi_rev, rev_stripe, true)) return false;
        if (!vnni_hidden_layer_split<30u, true>(2, n_pi, page1, y2_out, rc0, rc2_out, pi_rev, rev_stripe, false, page0)) return false;
    } else if (use_24) {
        const unsigned n_pi = (rem / 3u) * 2u;
        for (unsigned pi = 0u; pi < n_pi; ++pi) {
            if (closing.load() || stop.load()) return false;
            uint8_t* y_pi = page0 + size_t(pi) * 98304u;
            panel_l0_24x16_pi(page1 + size_t(pi) * 1536u, w0_base, b0_base, y_pi, rc0 + size_t(pi) * 24u);
            accum_rowcorr_stripe<24u, 3>(64ull, y_pi, rc1 + size_t(pi) * 24u);
        }
        if (!vnni_hidden_layer_split<24u, false>(1, n_pi, page0, page1, rc1, rc0, pi_rev, rev_stripe, true)) return false;
        if (!vnni_hidden_layer_split<24u, true>(2, n_pi, page1, y2_out, rc0, rc2_out, pi_rev, rev_stripe, false, page0)) return false;
    } else {
        const unsigned n_pi = rem;
        for (unsigned pi = 0u; pi < n_pi; ++pi) {
            if (closing.load() || stop.load()) return false;
            uint8_t* y_pi = page0 + size_t(pi) * 65536u;
            panel_l0_16x16_pi(page1 + size_t(pi) * 1024u, w0_base, b0_base, y_pi, rc0 + size_t(pi) * 16u);
            accum_rowcorr_stripe<16u, 3>(64ull, y_pi, rc1 + size_t(pi) * 16u);
        }
        if (!vnni_hidden_layer_split<16u, false>(1, n_pi, page0, page1, rc1, rc0, pi_rev, rev_stripe, true)) return false;
        if (!vnni_hidden_layer_split<16u, true>(2, n_pi, page1, y2_out, rc0, rc2_out, pi_rev, rev_stripe, false, page0)) return false;
    }
    return true;
}

// Worker 1 (CCD 1): L3 -> early pipe_tail release -> fused L4+L5 (30x16, 0 y4 page!) -> SHA-256 into output.
bool vnni_run_back_345(Args& arg, uint64_t first, unsigned rem, const uint8_t* y2_in, const uint32_t* rc2_in,
                       uint8_t* output, bool rev_stripe, uint64_t next_tail) {
    auto& s = arg.batch;
    uint8_t* page0 = s.vnni_buf;
    uint8_t* page1 = s.vnni_buf + kVnniPageBytes;
    uint32_t* rc0 = s.row_corr;
    uint32_t* rc1 = s.row_corr_next;
    const bool use_30 = ((rem % 15u) == 0u);
    const bool use_24 = !use_30 && ((rem % 3u) == 0u);
    bool pi_rev = true;
    const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
    const uint32_t* b5 = model->b + 5u * width;
    if (use_30) {
        const unsigned n_pi = (rem / 15u) * 8u; // kPipeMaxU == 15 -> n_pi == 8
        if (!vnni_hidden_layer_split<30u, false>(3, n_pi, y2_in, page1, rc2_in, rc0, pi_rev, rev_stripe, true)) return false;
        pipe_tail.store(next_tail); // Slot freed immediately after L3 finishes reading Y2!
        // Fused L4 + L5 stripe sweep directly through L1D-hot y4_tmp (5.6 KiB) + head_acc (30 KiB in page0):
        // eliminates 960 KiB y4 page write + readback completely!
        constexpr unsigned n_panels = width / 16u;
        const unsigned stripe = vnni_tile.stripe;
        const unsigned n_stripes = (n_panels + stripe - 1u) / stripe;
        const uint8_t* w4 = reinterpret_cast<const uint8_t*>(model->w + start(4));
        const uint32_t* b4 = model->b + 4u * width;
        uint32_t* head_acc0 = reinterpret_cast<uint32_t*>(page0);
        uint32_t* head_acc1 = head_acc0 + size_t(n_pi) * 480u;
        uint8_t*  y4_tmp    = page0 + ((size_t(n_pi) * 960u * sizeof(uint32_t) + 63u) & ~size_t(63u));
        uint8_t*  h_dst     = reinterpret_cast<uint8_t*>(s.head);
        for (unsigned si = 0u; si < n_stripes; ++si) {
            if ((si & 1u) == 0u && !budget()) return false;
            const unsigned s_idx = rev_stripe ? (n_stripes - 1u - si) : si;
            const unsigned js = s_idx * stripe;
            const unsigned hi = (js + stripe < n_panels) ? (js + stripe) : n_panels;
            const unsigned cnt = hi - js;
            const uint64_t k64_cnt = uint64_t(cnt >> 2);
            const size_t w5_off = size_t(js >> 2) * 1024u;
            const bool is_first = (si == 0u);
            const bool is_last  = (si + 1u == n_stripes);
            const uint8_t* pf_base = nullptr;
            if (si + 1u < n_stripes) {
                const unsigned nxt_idx = rev_stripe ? (n_stripes - 2u - si) : (si + 1u);
                pf_base = w4 + size_t(nxt_idx * stripe) * 65536u;
            }
            const unsigned pf_taps = (n_pi >= 4u) ? 4u : n_pi;
            const unsigned pf_start = n_pi - pf_taps;
            for (unsigned pi_i = 0u; pi_i < n_pi; ++pi_i) {
                if (closing.load() || stop.load()) return false;
                const unsigned pi = pi_rev ? (n_pi - 1u - pi_i) : pi_i;
                const bool p_rev = ((pi_i & 1u) != 0u);
                const int p_start = p_rev ? int(hi - 1u) : int(js);
                const int p_step  = p_rev ? -1 : 1;
                const uint8_t* a_pi = page1 + size_t(pi) * 122880u;
                const uint32_t* rc_pi = rc0 + size_t(pi) * 30u;
                uint32_t* rco_pi = rc1 + size_t(pi) * 30u;
                const uint8_t* pfn = (pf_base && pi_i >= pf_start) ? (pf_base + size_t(pi_i - pf_start) * 16384u) : nullptr;
                if (pfn) panel_hidden_30x16_stripe<1, true>(p_start, p_step, cnt, a_pi, w4, b4, y4_tmp, pfn, rc_pi, int(js));
                else     panel_hidden_30x16_stripe<0, true>(p_start, p_step, cnt, a_pi, w4, b4, y4_tmp, nullptr, rc_pi, int(js));
                uint32_t* ha0 = head_acc0 + size_t(pi) * 480u;
                uint32_t* ha1 = head_acc1 + size_t(pi) * 480u;
                uint8_t*  hp  = h_dst + size_t(pi) * 960u;
                if (is_first && is_last) {
                    accum_rowcorr_stripe<30u, 3>(k64_cnt, y4_tmp, rco_pi);
                    panel_head_stripe_30x16<3>(k64_cnt, y4_tmp, w5 + w5_off,          b5,      ha0, hp,       rco_pi);
                    panel_head_stripe_30x16<3>(k64_cnt, y4_tmp, w5 + 65536u + w5_off, b5 + 16, ha1, hp + 16u, rco_pi);
                } else if (is_first) {
                    accum_rowcorr_stripe<30u, 0>(k64_cnt, y4_tmp, rco_pi);
                    panel_head_stripe_30x16<0>(k64_cnt, y4_tmp, w5 + w5_off,          b5,      ha0, hp,       rco_pi);
                    panel_head_stripe_30x16<0>(k64_cnt, y4_tmp, w5 + 65536u + w5_off, b5 + 16, ha1, hp + 16u, rco_pi);
                } else if (is_last) {
                    accum_rowcorr_stripe<30u, 2>(k64_cnt, y4_tmp, rco_pi);
                    panel_head_stripe_30x16<2>(k64_cnt, y4_tmp, w5 + w5_off,          b5,      ha0, hp,       rco_pi);
                    panel_head_stripe_30x16<2>(k64_cnt, y4_tmp, w5 + 65536u + w5_off, b5 + 16, ha1, hp + 16u, rco_pi);
                } else {
                    accum_rowcorr_stripe<30u, 1>(k64_cnt, y4_tmp, rco_pi);
                    panel_head_stripe_30x16<1>(k64_cnt, y4_tmp, w5 + w5_off,          b5,      ha0, hp,       rco_pi);
                    panel_head_stripe_30x16<1>(k64_cnt, y4_tmp, w5 + 65536u + w5_off, b5 + 16, ha1, hp + 16u, rco_pi);
                }
            }
            pi_rev = !pi_rev;
        }
        if (sha_ni) amx_sha::digest_batch_sha2(digest_sha, digest, first, rem, s.head, output);
        else for (unsigned i = 0; i < rem; ++i) tpow::unit_digest_512_mid(digest, first + i, s.head + i * 128u, output + i * 16u);
    } else if (use_24) {
        const unsigned n_pi = (rem / 3u) * 2u;
        if (!vnni_hidden_layer_split<24u, false>(3, n_pi, y2_in, page1, rc2_in, rc0, pi_rev, rev_stripe, true)) return false;
        pipe_tail.store(next_tail);
        if (!vnni_hidden_layer_split<24u, false>(4, n_pi, page1, page0, rc0, rc1, pi_rev, rev_stripe, false)) return false;
        constexpr unsigned kHeadSub24 = 9u;
        const unsigned n_sub = (rem + kHeadSub24 - 1u) / kHeadSub24;
        for (unsigned si = 0u; si < n_sub; ++si) {
            if (closing.load() || stop.load()) return false;
            const unsigned sb = pi_rev ? (n_sub - 1u - si) : si;
            const unsigned off = sb * kHeadSub24;
            const unsigned nu = (rem - off < kHeadSub24) ? (rem - off) : kHeadSub24;
            const uint8_t* a_sub = page0 + size_t(off) * 65536u;
            const uint32_t* rc_sub = rc1 + size_t(off) * 16u;
            uint8_t* h_dst = reinterpret_cast<uint8_t*>(s.head);
            const unsigned n_pi_h = (nu / 3u) * 2u;
            for (unsigned pi = 0u; pi < n_pi_h; ++pi) {
                const uint8_t* a_p = a_sub + size_t(pi) * 98304u;
                const uint32_t* rc_p = rc_sub + size_t(pi) * 24u;
                uint8_t* h_p = h_dst + size_t(pi) * 768u;
                if ((pi & 1u) == 0u) {
                    panel_head_24x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                    panel_head_24x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                } else {
                    panel_head_24x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                    panel_head_24x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                }
            }
            if (sha_ni) amx_sha::digest_batch_sha2(digest_sha, digest, first + off, nu, s.head, output + off * 16u);
            else for (unsigned i = 0; i < nu; ++i) tpow::unit_digest_512_mid(digest, first + off + i, s.head + i * 128u, output + (off + i) * 16u);
        }
    } else {
        const unsigned n_pi = rem;
        if (!vnni_hidden_layer_split<16u>(3, n_pi, y2_in, page1, rc2_in, rc0, pi_rev, rev_stripe, true)) return false;
        pipe_tail.store(next_tail);
        if (!vnni_hidden_layer_split<16u>(4, n_pi, page1, page0, rc0, rc1, pi_rev, rev_stripe, false)) return false;
        constexpr unsigned kHeadSub16 = 8u;
        const unsigned n_sub = (rem + kHeadSub16 - 1u) / kHeadSub16;
        for (unsigned si = 0u; si < n_sub; ++si) {
            if (closing.load() || stop.load()) return false;
            const unsigned sb = pi_rev ? (n_sub - 1u - si) : si;
            const unsigned off = sb * kHeadSub16;
            const unsigned nu = (rem - off < kHeadSub16) ? (rem - off) : kHeadSub16;
            const uint8_t* a_sub = page0 + size_t(off) * 65536u;
            const uint32_t* rc_sub = rc1 + size_t(off) * 16u;
            uint8_t* h_dst = reinterpret_cast<uint8_t*>(s.head);
            for (unsigned pi = 0u; pi < nu; ++pi) {
                const uint8_t* a_p = a_sub + size_t(pi) * 65536u;
                const uint32_t* rc_p = rc_sub + size_t(pi) * 16u;
                uint8_t* h_p = h_dst + size_t(pi) * 512u;
                if ((pi & 1u) == 0u) {
                    panel_head_16x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                    panel_head_16x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                } else {
                    panel_head_16x16(1ull, a_p, w5 + 65536u, b5 + 16, h_p + 16u, rc_p);
                    panel_head_16x16(1ull, a_p, w5,          b5,      h_p,       rc_p);
                }
            }
            if (sha_ni) amx_sha::digest_batch_sha2(digest_sha, digest, first + off, nu, s.head, output + off * 16u);
            else for (unsigned i = 0; i < nu; ++i) tpow::unit_digest_512_mid(digest, first + off + i, s.head + i * 128u, output + (off + i) * 16u);
        }
    }
    return true;
}
#undef VNNI_ISA
#endif

// One worker owns one suffix interval and its B+1 independent slots.
// Input PRG bytes occupy the free slot only during L0. Odd-sized claims
// receive a zero-padded 16-row half tile, with no extra counter or digest.
template<bool profile>
bool calculate(Args& arg,uint64_t first,unsigned units,uint8_t* output) {
    auto& s=arg.batch;
    unsigned chunks=(units+plan.big-1)/plan.big;
    policy::Slots slots(chunks);
    unsigned size[8];
    arg.reverse=false;
    for (unsigned b=0;b<chunks;++b) {
        unsigned offset=b*plan.big, n=units-offset;
        if (n>plan.big) n=plan.big;
        size[b]=n;
        auto t=tick<profile>();
        auto* x=s.buf[slots.spare];
        for (unsigned i=0;i<n*32;++i) {
            uint64_t ctr=(first+offset)*32+i;
#if T8_NATIVE
            if (sha_ni) {
                amx_sha::prg(inputs,ctr,reinterpret_cast<uint8_t*>(x)+32*i);
                continue;
            }
#endif
            uint32_t words[8];
            tpow::prg_block_mid(inputs,ctr,words);
            for (auto& v:words) v=tpow::bswap32(v);
            __builtin_memcpy(x+32*i,words,32);
        }
        if (n&1) __builtin_memset(x+n*1024,0,1024);
        if constexpr(profile) arg.stats.part[0]+=tick<true>()-t;
        if (!layer<64,width,profile>(arg,16*int((n+1)&~1u),x,model->w,model->b,s.buf[b])) return false;
    }
    for (int l=1;l<=4;++l) for (unsigned b=0;b<chunks;++b) {
        arg.reverse=plan.serp && (b&1);
        int count=int((size[b]+1)&~1u)*16;
        if (!layer<width,width,profile>(arg,count,s.buf[slots.live[b]],model->w+start(l),
                                        model->b+l*width,s.buf[slots.spare])) return false;
        slots.publish(b);
    }
    arg.reverse=false;
    for (unsigned b=0;b<chunks;++b) {
        int count=int((size[b]+1)&~1u)*16;
        if (!layer<width,32,profile>(arg,count,s.buf[slots.live[b]],model->w+start(5),
                                  model->b+5*width,reinterpret_cast<int8_t*>(s.head))) return false;
        auto t=tick<profile>();
        for (unsigned i=0;i<size[b];++i) {
            unsigned off=b*plan.big+i;
#if T8_NATIVE
            if (sha_ni) amx_sha::digest(digest,first+off,s.head+i*128,output+off*16);
            else
#endif
                tpow::unit_digest_512_mid(digest,first+off,s.head+i*128,output+off*16);
        }
        if constexpr(profile) arg.stats.part[4]+=tick<true>()-t;
    }
    return true;
}

Job claim(const Args& arg) {
    (void)arg;
    unsigned raw = next.load();
    while (!closing.load() && budget()) {
        const bool locked = (raw & kLockBit) != 0u;
        const unsigned before = raw & ~kLockBit;
        const unsigned lim = locked ? claim_limit.load() : capacity;
        if (before >= lim) break;
#if TPOW_LATE_JOIN
        unsigned n;
        if (vnni_mode) {
            if (unlimited && capacity == 37u) {
                // check_cpu exercises ALL THREE microkernel paths: 15u/30u (30x16), 6u (24x16), 1u (16x16)!
                if (vnni_split_ccd) {
                    n = (before < 30u) ? 15u : ((before < 36u) ? (36u - before) : 1u);
                } else {
                    n = (before == 0u) ? 30u : ((before < 36u) ? (36u - before) : 1u);
                }
            } else if (vnni_split_ccd) {
                if (locked) {
                    const unsigned rem_l = lim - before;
                    n = (rem_l >= 15u) ? 15u : ((rem_l >= 6u) ? 6u : ((rem_l >= 3u) ? 3u : rem_l));
                } else if (before == 0u && !unlimited) {
                    // Fast 3u pipeline prime wakes Worker 1 in ~2.6 ms instead of ~13 ms.
                    n = 3u;
                } else {
                    const uint64_t eta = eta_end_ns.load();
                    if (eta != ~0ull) {
                        const uint64_t wall = now(CLOCK_MONOTONIC);
                        if (wall >= eta) {
                            n = 1u;
                        } else {
                            const uint64_t rem_ns = eta - wall;
                            if (rem_ns <= 20000000ull)      n = 1u;
                            else if (rem_ns <= 60000000ull) n = 3u;
                            else                            n = 15u;
                        }
                    } else {
                        const unsigned ds = drain_stage.load();
                        n = (ds >= 2u) ? 3u : 15u;
                    }
                }
            } else if (locked) {
                const unsigned rem_l = lim - before;
                n = (rem_l >= 15u) ? 15u : ((rem_l >= 3u) ? ((rem_l / 3u) * 3u) : rem_l);
            } else {
                const uint64_t eta = eta_end_ns.load();
                if (eta != ~0ull) {
                    const uint64_t wall = now(CLOCK_MONOTONIC);
                    if (wall >= eta) {
                        n = 1u;
                    } else {
                        const uint64_t rem_ns = eta - wall;
                        if (rem_ns <= 25000000ull)       n = 1u;
                        else if (rem_ns <= 80000000ull)  n = 3u;
                        else if (rem_ns <= 220000000ull) n = 15u;
                        else if (rem_ns <= 480000000ull) n = 45u;
                        else                             n = vnni_claim0;
                    }
                } else {
                    const unsigned ds = drain_stage.load();
                    n = (ds >= 2u) ? 3u : ((ds == 1u) ? 15u : vnni_claim0);
                }
            }
        } else {
            n = plan.big*(approaching.load() ? 1 : plan.batch);
        }
#else
        unsigned n = vnni_mode ? (vnni_split_ccd ? (approaching.load() ? 3u : 15u)
                                                 : (approaching.load() ? 3u : vnni_claim0))
                               : (plan.big*(approaching.load() ? 1 : plan.batch));
#endif
#if T8_NATIVE && TPOW_VNNI_SUFFIX
        if (vnni_split_ccd && n > kPipeMaxU) n = kPipeMaxU;
#endif
        if (n > lim - before) n = lim - before;
        if (!n) break;
        const unsigned desired = (before + n) | (locked ? kLockBit : 0u);
        if (next.claim(raw, desired)) return {before + n, n};
    }
    return {};
}

void consume(Args& arg) {
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    if (vnni_mode && vnni_split_ccd && plan.workers == 2) {
        if (arg.id == 0u) {
            uint64_t h = 0ull;
            while (!stop.load() && !closing.load()) {
                auto job = claim(arg);
                if (!job.count) break;
                unsigned spins = 0u;
                while (h - pipe_tail.load() >= uint64_t(kPipeSlots)) {
                    if (stop.load() || closing.load()) goto w0_exit;
                    _mm_pause();
                    if (++spins >= 256u) {
                        spins = 0u;
                        if (!budget()) goto w0_exit;
                        const timespec ts = {0, 10000};
                        (void)nanosleep(&ts, nullptr);
                    }
                }
                auto& slot = pipe_slots[h & kPipeMask];
                slot.first = end_unit - job.delta;
                slot.delta = job.delta;
                slot.count = job.count;
                if (!vnni_run_front_012(arg, slot.first, slot.count, slot.y2, slot.rc2, (h & 1u) != 0u)) break;
                ++h;
                pipe_head.store(h);
            }
        w0_exit:
            pipe_eof.store(true);
            return;
        } else {
            uint64_t t = 0ull;
            while (!stop.load() && !closing.load()) {
                unsigned spins = 0u;
                while (pipe_head.load() <= t) {
                    if (pipe_eof.load() && pipe_head.load() <= t) return;
                    if (stop.load() || closing.load()) return;
                    _mm_pause();
                    if (++spins >= 256u) {
                        spins = 0u;
                        if (!budget()) return;
                        const timespec ts = {0, 10000};
                        (void)nanosleep(&ts, nullptr);
                    }
                }
                auto& slot = pipe_slots[t & kPipeMask];
                const uint64_t first = slot.first;
                const unsigned delta = slot.delta;
                const unsigned count = slot.count;
                auto* dst = results + (max_units - delta) * 16;
                if (!vnni_run_back_345(arg, first, count, slot.y2, slot.rc2, dst, (t & 1u) != 0u, t + 1ull)) return;
                ++t;
                ready[(delta - count) / grain].store(count);
            }
            return;
        }
    }
#endif
    while (!stop.load() && !closing.load()) {
        auto job=claim(arg);
        if (!job.count) break;
        auto* dst=results+(max_units-job.delta)*16;
#if T8_NATIVE && TPOW_VNNI_SUFFIX
        if (vnni_mode) {
            if (!calculate_vnni(arg, end_unit - job.delta, job.count, dst)) break;
            ready[(job.delta - job.count) / grain].store(job.count);
            continue;
        }
#endif
#ifdef TPOW_AMX_BENCH
        if(mode==Mode::profile) {
            if(!calculate<true>(arg,end_unit-job.delta,job.count,dst)) break;
        } else
#endif
        if(!calculate<false>(arg,end_unit-job.delta,job.count,dst)) break;
        ready[(job.delta-job.count)/grain].store(job.count);
    }
}

#if T8_NATIVE
bool permission() { return syscall(SYS_arch_prctl,0x1023ul,18ul)==0; }
int topology(int cpu,const char* key) {
    char path[128];
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/topology/%s",cpu,key);
    FILE* f=fopen(path,"r");
    if (!f) return -1;
    int value=-1;
    if (fscanf(f,"%d",&value)!=1) value=-1;
    fclose(f);
    return value;
}
int l3_domain(int cpu) {
    char path[160];
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/cache/index3/shared_cpu_list",cpu);
    FILE* f=fopen(path,"r");
    if (f) {
        int value=-1;
        if (fscanf(f,"%d",&value)!=1) value=-1;
        fclose(f);
        if (value>=0) return value;
    }
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/cache/index3/id",cpu);
    f=fopen(path,"r");
    if (!f) return -1;
    int value=-1;
    if (fscanf(f,"%d",&value)!=1) value=-1;
    fclose(f);
    return value;
}
#if TPOW_VNNI_SUFFIX
unsigned detect_l2_kb(int cpu) {
    char path[160];
    snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cache/index2/size", cpu);
    if (FILE* f = fopen(path, "r")) {
        unsigned val = 0;
        char unit = 'K';
        const int nr = fscanf(f, "%u%c", &val, &unit);
        fclose(f);
        if (nr >= 1 && val > 0) {
            if (nr >= 2 && (unit == 'M' || unit == 'm')) return val * 1024u;
            return val;
        }
    }
    unsigned a = 0, b = 0, c = 0, d = 0;
    if (__get_cpuid(0, &a, &b, &c, &d)) {
        const bool is_amd = (b == 0x68747541u);
        const unsigned leaf = is_amd ? 0x8000001du : 0x04u;
        for (unsigned sub = 0; sub < 8u; ++sub) {
            if (!__get_cpuid_count(leaf, sub, &a, &b, &c, &d)) break;
            if ((a & 0x1fu) == 0u) break;
            if (((a >> 5) & 7u) == 2u) {
                const uint64_t ways  = ((b >> 22) & 0x3ffu) + 1ull;
                const uint64_t parts = ((b >> 12) & 0x3ffu) + 1ull;
                const uint64_t line  = (b & 0xfffu) + 1ull;
                const uint64_t sets  = uint64_t(c) + 1ull;
                const uint64_t kb = (ways * parts * line * sets) >> 10;
                if (kb >= 256ull && kb <= 16384ull) return unsigned(kb);
            }
        }
        if (is_amd && __get_cpuid(0x80000006u, &a, &b, &c, &d)) {
            const unsigned kb = (c >> 16) & 0xffffu;
            if (kb >= 256u && kb <= 16384u) return kb;
        }
    }
    return 1024u; // default Zen 4 1 MiB L2
}
unsigned detect_l3_kb(int cpu) {
    char path[160];
    snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cache/index3/size", cpu);
    if (FILE* f = fopen(path, "r")) {
        unsigned val = 0;
        char unit = 'K';
        const int nr = fscanf(f, "%u%c", &val, &unit);
        fclose(f);
        if (nr >= 1 && val > 0) {
            if (nr >= 2 && (unit == 'M' || unit == 'm')) return val * 1024u;
            return val;
        }
    }
    unsigned a = 0, b = 0, c = 0, d = 0;
    if (__get_cpuid(0, &a, &b, &c, &d)) {
        const bool is_amd = (b == 0x68747541u);
        const unsigned leaf = is_amd ? 0x8000001du : 0x04u;
        for (unsigned sub = 0; sub < 8u; ++sub) {
            if (!__get_cpuid_count(leaf, sub, &a, &b, &c, &d)) break;
            if ((a & 0x1fu) == 0u) break;
            if (((a >> 5) & 7u) == 3u) {
                const uint64_t ways  = ((b >> 22) & 0x3ffu) + 1ull;
                const uint64_t parts = ((b >> 12) & 0x3ffu) + 1ull;
                const uint64_t line  = (b & 0xfffu) + 1ull;
                const uint64_t sets  = uint64_t(c) + 1ull;
                const uint64_t kb = (ways * parts * line * sets) >> 10;
                if (kb >= 4096ull && kb <= 1048576ull) return unsigned(kb);
            }
        }
    }
    return 0u;
}
#endif
bool bind(Args& arg) {
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(arg.cpu,&mask);
    if (vnni_mode) {
        (void)pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask);
        unsigned a,b,c,d;
        if (((__get_cpuid_count(0x1f,0,&a,&b,&c,&d) && b) ||
             (__get_cpuid_count(0x0b,0,&a,&b,&c,&d) && b)) &&
            (((c>>8)&255)==1)) {
            arg.physical=d>>(a&31);
        } else {
            arg.physical=arg.id;
        }
        return true;
    }
    if (pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask) || !permission()) return false;
    unsigned a,b,c,d;
    if ((!__get_cpuid_count(0x1f,0,&a,&b,&c,&d) || !b) &&
        (!__get_cpuid_count(0x0b,0,&a,&b,&c,&d) || !b)) return false;
    if (((c>>8)&255)!=1) return false;
    arg.physical=d>>(a&31);
    return true;
}
#endif

#ifdef TPOW_AMX_BENCH
// This is a standalone, per-thread counter. The solver never calls perf.
int open_cycles() {
#if T8_NATIVE && defined(TPOW_PERF)
    perf_event_attr attr{};
    attr.type=PERF_TYPE_HARDWARE;
    attr.size=sizeof(attr);
    attr.config=PERF_COUNT_HW_CPU_CYCLES;
    attr.exclude_kernel=1;attr.exclude_hv=1;
    attr.pinned=1;
    return int(syscall(SYS_perf_event_open,&attr,0,-1,-1,0));
#else
    return -1;
#endif
}
#endif

void* worker(void* p) {
    auto& arg=*static_cast<Args*>(p);
#if T8_NATIVE
    if (!bind(arg)) { cancel(); return nullptr; }
#else
    arg.physical=arg.id;
#endif
    if (!synchronize(arg)) return nullptr;
    for (int i=0;i<plan.workers;++i)
        if (&args[i]!=&arg && args[i].physical==arg.physical) { cancel(); return nullptr; }
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    if (do_cpu_pack) {
        if (!pack_vnni_worker(mutable_model, cpu_seed, arg.id, unsigned(plan.workers))) return nullptr;
        if (!(vnni_split_ccd && plan.workers == 2)) {
            if (!synchronize(arg)) return nullptr;
        }
    }
#endif
#ifdef TPOW_AMX_BENCH
    if(mode==Mode::panel) {
        policy::Slots slots(plan.batch);
        for (unsigned b=0;b<plan.batch;++b) {
            arg.reverse=plan.serp && (b&1);
            if (!layer<width,width>(arg,16*int((plan.big+1)&~1u),arg.batch.buf[b],
                model->w+start(1),model->b+width,arg.batch.buf[slots.spare])) {
                cancel();
                break;
            }
            slots.publish(b);
        }
        return nullptr;
    }
    if(mode==Mode::profile || mode==Mode::counters) {
        int fd=mode==Mode::counters?open_cycles():-1;
        auto cpu=now(CLOCK_THREAD_CPUTIME_ID),start=tick<true>();
        consume(arg);
        arg.stats.total=tick<true>()-start;
        arg.stats.thread_ns=now(CLOCK_THREAD_CPUTIME_ID)-cpu;
        if(fd>=0) {
            if(read(fd,&arg.stats.cycles,8)!=8) arg.stats.cycles=0;
            close(fd);
        }
        return nullptr;
    }
#endif
    consume(arg);
    return nullptr;
}

void reset(const uint8_t* seed,uint64_t end,unsigned cap,bool cpuOnly) {
    cpu_start=now(CLOCK_PROCESS_CPUTIME_ID);
    wall_start=now(CLOCK_MONOTONIC);
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    vnni_claim0 = (cpuOnly ? (cap <= 48u ? 30u : kVnniClaimMax)
                           : (cap < 65536u ? 30u : kVnniClaimMax));
#endif
#if TPOW_LATE_JOIN
    if (vnni_mode && !cpuOnly && cap > 32760u) cap = 32760u;
#endif
    capacity=cpu_start && wall_start ? cap : 0;
    end_unit=end;
    unlimited=cpuOnly;
    deadline=0;
    auto sw=tpow::seed_words(seed);
    inputs=tpow::make_prg_midstate(sw,tpow::STREAM_X);
    digest=tpow::make_digest_midstate(sw);
#if T8_NATIVE
#if TPOW_VNNI_SUFFIX && TPOW_VNNI_PACK16
    inputs_fast512=make_fast_x0prg512(inputs);
#endif
    if (sha_ni) {
        inputs_sha=amx_sha::make_prg_sha_mid(inputs);
        digest_sha=amx_sha::make_digest_sha_mid(digest);
    }
#endif
    next.store(0); claim_limit.store(capacity); tail_locked.store(false);
    stop.store(false); closing.store(false); approaching.store(false);
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    pipe_head.store(0ull); pipe_tail.store(0ull); pipe_eof.store(false);
#endif
#if TPOW_LATE_JOIN
    drain_stage.store(0u);
    eta_end_ns.store(~0ull);
#endif
    for (unsigned i=0;i<capacity/grain;++i) ready[i].store(0);
    for (int i=0;i<plan.workers;++i) {
        args[i].id=i;
        args[i].phase.store(0);
#ifdef TPOW_AMX_BENCH
        args[i].stats={};
#endif
    }
}
unsigned wait_pool() {
    for (int i=0;i<active;++i) pthread_join(pool[i],nullptr);
    active=0;
    return completed();
}
unsigned cpu_run(const Model* weights,const uint8_t* seed,uint64_t end,unsigned n,uint64_t ns) {
    if (!n || n>max_units || n>end || n%grain) return 0;
    reset(seed,end,n,true);
    if (ns) deadline=wall_start+ns;
    launch(weights);
    return wait_pool();
}
} // namespace

bool supported() {
#if T8_NATIVE
    vnni_mode = false;
    unsigned a,b,c,d;
    if (!__get_cpuid(1,&a,&b,&c,&d) || !(c&bit_OSXSAVE) || !(c&bit_SSSE3)) return false;
    if (!__get_cpuid_count(7,0,&a,&b,&c,&d)) return false;
    sha_ni=(b&(1u<<29))!=0;
    if(!(b&(1u<<5))) return false;
    unsigned lo,hi;
    asm volatile("xgetbv" : "=a"(lo),"=d"(hi) : "c"(0));
    bool ok = false;
#if !TPOW_FORCE_VNNI
    {
#if TPOW_AMX_REQ_AVX2
        constexpr unsigned zmm=0;
#else
        constexpr unsigned zmm=(1u<<16)|(1u<<30)|(1u<<31);
#endif
        const unsigned required=zmm?0x600e6u:0x60006u;
        if ((b&zmm)==zmm && (d&0x03000000u)==0x03000000u && permission() && (lo&required)==required) {
            vnni_mode = false;
            ok = true;
        }
    }
#endif
#if TPOW_VNNI_SUFFIX
    if (!ok) {
        constexpr unsigned avx512_b = (1u<<16)|(1u<<30)|(1u<<31); // AVX512F | AVX512BW | AVX512VL
        constexpr unsigned avx512_c = (1u<<11);                   // AVX512_VNNI
        if ((b & avx512_b) == avx512_b && (c & avx512_c) == avx512_c && (lo & 0xe6u) == 0xe6u) {
            vnni_mode = true;
            ok = true;
        }
    }
#endif
    if (!ok) return false;
    cpu_set_t mask;
    if (sched_getaffinity(0,sizeof(mask),&mask)) return false;
    policy::Core cores[CPU_SETSIZE];
    int ids[max_threads], n=0;
    for (int i=0;i<CPU_SETSIZE;++i)
        if (CPU_ISSET(i,&mask)) cores[n++]={i,topology(i,"physical_package_id"),topology(i,"core_id"),l3_domain(i)};
    int found=max_threads;
    while(found>=2 && !policy::select(cores,n,ids,found)) --found;
    if(found<threads) return false;
    for (int i=0;i<found;++i) args[i].cpu=ids[i];
#if TPOW_VNNI_SUFFIX
    if (vnni_mode) {
        const unsigned l2_kb = detect_l2_kb(args[0].cpu);
        vnni_tile = (l2_kb >= 1536u) ? VnniTile{3u, 24u} : VnniTile{3u, 12u};
        const int l3_0 = l3_domain(args[0].cpu), l3_1 = l3_domain(args[1].cpu);
        const unsigned l3_kb = detect_l3_kb(args[0].cpu);
        vnni_split_ccd = (l3_0 >= 0 && l3_1 >= 0 && l3_0 != l3_1) ||
                         (l3_kb >= 49152u) ||
                         (l3_0 < 0 && l3_1 < 0 && l3_kb >= 32768u && args[0].cpu != args[1].cpu);
    } else {
        vnni_split_ccd = false;
    }
#endif
#ifdef MADV_HUGEPAGE
    {
        const uintptr_t p0 = reinterpret_cast<uintptr_t>(&args[0]) & ~uintptr_t(4095u);
        const uintptr_t p1 = (reinterpret_cast<uintptr_t>(&args[0]) + sizeof(args) + 4095u) & ~uintptr_t(4095u);
        (void)madvise(reinterpret_cast<void*>(p0), p1 - p0, MADV_HUGEPAGE);
#if TPOW_VNNI_SUFFIX
        const uintptr_t q0 = reinterpret_cast<uintptr_t>(&pipe_slots[0]) & ~uintptr_t(4095u);
        const uintptr_t q1 = (reinterpret_cast<uintptr_t>(&pipe_slots[0]) + sizeof(pipe_slots) + 4095u) & ~uintptr_t(4095u);
        (void)madvise(reinterpret_cast<void*>(q0), q1 - q0, MADV_HUGEPAGE);
#endif
    }
#endif
#if TPOW_VNNI_SUFFIX
    // Pre-fault the 2 x 12 MiB VNNI ping-pong arenas + Split-CCD Y2 ring during untimed tpow_init.
    if (vnni_mode) {
        for (int i = 0; i < plan.workers; ++i) {
            volatile uint8_t* p = args[i].batch.vnni_buf;
            for (size_t off = 0; off < sizeof(args[i].batch.vnni_buf); off += 4096u) p[off] = 0u;
            volatile uint32_t* r0 = args[i].batch.row_corr;
            volatile uint32_t* r1 = args[i].batch.row_corr_next;
            for (size_t off = 0; off < 96u * 16u; off += 1024u) { r0[off] = 0u; r1[off] = 0u; }
        }
        for (unsigned sl = 0u; sl < kPipeSlots; ++sl) {
            volatile uint8_t* p = pipe_slots[sl].y2;
            for (size_t off = 0; off < sizeof(pipe_slots[sl].y2); off += 4096u) p[off] = 0u;
            volatile uint32_t* r = pipe_slots[sl].rc2;
            for (size_t off = 0; off < kPipeMaxU * 16u; off += 1024u) r[off] = 0u;
        }
    }
#endif
#ifdef TPOW_AMX_BENCH
    allowed=found;
#endif
#elif defined(TPOW_AMX_BENCH)
    allowed=max_threads;
#endif
    return true;
}

bool uses_cpu_pack() { return vnni_mode; }

void begin(const uint8_t* seed,uint64_t end,uint64_t units) {
    reset(seed,end,policy::capacity(units),false);
}
void launch(const Model* weights) {
    do_cpu_pack = false;
    model=weights;
    for (active=0;active<plan.workers;++active)
        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
}
void launch_cpu(Model* weights, const uint8_t* seed) {
    do_cpu_pack = true;
    mutable_model = weights;
    model = weights;
    cpu_seed = tpow::seed_words(seed);
    for (active=0;active<plan.workers;++active)
        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
}
unsigned completed() {
    unsigned n=0;
    while (n<capacity) {
        unsigned size=ready[n/grain].load();
        if (!size) break;
        n+=size;
    }
    return n;
}
void observe(uint64_t n,uint64_t confirmed,unsigned batch,unsigned grid) {
    if (stop.load()) return;
    uint64_t nowWall=now(CLOCK_MONOTONIC);
    if (nowWall<wall_start || confirmed>n) { cancel(); return; }
    unsigned done=completed();
    // Two full GPU batches remain queued or about to be queued at
    // the penultimate observation. Step VNNI claims down 96 -> 18 -> 3 cleanly
    // so full-speed 96u claims run through Bundle 8 and 3u only runs in the final ~110 ms.
    const uint64_t lead = vnni_mode ? (uint64_t(2) * batch + done + grid)
                                    : (uint64_t(2) * batch + done + grid + 2 * plan.big * plan.batch * threads);
#if TPOW_LATE_JOIN
    if (vnni_mode) {
        const uint64_t rem = n - confirmed;
        // Predict exact pre_tail_l4 join timestamp (subtract completed CPU suffix + ~2 grids of
        // final-tail/pre-tail-L4 margin; caller passes effective GPU progress incl. deferred L12!).
        if (confirmed > 0u && nowWall > wall_start) {
            const uint64_t elapsed = nowWall - wall_start;
            const uint64_t margin = uint64_t(done) + 1ull * uint64_t(grid);
            const uint64_t join_target = (n > margin) ? (n - margin) : n;
            const uint64_t rem_join = (join_target > confirmed) ? (join_target - confirmed) : 0ull;
            const uint64_t est_rem = uint64_t((static_cast<unsigned __int128>(elapsed) * rem_join) / confirmed);
            eta_end_ns.store(nowWall + est_rem);
        }
        if (rem <= uint64_t(1) * batch + done + grid) {
            drain_stage.store(2u);
            approaching.store(true);
        } else if (rem <= lead) {
            const uint64_t eta = eta_end_ns.load();
            if (eta == ~0ull) {
                if (drain_stage.load() < 1u) drain_stage.store(1u);
                approaching.store(true);
            } else if (eta <= nowWall + 900000000ull) {
                approaching.store(true);
            }
        }
        return;
    }
#endif
    if (n - confirmed <= lead) approaching.store(true);
}
unsigned lock_tail(uint64_t left, unsigned snap_mod, uint64_t est_rem_ns) {
    if (!vnni_mode) return 0u;
    if (stop.load() || closing.load()) {
        const unsigned done = wait_pool();
        return done > left ? unsigned(left) : done;
    }
    const uint64_t wall_now = now(CLOCK_MONOTONIC);
    const uint64_t cpu_now  = now(CLOCK_PROCESS_CPUTIME_ID);
    const uint64_t elapsed  = (wall_now > wall_start) ? (wall_now - wall_start) : 0ull;
    const uint64_t used     = (cpu_now > cpu_start) ? (cpu_now - cpu_start) : 0ull;
    const unsigned done_now = completed();
    unsigned safe_u = 0u, max_u = 0u;
    if (done_now >= 30u && elapsed > 100000000ull && est_rem_ns > 2000000ull) {
        const uint64_t tgt_m = (vnni_target_milli > 2) ? uint64_t(vnni_target_milli - 2) : 1900ull;
        const uint64_t allow = uint64_t((static_cast<unsigned __int128>(elapsed + est_rem_ns) * tgt_m) / 1000ull);
        const uint64_t rem_cpu = (allow > used) ? (allow - used) : 0ull;
        // Conservative steady / snap-up safety factor (plus 7 ms Worker-1 pipeline drain margin
        // in Split-CCD mode) so CPU finishes cleanly during PreFinal L34 + Tail with 0 ms join stall.
        const uint64_t eff_rem = (vnni_split_ccd && est_rem_ns > 7000000ull) ? (est_rem_ns - 7000000ull)
                               : (vnni_split_ccd ? 0ull : est_rem_ns);
        uint64_t safe_dur = (eff_rem * (vnni_split_ccd ? 80ull : 75ull)) / 100ull;
        uint64_t max_dur  = (eff_rem * (vnni_split_ccd ? 90ull : 88ull)) / 100ull;
        if (rem_cpu / 2ull < safe_dur) safe_dur = rem_cpu / 2ull;
        if (rem_cpu / 2ull < max_dur)  max_dur  = rem_cpu / 2ull;
        if (safe_dur > 500000ull) {
            const uint64_t est_s = uint64_t((static_cast<unsigned __int128>(done_now) * safe_dur) / elapsed);
            safe_u = (est_s > 384ull) ? 384u : unsigned(est_s);
        }
        if (max_dur > 500000ull) {
            const uint64_t est_m = uint64_t((static_cast<unsigned __int128>(done_now) * max_dur) / elapsed);
            max_u = (est_m > 432ull) ? 432u : unsigned(est_m);
        }
    }
    const uint64_t cap_u = (left < uint64_t(capacity)) ? left : uint64_t(capacity);
    unsigned raw = next.load();
    for (;;) {
        const unsigned cur = raw & ~kLockBit;
        uint64_t target;
        if (uint64_t(cur) >= cap_u) {
            target = cap_u;
        } else {
            const uint64_t proj = uint64_t(done_now) + uint64_t(safe_u);
            target = (proj > uint64_t(cur)) ? proj : uint64_t(cur);
            if (target > cap_u) target = cap_u;
            if (snap_mod > 1u && left > target) {
                const unsigned r = unsigned((left - target) % uint64_t(snap_mod));
                if (r != 0u) {
                    const uint64_t up = target + uint64_t(r);
                    const uint64_t down_need = uint64_t(snap_mod - r);
                    if (up <= cap_u && up <= uint64_t(done_now) + uint64_t(max_u)) {
                        target = up;
                    } else if (target >= uint64_t(cur) + down_need) {
                        target -= down_need;
                    }
                }
            }
        }
        claim_limit.store(unsigned(target));
        if ((raw & kLockBit) != 0u) {
            tail_locked.store(true);
            return unsigned(target);
        }
        if (next.claim(raw, cur | kLockBit)) {
            tail_locked.store(true);
            return unsigned(target);
        }
    }
}
unsigned finish_locked() {
    return wait_pool();
}
unsigned join() {
    // A packer can leave before reaching phase two. Wake any peer
    // waiting in synchronize() before the host joins the worker pool.
    stop.store(true);
    closing.store(true);
    return wait_pool();
}
const uint8_t* suffix(unsigned n) { return results+(max_units-n)*16; }
bool check(const Model* weights,const uint8_t* seed,const uint8_t* reference) {
    const unsigned count=plan.big*plan.batch*plan.workers+grain;
    return cpu_run(weights,seed,count,count,0)==count &&
           __builtin_memcmp(suffix(count),reference,count*16)==0;
}
bool check_cpu(Model* weights,const uint8_t* seed,const uint8_t* reference) {
    // 37 units tests ALL THREE microkernels across both workers: 30u (30x16), 6u (24x16), 1u (16x16)!
    const unsigned count = 37u;
    reset(seed, count, count, true);
    launch_cpu(weights, seed);
    return wait_pool() == count && __builtin_memcmp(suffix(count), reference, count * 16u) == 0;
}
#ifdef TPOW_AMX_BENCH
int available() { return allowed; }
bool configure(Plan p) {
    if (active || !p.valid() || p.workers>allowed) return false;
    plan=p;
    return true;
}
Profile profile() {
    Profile q{};
    bool valid=true;
    for(int i=0;i<plan.workers;++i) {
        auto& r=args[i].stats;
        q.total+=r.total; q.cycles+=r.cycles; q.thread_ns+=r.thread_ns;
        valid=valid && r.cycles!=0;
        for(int j=0;j<5;++j) q.part[j]+=r.part[j];
    }
    if(!valid) q.cycles=0;
    return q;
}
unsigned run(const Model* weights,const uint8_t* seed,uint64_t end,unsigned n,Mode m,uint64_t ns) {
    mode=m;
    if(m==Mode::exact || m==Mode::profile || m==Mode::counters) return cpu_run(weights,seed,end,n,0);
    reset(seed,end,max_units,m==Mode::panel);
    if(m==Mode::timed) {
        deadline=wall_start+ns;
    }
    launch(weights);
    const unsigned done=wait_pool();
    return m==Mode::panel ? (stop.load()?0:plan.big*plan.batch*plan.workers) : done;
}
void prepare_panel(const Model* weights) {
    for(int i=0;i<plan.workers;++i) for(unsigned b=0;b<plan.batch;++b)
        __builtin_memcpy(args[i].batch.buf[b],weights->w+start(2)+i*rows*width,rows*width);
}
const int8_t* panel_output(int i,unsigned b) { return args[i].batch.buf[b ? b-1 : plan.batch]; }
#endif
} // namespace amx
#else
namespace amx {
bool supported() { return false; }
bool uses_cpu_pack() { return false; }
bool check(const Model*,const uint8_t*,const uint8_t*) { return false; }
bool check_cpu(Model*,const uint8_t*,const uint8_t*) { return false; }
void begin(const uint8_t*,uint64_t,uint64_t) {}
void launch(const Model*) {}
void launch_cpu(Model*,const uint8_t*) {}
unsigned completed() { return 0; }
void observe(uint64_t,uint64_t,unsigned,unsigned) {}
unsigned lock_tail(uint64_t,unsigned,uint64_t) { return 0; }
unsigned finish_locked() { return 0; }
unsigned join() { return 0; }
const uint8_t* suffix(unsigned) { return nullptr; }
#ifdef TPOW_AMX_BENCH
int available() {return 0;}
bool configure(Plan) {return false;}
Profile profile() {return {};}
unsigned run(const Model*,const uint8_t*,uint64_t,unsigned,Mode,uint64_t) {return 0;}
void prepare_panel(const Model*) {}
const int8_t* panel_output(int,unsigned) {return nullptr;}
#endif
}
#endif
