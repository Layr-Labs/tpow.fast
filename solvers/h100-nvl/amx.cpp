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
        alignas(64) uint8_t vnni_buf[2u * (96u * 16u * width)];
    };
    alignas(64) uint32_t head[max_job * 128];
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
alignas(64) Atomic<uint64_t> vnni_ns_per_unit;
#endif
unsigned vnni_claim0 = 24u;
unsigned vnni_claim_max = 96u;
bool vnni_same_l3 = false;
size_t vnni_l3_bytes = 32ull << 20;
unsigned vnni_nta_panels = 8u;
bool vnni_use_pipe = false;
bool vnni_use_coop = false;
static constexpr unsigned kVnniPipeChunk = 12u;
static constexpr unsigned kVnniPipeSlots = 4u;
static constexpr size_t kVnniPipeSlotBytes = size_t(((kVnniPipeChunk * 16u + 5u) / 6u) * 6u) * 4096ull;
struct alignas(64) VnniPipeMeta {
    uint64_t first;
    unsigned delta;
    unsigned count;
};
alignas(64) VnniPipeMeta vnni_pipe_meta[kVnniPipeSlots];
alignas(64) Atomic<unsigned> vnni_pipe_prod_seq;
alignas(64) Atomic<unsigned> vnni_pipe_cons_seq;
alignas(64) Atomic<bool> vnni_pipe_eof;
alignas(64) Atomic<bool> tail_locked;
alignas(64) bool claim_mtx = false;
struct ClaimLock {
    ClaimLock() {
        while (__atomic_exchange_n(&claim_mtx, true, __ATOMIC_ACQUIRE)) _mm_pause();
    }
    ~ClaimLock() {
        __atomic_store_n(&claim_mtx, false, __ATOMIC_RELEASE);
    }
};
alignas(64) Atomic<unsigned> next;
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
        const bool locked = tail_locked.load();
        int delay=policy::pause_ns(wall_start,cpu_start,wall,now(CLOCK_PROCESS_CPUTIME_ID),vnni_mode);
        if (delay<0) {
            if (locked) {
                const timespec ts={0, 40000};
                if (nanosleep(&ts,nullptr)!=0 && stop.load()) return false;
                continue;
            }
            return cancel();
        }
        if (!delay) return true;
        if (!locked && closing.load()) return false;
        if (vnni_mode && (approaching.load() || locked) && delay > 20000) delay = 20000;
        const timespec ts={0,delay};
        if (nanosleep(&ts,nullptr)!=0) return locked ? !stop.load() : cancel();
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

// Zero-spill (rsp_vec=0) 16-way vertical AVX-512 SHA-256 weight panel packer + direct VNNI store
// + vpdpbusd row-sum. Loops over the entire panel inside one VNNI_ISA function so GCC emits exactly
// 1 vzeroupper per panel (256 total vs 131,072 per-call transitions) before pure-SSE bias SHA-NI.
template<bool StreamStore>
VNNI_ISA __attribute__((noinline))
void pack_vnni_panel_fast512(const FastWeightPrg512& fm, unsigned j0, uint32_t stripes,
                             unsigned k64_blocks, unsigned g16_cnt, size_t k4_stride_bytes,
                             uint8_t* panel_w, int32_t rsum[4][16]) {
    alignas(64) static constexpr uint32_t K[64] = TPOW_SHA256_K;
    alignas(16) static constexpr uint8_t kBswap[16] = {3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12};
    alignas(64) static constexpr uint32_t kIv[8] = {
        0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
        0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u
    };

    for (unsigned k64 = 0; k64 < k64_blocks; ++k64) {
        uint8_t* k64_dst = panel_w + size_t(k64) * 16u * k4_stride_bytes;
        for (unsigned g = 0; g < g16_cnt; ++g) {
            int32_t* rsum16 = rsum[g];
            for (unsigned h2 = 0; h2 < 2u; ++h2) {
                const uint32_t base_c = (j0 + g * 16u) * stripes + k64 * 2u + h2;
                uint8_t* dst_base = k64_dst + size_t(h2 * 8u) * k4_stride_bytes + size_t(g) * 64u;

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
                const __m512i ones = _mm512_set1_epi8(1);
                __m512i rs = _mm512_load_si512(rsum16);

                const __m512i o0 = _mm512_shuffle_epi8(vnni_add_bcst32(a,   &kIv[0]), bswap_mask);
                const __m512i o1 = _mm512_shuffle_epi8(vnni_add_bcst32(b,   &kIv[1]), bswap_mask);
                const __m512i o2 = _mm512_shuffle_epi8(vnni_add_bcst32(c,   &kIv[2]), bswap_mask);
                const __m512i o3 = _mm512_shuffle_epi8(vnni_add_bcst32(d,   &kIv[3]), bswap_mask);
                const __m512i o4 = _mm512_shuffle_epi8(vnni_add_bcst32(e,   &kIv[4]), bswap_mask);
                const __m512i o5 = _mm512_shuffle_epi8(vnni_add_bcst32(f,   &kIv[5]), bswap_mask);
                const __m512i o6 = _mm512_shuffle_epi8(vnni_add_bcst32(g_s, &kIv[6]), bswap_mask);
                const __m512i o7 = _mm512_shuffle_epi8(vnni_add_bcst32(h,   &kIv[7]), bswap_mask);

                if constexpr (StreamStore) {
                    rs = _mm512_dpbusd_epi32(rs, ones, o0); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 0u * k4_stride_bytes), o0);
                    rs = _mm512_dpbusd_epi32(rs, ones, o1); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 1u * k4_stride_bytes), o1);
                    rs = _mm512_dpbusd_epi32(rs, ones, o2); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 2u * k4_stride_bytes), o2);
                    rs = _mm512_dpbusd_epi32(rs, ones, o3); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 3u * k4_stride_bytes), o3);
                    rs = _mm512_dpbusd_epi32(rs, ones, o4); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 4u * k4_stride_bytes), o4);
                    rs = _mm512_dpbusd_epi32(rs, ones, o5); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 5u * k4_stride_bytes), o5);
                    rs = _mm512_dpbusd_epi32(rs, ones, o6); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 6u * k4_stride_bytes), o6);
                    rs = _mm512_dpbusd_epi32(rs, ones, o7); _mm512_stream_si512(reinterpret_cast<__m512i*>(dst_base + 7u * k4_stride_bytes), o7);
                } else {
                    rs = _mm512_dpbusd_epi32(rs, ones, o0); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 0u * k4_stride_bytes), o0);
                    rs = _mm512_dpbusd_epi32(rs, ones, o1); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 1u * k4_stride_bytes), o1);
                    rs = _mm512_dpbusd_epi32(rs, ones, o2); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 2u * k4_stride_bytes), o2);
                    rs = _mm512_dpbusd_epi32(rs, ones, o3); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 3u * k4_stride_bytes), o3);
                    rs = _mm512_dpbusd_epi32(rs, ones, o4); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 4u * k4_stride_bytes), o4);
                    rs = _mm512_dpbusd_epi32(rs, ones, o5); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 5u * k4_stride_bytes), o5);
                    rs = _mm512_dpbusd_epi32(rs, ones, o6); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 6u * k4_stride_bytes), o6);
                    rs = _mm512_dpbusd_epi32(rs, ones, o7); _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + 7u * k4_stride_bytes), o7);
                }
                _mm512_store_si512(rsum16, rs);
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
        const __m512i x80 = _mm512_set1_epi32(int(0x80808080u));
        const __m512i o0 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(a,   &kIv[0]), bswap_mask), x80);
        const __m512i o1 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(b,   &kIv[1]), bswap_mask), x80);
        const __m512i o2 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(c,   &kIv[2]), bswap_mask), x80);
        const __m512i o3 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(d,   &kIv[3]), bswap_mask), x80);
        const __m512i o4 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(e,   &kIv[4]), bswap_mask), x80);
        const __m512i o5 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(f,   &kIv[5]), bswap_mask), x80);
        const __m512i o6 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(g_s, &kIv[6]), bswap_mask), x80);
        const __m512i o7 = _mm512_xor_si512(_mm512_shuffle_epi8(vnni_add_bcst32(h,   &kIv[7]), bswap_mask), x80);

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

VNNI_ISA __attribute__((noinline))
void transpose16x16_accum(const uint32_t* src16x16, uint8_t* dst_base,
                          size_t k4_stride_bytes, int32_t* rsum16) {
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
    __m512i rs = _mm512_load_si512(rsum16);
    const __m512i ones = _mm512_set1_epi8(1);
    #pragma GCC unroll 4
    for (int c = 0; c < 4; ++c) {
        __m512i v0 = _mm512_shuffle_i32x4(u[0 + c],  u[4 + c],  0x44);
        __m512i v1 = _mm512_shuffle_i32x4(u[0 + c],  u[4 + c],  0xEE);
        __m512i v2 = _mm512_shuffle_i32x4(u[8 + c],  u[12 + c], 0x44);
        __m512i v3 = _mm512_shuffle_i32x4(u[8 + c],  u[12 + c], 0xEE);
        __m512i w0 = _mm512_shuffle_i32x4(v0, v2, 0x88);
        __m512i w1 = _mm512_shuffle_i32x4(v0, v2, 0xDD);
        __m512i w2 = _mm512_shuffle_i32x4(v1, v3, 0x88);
        __m512i w3 = _mm512_shuffle_i32x4(v1, v3, 0xDD);
        rs = _mm512_dpbusd_epi32(rs, ones, w0);
        rs = _mm512_dpbusd_epi32(rs, ones, w1);
        rs = _mm512_dpbusd_epi32(rs, ones, w2);
        rs = _mm512_dpbusd_epi32(rs, ones, w3);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(0 + c)  * k4_stride_bytes), w0);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(4 + c)  * k4_stride_bytes), w1);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(8 + c)  * k4_stride_bytes), w2);
        _mm512_store_si512(reinterpret_cast<__m512i*>(dst_base + size_t(12 + c) * k4_stride_bytes), w3);
    }
    _mm512_store_si512(rsum16, rs);
    _mm256_zeroupper();
}

VNNI_ISA __attribute__((noinline)) void vnni_zeroupper() { _mm256_zeroupper(); }

// Contiguous 64-col panel packer (32-col for L5): 16-way zero-spill AVX-512 SHA-256 + direct VNNI store
// + vpdpbusd row-sum + hoisted vzeroupper once per panel (zero AVX-SSE transition penalty).
bool pack_vnni_worker(Model* dst, const tpow::SeedWords& sw, unsigned worker_id, unsigned n_workers) {
    // In Split-CCD L0..L2 || L3..L5 pipeline mode (n_workers == 2):
    //   Worker 0 packs L2 -> L1 -> L0 (30.25 MiB cache-allocated directly into CCD 0's 32 MiB L3, 8 panels streamed)
    //   Worker 1 packs L4 -> L3 -> L5 (30.125 MiB cache-allocated directly into CCD 1's 32 MiB L3, 8 panels streamed)
    const bool split_pack = vnni_use_pipe && (n_workers == 2u);
    const unsigned nta_lim = vnni_nta_panels;
    const int w0_layers[3] = {2, 1, 0};
    const int w1_layers[3] = {4, 3, 5};
    const int n_steps = split_pack ? 3 : 6;
    for (int si = 0; si < n_steps; ++si) {
        const int l = split_pack ? ((worker_id == 0u) ? w0_layers[si] : w1_layers[si]) : (5 - si);
        const unsigned in = in_width(l), out = out_width(l);
        const unsigned stripes = in / 32u, k64_blocks = in / 64u;
        const unsigned nr_layer = (l == 5) ? 32u : 64u;
        const unsigned n_panels = out / nr_layer;
        const unsigned g16_cnt = nr_layer / 16u;
        const size_t k4_stride = size_t(nr_layer) * 4u;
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
            if (stop.load() || (!tail_locked.load() && closing.load())) return false;
            const unsigned j0 = p * nr_layer;
            uint8_t* panel_w = dst_w + size_t(j0) * in;
            alignas(64) int32_t rsum[4][16]{};
#if TPOW_VNNI_PACK16
            const bool stream_panel = split_pack
                ? ((l == 2 || l == 4) && p < nta_lim)
                : ((!vnni_use_pipe && l >= 2) || (vnni_use_pipe && vnni_l3_bytes < (76ull << 20) && l >= 2));
            if (stream_panel)
                pack_vnni_panel_fast512<true>(fm_w, j0, stripes, k64_blocks, g16_cnt, k4_stride, panel_w, rsum);
            else
                pack_vnni_panel_fast512<false>(fm_w, j0, stripes, k64_blocks, g16_cnt, k4_stride, panel_w, rsum);
#else
            alignas(64) uint32_t tmp[16][16];
            for (unsigned k64 = 0; k64 < k64_blocks; ++k64) {
                uint8_t* k64_dst = panel_w + size_t(k64) * 16u * k4_stride;
                for (unsigned g = 0; g < g16_cnt; ++g) {
                    const unsigned row_base = j0 + g * 16u;
                    if (sha_ni) {
                        amx_sha::gen_16x64(mw_sha, row_base, stripes, k64, &tmp[0][0]);
                    } else {
                        for (unsigned r = 0; r < 16; ++r) {
                            const uint64_t c0 = uint64_t(row_base + r) * stripes + uint64_t(k64) * 2ull;
                            uint8_t* row_dst = reinterpret_cast<uint8_t*>(tmp[r]);
                            prg_block_scalar(mw_raw, c0, row_dst);
                            prg_block_scalar(mw_raw, c0 + 1ull, row_dst + 32);
                        }
                    }
                    transpose16x16_accum(&tmp[0][0], k64_dst + size_t(g) * 64u, k4_stride, rsum[g]);
                }
            }
#endif
            for (unsigned g = 0; g < g16_cnt; ++g) {
                alignas(64) uint32_t braw[16];
                const unsigned jb = j0 + g * 16u;
                if (sha_ni) {
                    amx_sha::gen_biases_16(mb_sha, jb, braw);
                } else {
                    const uint64_t bc = uint64_t(jb) / 8ull;
                    prg_block_scalar(mb_raw, bc, reinterpret_cast<uint8_t*>(braw));
                    prg_block_scalar(mb_raw, bc + 1ull, reinterpret_cast<uint8_t*>(braw + 8));
                }
                for (unsigned r = 0; r < 16; ++r) {
                    uint32_t b_mul = (braw[r] - uint32_t(128 * rsum[g][r])) * tpow::Q_MUL;
                    if (l < 5) b_mul += 0x80000000u;
                    dst_b[jb + r] = b_mul;
                }
            }
        }
    }
    _mm_sfence();
    return true;
}

VNNI_ISA __attribute__((noinline))
void xor80_inplace(uint8_t* ptr, size_t n_bytes) {
    const __m512i mask = _mm512_set1_epi8(char(0x80));
    for (size_t i = 0; i < n_bytes; i += 64) {
        __m512i v = _mm512_loadu_si512(ptr + i);
        _mm512_storeu_si512(ptr + i, _mm512_xor_si512(v, mask));
    }
    _mm256_zeroupper();
}

// Zero-spill (rsp_vec = 0) op-cache-fit u1 6x64 AVX-512 VNNI microkernels:
//   zmm0..zmm23  = 6 rows x 4 ZMMs (64 cols) int32 accumulators (0.417 loads/FMA!)
//   zmm24..zmm29 = 6 broadcast A rows from contiguous [pi][k64][r=0..5][0..63] (24 KiB/pi < 32 KiB Zen-4 L1D!)
//   zmm30..zmm31 = 2 ping-pong W ZMMs (earlyw load schedule hides W L1/L2 latency)
//   64B-aligned single-store PACK64 epilogue (vpackusdw/wb + vpermd + vmovdqa64, 0 microcoded vpmovdb-to-mem!)
alignas(64) static constexpr uint32_t kVnniPermDeint[16] = {
    0, 4, 8, 12,  1, 5, 9, 13,  2, 6, 10, 14,  3, 7, 11, 15
};

#define VNNI_STEP_6x64_EARLYW(QOFF, WOFF) \
    "vmovdqa64 " #WOFF "+0(%[wp]), %%zmm30\n\t" \
    "vpbroadcastd " #QOFF "+0(%[ap]), %%zmm24\n\t" \
    "vpbroadcastd " #QOFF "+64(%[ap]), %%zmm25\n\t" \
    "vpbroadcastd " #QOFF "+128(%[ap]), %%zmm26\n\t" \
    "vmovdqa64 " #WOFF "+64(%[wp]), %%zmm31\n\t" \
    "vpbroadcastd " #QOFF "+192(%[ap]), %%zmm27\n\t" \
    "vpbroadcastd " #QOFF "+256(%[ap]), %%zmm28\n\t" \
    "vpbroadcastd " #QOFF "+320(%[ap]), %%zmm29\n\t" \
    "vpdpbusd %%zmm30, %%zmm24, %%zmm0\n\t" \
    "vpdpbusd %%zmm30, %%zmm25, %%zmm4\n\t" \
    "vpdpbusd %%zmm30, %%zmm26, %%zmm8\n\t" \
    "vpdpbusd %%zmm30, %%zmm27, %%zmm12\n\t" \
    "vpdpbusd %%zmm30, %%zmm28, %%zmm16\n\t" \
    "vpdpbusd %%zmm30, %%zmm29, %%zmm20\n\t" \
    "vmovdqa64 " #WOFF "+128(%[wp]), %%zmm30\n\t" \
    "vpdpbusd %%zmm31, %%zmm24, %%zmm1\n\t" \
    "vpdpbusd %%zmm31, %%zmm25, %%zmm5\n\t" \
    "vpdpbusd %%zmm31, %%zmm26, %%zmm9\n\t" \
    "vpdpbusd %%zmm31, %%zmm27, %%zmm13\n\t" \
    "vpdpbusd %%zmm31, %%zmm28, %%zmm17\n\t" \
    "vpdpbusd %%zmm31, %%zmm29, %%zmm21\n\t" \
    "vmovdqa64 " #WOFF "+192(%[wp]), %%zmm31\n\t" \
    "vpdpbusd %%zmm30, %%zmm24, %%zmm2\n\t" \
    "vpdpbusd %%zmm30, %%zmm25, %%zmm6\n\t" \
    "vpdpbusd %%zmm30, %%zmm26, %%zmm10\n\t" \
    "vpdpbusd %%zmm30, %%zmm27, %%zmm14\n\t" \
    "vpdpbusd %%zmm30, %%zmm28, %%zmm18\n\t" \
    "vpdpbusd %%zmm30, %%zmm29, %%zmm22\n\t" \
    "vpdpbusd %%zmm31, %%zmm24, %%zmm3\n\t" \
    "vpdpbusd %%zmm31, %%zmm25, %%zmm7\n\t" \
    "vpdpbusd %%zmm31, %%zmm26, %%zmm11\n\t" \
    "vpdpbusd %%zmm31, %%zmm27, %%zmm15\n\t" \
    "vpdpbusd %%zmm31, %%zmm28, %%zmm19\n\t" \
    "vpdpbusd %%zmm31, %%zmm29, %%zmm23\n\t"

#define VNNI_EPILOGUE_PACK64_ROW_64(R, C0, C1, C2, C3) \
    "vpmulld %%zmm24, %%" #C0 ", %%" #C0 "\n\t" \
    "vpmulld %%zmm24, %%" #C1 ", %%" #C1 "\n\t" \
    "vpmulld %%zmm24, %%" #C2 ", %%" #C2 "\n\t" \
    "vpmulld %%zmm24, %%" #C3 ", %%" #C3 "\n\t" \
    "vpaddd  %%zmm25, %%" #C0 ", %%" #C0 "\n\t" \
    "vpaddd  %%zmm26, %%" #C1 ", %%" #C1 "\n\t" \
    "vpaddd  %%zmm27, %%" #C2 ", %%" #C2 "\n\t" \
    "vpaddd  %%zmm28, %%" #C3 ", %%" #C3 "\n\t" \
    "vpsrld  $24, %%" #C0 ", %%" #C0 "\n\t" \
    "vpsrld  $24, %%" #C1 ", %%" #C1 "\n\t" \
    "vpsrld  $24, %%" #C2 ", %%" #C2 "\n\t" \
    "vpsrld  $24, %%" #C3 ", %%" #C3 "\n\t" \
    "vpackusdw %%" #C1 ", %%" #C0 ", %%" #C0 "\n\t" \
    "vpackusdw %%" #C3 ", %%" #C2 ", %%" #C2 "\n\t" \
    "vpackuswb %%" #C2 ", %%" #C0 ", %%" #C0 "\n\t" \
    "vpermd %%" #C0 ", %%zmm29, %%" #C0 "\n\t" \
    "vmovdqa64 %%" #C0 ", " #R "*64(%[y])\n\t"

#define VNNI_EPI_6x64_ALL \
    "vpbroadcastd (%[qm]), %%zmm24\n\t" \
    "vmovdqu32   0(%[bias]), %%zmm25\n\t" \
    "vmovdqu32  64(%[bias]), %%zmm26\n\t" \
    "vmovdqu32 128(%[bias]), %%zmm27\n\t" \
    "vmovdqu32 192(%[bias]), %%zmm28\n\t" \
    "vmovdqa64 (%[pm]), %%zmm29\n\t" \
    VNNI_EPILOGUE_PACK64_ROW_64(0, zmm0,  zmm1,  zmm2,  zmm3) \
    VNNI_EPILOGUE_PACK64_ROW_64(1, zmm4,  zmm5,  zmm6,  zmm7) \
    VNNI_EPILOGUE_PACK64_ROW_64(2, zmm8,  zmm9,  zmm10, zmm11) \
    VNNI_EPILOGUE_PACK64_ROW_64(3, zmm12, zmm13, zmm14, zmm15) \
    VNNI_EPILOGUE_PACK64_ROW_64(4, zmm16, zmm17, zmm18, zmm19) \
    VNNI_EPILOGUE_PACK64_ROW_64(5, zmm20, zmm21, zmm22, zmm23)

#define VNNI_ZERO_0_23 \
    "vpxord %%zmm0, %%zmm0, %%zmm0\n\t"   "vpxord %%zmm1, %%zmm1, %%zmm1\n\t" \
    "vpxord %%zmm2, %%zmm2, %%zmm2\n\t"   "vpxord %%zmm3, %%zmm3, %%zmm3\n\t" \
    "vpxord %%zmm4, %%zmm4, %%zmm4\n\t"   "vpxord %%zmm5, %%zmm5, %%zmm5\n\t" \
    "vpxord %%zmm6, %%zmm6, %%zmm6\n\t"   "vpxord %%zmm7, %%zmm7, %%zmm7\n\t" \
    "vpxord %%zmm8, %%zmm8, %%zmm8\n\t"   "vpxord %%zmm9, %%zmm9, %%zmm9\n\t" \
    "vpxord %%zmm10, %%zmm10, %%zmm10\n\t" "vpxord %%zmm11, %%zmm11, %%zmm11\n\t" \
    "vpxord %%zmm12, %%zmm12, %%zmm12\n\t" "vpxord %%zmm13, %%zmm13, %%zmm13\n\t" \
    "vpxord %%zmm14, %%zmm14, %%zmm14\n\t" "vpxord %%zmm15, %%zmm15, %%zmm15\n\t" \
    "vpxord %%zmm16, %%zmm16, %%zmm16\n\t" "vpxord %%zmm17, %%zmm17, %%zmm17\n\t" \
    "vpxord %%zmm18, %%zmm18, %%zmm18\n\t" "vpxord %%zmm19, %%zmm19, %%zmm19\n\t" \
    "vpxord %%zmm20, %%zmm20, %%zmm20\n\t" "vpxord %%zmm21, %%zmm21, %%zmm21\n\t" \
    "vpxord %%zmm22, %%zmm22, %%zmm22\n\t" "vpxord %%zmm23, %%zmm23, %%zmm23\n\t"

#define VNNI_CLOBBER_ALL_ZMM \
    "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5","zmm6","zmm7", \
    "zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14","zmm15", \
    "zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
    "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30","zmm31", \
    "cc","memory"

VNNI_ISA __attribute__((noinline))
void panel_l0_6x64(uint64_t pi_cnt, const uint8_t* ap, const uint8_t* wp_base,
                   const uint32_t* bias, uint8_t* y) {
    if (!pi_cnt) return;
    const uint32_t* qm = &kVnniQMul;
    const uint32_t* pm = kVnniPermDeint;
    uint64_t qcnt;
    const uint8_t* wp;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "movq %[wpb], %[wp]\n\t"
        "movq $16, %[qcnt]\n\t"
        VNNI_ZERO_0_23
        ".p2align 4\n\t"
        "1:\n\t"
        VNNI_STEP_6x64_EARLYW(0, 0)
        "addq $4, %[ap]\n\t"
        "addq $256, %[wp]\n\t"
        "decq %[qcnt]\n\t"
        "jnz 1b\n\t"
        VNNI_EPI_6x64_ALL
        "addq $320, %[ap]\n\t"
        "addq $24576, %[y]\n\t"
        "decq %[pic]\n\t"
        "jnz 0b\n\t"
        : [ap]"+r"(ap), [y]"+r"(y), [pic]"+r"(pi_cnt), [wp]"=&r"(wp), [qcnt]"=&r"(qcnt)
        : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm), [pm]"r"(pm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

// Op-cache-fit u1 K=4096 6x64 panel runner (38-insn inner loop + 64B PACK64 store epilogue, rsp_vec=0, vzu=1).
template<int PfMode>
VNNI_ISA __attribute__((noinline))
void panel_hidden_6x64_u1(uint64_t pi_cnt, const uint8_t* ap, const uint8_t* wp_base,
                          const uint32_t* bias, uint8_t* y, const uint8_t* pf_nxt) {
    if (!pi_cnt) return;
    uint64_t kcnt, qcnt;
    const uint8_t* wp;
    const uint32_t* qm = &kVnniQMul;
    const uint32_t* pm = kVnniPermDeint;
    if constexpr (PfMode == 0) {
        asm volatile(
            ".p2align 5\n\t"
            "0:\n\t"
            "movq %[wpb], %[wp]\n\t"
            "movq $64, %[kcnt]\n\t"
            VNNI_ZERO_0_23
            ".p2align 5\n\t"
            "1:\n\t"
            "movq $8, %[qcnt]\n\t"
            ".p2align 5\n\t"
            "2:\n\t"
            VNNI_STEP_6x64_EARLYW(0, 0)
            VNNI_STEP_6x64_EARLYW(4, 256)
            "addq $8, %[ap]\n\t"
            "addq $512, %[wp]\n\t"
            "decq %[qcnt]\n\t"
            "jnz 2b\n\t"
            "addq $320, %[ap]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            VNNI_EPI_6x64_ALL
            "addq $24576, %[y]\n\t"
            "decq %[pic]\n\t"
            "jnz 0b\n\t"
            : [ap]"+r"(ap), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [kcnt]"=&r"(kcnt), [qcnt]"=&r"(qcnt)
            : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm), [pm]"r"(pm)
            : VNNI_CLOBBER_ALL_ZMM
        );
    } else if constexpr (PfMode == 1) {
        asm volatile(
            ".p2align 5\n\t"
            "0:\n\t"
            "movq %[wpb], %[wp]\n\t"
            "movq $64, %[kcnt]\n\t"
            VNNI_ZERO_0_23
            ".p2align 5\n\t"
            "1:\n\t"
            "prefetcht1   0(%[pfn])\n\t"
            "prefetcht1  64(%[pfn])\n\t"
            "prefetcht1 128(%[pfn])\n\t"
            "prefetcht1 192(%[pfn])\n\t"
            "addq $256, %[pfn]\n\t"
            "movq $8, %[qcnt]\n\t"
            ".p2align 5\n\t"
            "2:\n\t"
            VNNI_STEP_6x64_EARLYW(0, 0)
            VNNI_STEP_6x64_EARLYW(4, 256)
            "addq $8, %[ap]\n\t"
            "addq $512, %[wp]\n\t"
            "decq %[qcnt]\n\t"
            "jnz 2b\n\t"
            "addq $320, %[ap]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            VNNI_EPI_6x64_ALL
            "addq $24576, %[y]\n\t"
            "decq %[pic]\n\t"
            "jnz 0b\n\t"
            : [ap]"+r"(ap), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [kcnt]"=&r"(kcnt), [qcnt]"=&r"(qcnt), [pfn]"+r"(pf_nxt)
            : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm), [pm]"r"(pm)
            : VNNI_CLOBBER_ALL_ZMM
        );
    } else {
        asm volatile(
            ".p2align 5\n\t"
            "0:\n\t"
            "movq %[wpb], %[wp]\n\t"
            "movq $64, %[kcnt]\n\t"
            VNNI_ZERO_0_23
            ".p2align 5\n\t"
            "1:\n\t"
            "prefetcht1   0(%[pfn])\n\t"
            "prefetcht1  64(%[pfn])\n\t"
            "prefetcht1 128(%[pfn])\n\t"
            "prefetcht1 192(%[pfn])\n\t"
            "prefetcht1 256(%[pfn])\n\t"
            "prefetcht1 320(%[pfn])\n\t"
            "prefetcht1 384(%[pfn])\n\t"
            "prefetcht1 448(%[pfn])\n\t"
            "addq $512, %[pfn]\n\t"
            "movq $8, %[qcnt]\n\t"
            ".p2align 5\n\t"
            "2:\n\t"
            VNNI_STEP_6x64_EARLYW(0, 0)
            VNNI_STEP_6x64_EARLYW(4, 256)
            "addq $8, %[ap]\n\t"
            "addq $512, %[wp]\n\t"
            "decq %[qcnt]\n\t"
            "jnz 2b\n\t"
            "addq $320, %[ap]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            VNNI_EPI_6x64_ALL
            "addq $24576, %[y]\n\t"
            "decq %[pic]\n\t"
            "jnz 0b\n\t"
            : [ap]"+r"(ap), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [kcnt]"=&r"(kcnt), [qcnt]"=&r"(qcnt), [pfn]"+r"(pf_nxt)
            : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm), [pm]"r"(pm)
            : VNNI_CLOBBER_ALL_ZMM
        );
    }
}

#define VNNI_HEAD_6x32_EPI_ROW(R, C0, C1) \
    "vpmulld %%zmm24, %%" #C0 ", %%" #C0 "\n\t" \
    "vpmulld %%zmm24, %%" #C1 ", %%" #C1 "\n\t" \
    "vpaddd  %%zmm25, %%" #C0 ", %%" #C0 "\n\t" \
    "vpaddd  %%zmm26, %%" #C1 ", %%" #C1 "\n\t" \
    "vpsrld  $24, %%" #C0 ", %%" #C0 "\n\t" \
    "vpsrld  $24, %%" #C1 ", %%" #C1 "\n\t" \
    "vpmovdb %%" #C0 ", %%xmm28\n\t" \
    "vpmovdb %%" #C1 ", %%xmm29\n\t" \
    "vinserti32x4 $1, %%xmm29, %%ymm28, %%ymm28\n\t" \
    "vmovdqu32 %%ymm28, " #R "*32(%[y])\n\t"

// Zero-spill inline-ASM K=4096 N=32 L5 head microkernel for 6-row pi blocks (192B/pi, exact full blocks).
VNNI_ISA __attribute__((noinline))
void panel_head_6x32_full(uint64_t pi_cnt, const uint8_t* ap, const uint8_t* wp_base,
                          const uint32_t* bias, uint8_t* y) {
    if (!pi_cnt) return;
    uint64_t kcnt, qcnt;
    const uint8_t* wp;
    const uint32_t* qm = &kVnniQMul;
    asm volatile(
        ".p2align 5\n\t"
        "0:\n\t"
        "movq %[wpb], %[wp]\n\t"
        "movq $64, %[kcnt]\n\t"
        "vpxord %%zmm0, %%zmm0, %%zmm0\n\t"   "vpxord %%zmm1, %%zmm1, %%zmm1\n\t"
        "vpxord %%zmm2, %%zmm2, %%zmm2\n\t"   "vpxord %%zmm3, %%zmm3, %%zmm3\n\t"
        "vpxord %%zmm4, %%zmm4, %%zmm4\n\t"   "vpxord %%zmm5, %%zmm5, %%zmm5\n\t"
        "vpxord %%zmm6, %%zmm6, %%zmm6\n\t"   "vpxord %%zmm7, %%zmm7, %%zmm7\n\t"
        "vpxord %%zmm8, %%zmm8, %%zmm8\n\t"   "vpxord %%zmm9, %%zmm9, %%zmm9\n\t"
        "vpxord %%zmm10, %%zmm10, %%zmm10\n\t" "vpxord %%zmm11, %%zmm11, %%zmm11\n\t"
        ".p2align 5\n\t"
        "1:\n\t"
        "movq $16, %[qcnt]\n\t"
        ".p2align 4\n\t"
        "2:\n\t"
        "vmovdqa64   0(%[wp]), %%zmm20\n\t"
        "vmovdqa64  64(%[wp]), %%zmm21\n\t"
        "vpbroadcastd   0(%[ap]), %%zmm12\n\t"
        "vpbroadcastd  64(%[ap]), %%zmm13\n\t"
        "vpbroadcastd 128(%[ap]), %%zmm14\n\t"
        "vpbroadcastd 192(%[ap]), %%zmm15\n\t"
        "vpbroadcastd 256(%[ap]), %%zmm16\n\t"
        "vpbroadcastd 320(%[ap]), %%zmm17\n\t"
        "vpdpbusd %%zmm20, %%zmm12, %%zmm0\n\t"
        "vpdpbusd %%zmm20, %%zmm13, %%zmm2\n\t"
        "vpdpbusd %%zmm20, %%zmm14, %%zmm4\n\t"
        "vpdpbusd %%zmm20, %%zmm15, %%zmm6\n\t"
        "vpdpbusd %%zmm20, %%zmm16, %%zmm8\n\t"
        "vpdpbusd %%zmm20, %%zmm17, %%zmm10\n\t"
        "vpdpbusd %%zmm21, %%zmm12, %%zmm1\n\t"
        "vpdpbusd %%zmm21, %%zmm13, %%zmm3\n\t"
        "vpdpbusd %%zmm21, %%zmm14, %%zmm5\n\t"
        "vpdpbusd %%zmm21, %%zmm15, %%zmm7\n\t"
        "vpdpbusd %%zmm21, %%zmm16, %%zmm9\n\t"
        "vpdpbusd %%zmm21, %%zmm17, %%zmm11\n\t"
        "addq $4, %[ap]\n\t"
        "addq $128, %[wp]\n\t"
        "decq %[qcnt]\n\t"
        "jnz 2b\n\t"
        "addq $320, %[ap]\n\t"
        "decq %[kcnt]\n\t"
        "jnz 1b\n\t"
        "vpbroadcastd (%[qm]), %%zmm24\n\t"
        "vmovdqu32  0(%[bias]), %%zmm25\n\t"
        "vmovdqu32 64(%[bias]), %%zmm26\n\t"
        VNNI_HEAD_6x32_EPI_ROW(0, zmm0, zmm1)
        VNNI_HEAD_6x32_EPI_ROW(1, zmm2, zmm3)
        VNNI_HEAD_6x32_EPI_ROW(2, zmm4, zmm5)
        VNNI_HEAD_6x32_EPI_ROW(3, zmm6, zmm7)
        VNNI_HEAD_6x32_EPI_ROW(4, zmm8, zmm9)
        VNNI_HEAD_6x32_EPI_ROW(5, zmm10, zmm11)
        "addq $192, %[y]\n\t"
        "decq %[pic]\n\t"
        "jnz 0b\n\t"
        : [ap]"+r"(ap), [wp]"=&r"(wp), [y]"+r"(y), [pic]"+r"(pi_cnt), [kcnt]"=&r"(kcnt), [qcnt]"=&r"(qcnt)
        : [wpb]"r"(wp_base), [bias]"r"(bias), [qm]"r"(qm)
        : VNNI_CLOBBER_ALL_ZMM
    );
}

#undef VNNI_STEP_6x64_EARLYW
#undef VNNI_EPILOGUE_PACK64_ROW_64
#undef VNNI_EPI_6x64_ALL
#undef VNNI_HEAD_6x32_EPI_ROW
#undef VNNI_ZERO_0_23
#undef VNNI_CLOBBER_ALL_ZMM

constexpr unsigned kVnniClaimMax = 96u;
constexpr size_t kVnniPageBytes = size_t(kVnniClaimMax * 16u) * width; // 6 MiB
static_assert(2u * kVnniPageBytes <= sizeof(Scratch::vnni_buf));

bool calculate_vnni(Args& arg, uint64_t first, unsigned units, uint8_t* output) {
    auto& s = arg.batch;
    uint8_t* base_arena = s.vnni_buf;
    uint8_t* page[2] = { base_arena, base_arena + kVnniPageBytes };
    constexpr unsigned n_panels = width / 64u; // 64 panels of 64 cols (256 KiB each)

    for (unsigned u0 = 0; u0 < units; u0 += kVnniClaimMax) {
        if (stop.load() || (!tail_locked.load() && closing.load())) return false;
        const unsigned rem = (units - u0 < kVnniClaimMax) ? (units - u0) : kVnniClaimMax;
        const unsigned count_rows = rem * 16u;
        const unsigned n_pi = (count_rows + 5u) / 6u;

        uint8_t* xbuf = page[1];
#if TPOW_VNNI_PACK16
        gen_x0_fast512(inputs_fast512, first + u0, rem, xbuf);
#else
        if (sha_ni) {
            amx_sha::gen_x0_xor80(inputs_sha, first + u0, rem, xbuf);
        } else {
            for (unsigned i = 0; i < rem * 32u; ++i)
                prg_block_scalar(inputs, (first + u0) * 32ull + i, xbuf + size_t(i) * 32u);
            xor80_inplace(xbuf, size_t(rem) * 1024u);
        }
#endif
        const unsigned pad_rows = n_pi * 6u - count_rows;
        if (pad_rows) __builtin_memset(xbuf + size_t(count_rows) * 64u, 0, size_t(pad_rows) * 64u);

        for (unsigned p = 0; p < n_panels; ++p) {
            if (stop.load() || (!tail_locked.load() && closing.load())) return false;
            const uint8_t* wp0 = reinterpret_cast<const uint8_t*>(model->w) + size_t(p) * 4096u;
            panel_l0_6x64(uint64_t(n_pi), xbuf, wp0, model->b + size_t(p) * 64u, page[0] + size_t(p) * 384u);
        }

        for (int l = 1; l <= 4; ++l) {
            const uint8_t* src_page = page[(l - 1) & 1];
            uint8_t*       dst_page = page[l & 1];
            const uint8_t* w_layer  = reinterpret_cast<const uint8_t*>(model->w + start(l));
            const uint32_t* b_layer = model->b + size_t(l) * width;
            const bool rev = ((l & 1) == 0);
            for (unsigned jp = 0; jp < n_panels; ++jp) {
                if (stop.load() || (!tail_locked.load() && closing.load())) return false;
                if ((jp & 15u) == 0u && !budget()) return false;
                const unsigned p = rev ? (n_panels - 1u - jp) : jp;
                const uint8_t* wp_panel = w_layer + size_t(p) * 262144u;
                uint8_t* y0 = dst_page + size_t(p) * 384u;
                const uint8_t* wp_next = nullptr;
                if (jp + 1u < n_panels) {
                    const unsigned pn = rev ? (n_panels - 2u - jp) : (jp + 1u);
                    wp_next = w_layer + size_t(pn) * 262144u;
                } else if (l < 4) {
                    const unsigned pn = (((l + 1) & 1) == 0) ? (n_panels - 1u) : 0u;
                    wp_next = reinterpret_cast<const uint8_t*>(model->w + start(l + 1)) + size_t(pn) * 262144u;
                }
                if (wp_next) {
                    if (n_pi >= 16u) {
                        const unsigned pf_start = n_pi - 16u;
                        if (pf_start > 0u) {
                            panel_hidden_6x64_u1<0>(uint64_t(pf_start), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, nullptr);
                        }
                        panel_hidden_6x64_u1<1>(16ull, src_page + size_t(pf_start) * 24576u, wp_panel,
                                                b_layer + size_t(p) * 64u, y0 + size_t(pf_start) * 24576u, wp_next);
                    } else if (n_pi >= 8u) {
                        const unsigned pf_start = n_pi - 8u;
                        if (pf_start > 0u) {
                            panel_hidden_6x64_u1<0>(uint64_t(pf_start), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, nullptr);
                        }
                        panel_hidden_6x64_u1<2>(8ull, src_page + size_t(pf_start) * 24576u, wp_panel,
                                                b_layer + size_t(p) * 64u, y0 + size_t(pf_start) * 24576u, wp_next);
                    } else {
                        panel_hidden_6x64_u1<1>(uint64_t(n_pi), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, wp_next);
                    }
                } else {
                    panel_hidden_6x64_u1<0>(uint64_t(n_pi), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, nullptr);
                }
            }
        }

        // L5 head + SHA-256 digests in L1-hot sub-batches of <= 9 units (multiple of 3 -> 24 pi = 4.5 KiB)
        // For non-multiples of 3 (rem % 3 != 0), s.head holds up to max_job * 512 B (12 KiB), safe for last padded pi!
        const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
        const uint32_t* b5 = model->b + 5u * width;
        constexpr unsigned kHeadSub = 9u;
        static_assert(kHeadSub + 1u <= max_job);
        for (unsigned off = 0; off < rem; off += kHeadSub) {
            if (stop.load() || (!tail_locked.load() && closing.load())) return false;
            const unsigned nu = (rem - off < kHeadSub) ? (rem - off) : kHeadSub;
            const unsigned pi_sub = (nu * 16u + 5u) / 6u;
            const unsigned pi_off = (off * 16u) / 6u; // exact because off is always a multiple of 9 (and 3)!
            panel_head_6x32_full(uint64_t(pi_sub), page[0] + size_t(pi_off) * 24576u,
                                 w5, b5, reinterpret_cast<uint8_t*>(s.head));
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
    return true;
}

inline Job atomic_claim_capped(unsigned desired) {
    ClaimLock lk;
    const unsigned cap_now = __atomic_load_n(&capacity, __ATOMIC_RELAXED);
    const unsigned before = next.load();
    if (before >= cap_now || !desired) return {};
    const unsigned n = (desired > cap_now - before) ? (cap_now - before) : desired;
    next.store(before + n);
    return {before + n, n};
}

inline void run_vnni_hidden_layer(int l, unsigned n_pi, const uint8_t* src_page, uint8_t* dst_page,
                                  int next_l_for_pf, unsigned nta_lim) {
    constexpr unsigned n_panels = width / 64u;
    const uint8_t* w_layer  = reinterpret_cast<const uint8_t*>(model->w + start(l));
    const uint32_t* b_layer = model->b + size_t(l) * width;
    const bool rev = ((l & 1) == 0);
    for (unsigned jp = 0; jp < n_panels; ++jp) {
        const unsigned p = rev ? (n_panels - 1u - jp) : jp;
        const uint8_t* wp_panel = w_layer + size_t(p) * 262144u;
        uint8_t* y0 = dst_page + size_t(p) * 384u;
        if (p < nta_lim) {
            for (size_t off = 0; off < 262144u; off += 4096u)
                _mm_prefetch(reinterpret_cast<const char*>(wp_panel + off), _MM_HINT_NTA);
        }
        const uint8_t* wp_next = nullptr;
        if (jp + 1u < n_panels) {
            const unsigned pn = rev ? (n_panels - 2u - jp) : (jp + 1u);
            if (pn >= nta_lim) wp_next = w_layer + size_t(pn) * 262144u;
        } else if (next_l_for_pf >= 1 && next_l_for_pf <= 4) {
            const unsigned pn = ((next_l_for_pf & 1) == 0) ? (n_panels - 1u) : 0u;
            const unsigned next_nta = (next_l_for_pf == 2 || next_l_for_pf == 4) ? vnni_nta_panels : 0u;
            if (pn >= next_nta)
                wp_next = reinterpret_cast<const uint8_t*>(model->w + start(next_l_for_pf)) + size_t(pn) * 262144u;
        }
        if (wp_next) {
            if (n_pi >= 16u) {
                const unsigned pf_start = n_pi - 16u;
                if (pf_start > 0u)
                    panel_hidden_6x64_u1<0>(uint64_t(pf_start), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, nullptr);
                panel_hidden_6x64_u1<1>(16ull, src_page + size_t(pf_start) * 24576u, wp_panel,
                                        b_layer + size_t(p) * 64u, y0 + size_t(pf_start) * 24576u, wp_next);
            } else if (n_pi >= 8u) {
                const unsigned pf_start = n_pi - 8u;
                if (pf_start > 0u)
                    panel_hidden_6x64_u1<0>(uint64_t(pf_start), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, nullptr);
                panel_hidden_6x64_u1<2>(8ull, src_page + size_t(pf_start) * 24576u, wp_panel,
                                        b_layer + size_t(p) * 64u, y0 + size_t(pf_start) * 24576u, wp_next);
            } else {
                panel_hidden_6x64_u1<1>(uint64_t(n_pi), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, wp_next);
            }
        } else {
            panel_hidden_6x64_u1<0>(uint64_t(n_pi), src_page, wp_panel, b_layer + size_t(p) * 64u, y0, nullptr);
        }
    }
}

inline uint8_t* pipe_ring_slot_ptr(unsigned seq) {
    // 4 x 0.75 MiB = 3.0 MiB decoupled SPSC ring inside args[1].batch.vnni_buf after 2 local pages!
    static_assert(2u * kVnniPipeSlotBytes + kVnniPipeSlots * kVnniPipeSlotBytes <= sizeof(Scratch::vnni_buf));
    return args[1].batch.vnni_buf + 2u * kVnniPipeSlotBytes + (seq & (kVnniPipeSlots - 1u)) * kVnniPipeSlotBytes;
}

bool calculate_vnni_stage0(Args& arg, uint64_t first, unsigned rem, unsigned seq, unsigned nta_lim) {
    uint8_t* y0_page = arg.batch.vnni_buf;
    uint8_t* y1_page = arg.batch.vnni_buf + kVnniPipeSlotBytes;
    uint8_t* xbuf    = arg.batch.vnni_buf + 2u * kVnniPipeSlotBytes;
    constexpr unsigned n_panels = width / 64u;
    const unsigned count_rows = rem * 16u;
    const unsigned n_pi = (count_rows + 5u) / 6u;

#if TPOW_VNNI_PACK16
    gen_x0_fast512(inputs_fast512, first, rem, xbuf);
#else
    if (sha_ni) amx_sha::gen_x0_xor80(inputs_sha, first, rem, xbuf);
    else {
        for (unsigned i = 0; i < rem * 32u; ++i)
            prg_block_scalar(inputs, first * 32ull + i, xbuf + size_t(i) * 32u);
        xor80_inplace(xbuf, size_t(rem) * 1024u);
    }
#endif
    const unsigned pad_rows = n_pi * 6u - count_rows;
    if (pad_rows) __builtin_memset(xbuf + size_t(count_rows) * 64u, 0, size_t(pad_rows) * 64u);

    for (unsigned p = 0; p < n_panels; ++p) {
        const uint8_t* wp0 = reinterpret_cast<const uint8_t*>(model->w) + size_t(p) * 4096u;
        panel_l0_6x64(uint64_t(n_pi), xbuf, wp0, model->b + size_t(p) * 64u, y0_page + size_t(p) * 384u);
    }
    if (stop.load() || (!tail_locked.load() && (closing.load() || !budget()))) return false;
    run_vnni_hidden_layer(1, n_pi, y0_page, y1_page, 2, 0u);
    if (stop.load() || (!tail_locked.load() && (closing.load() || !budget()))) return false;

    unsigned spins = 0u;
    while ((seq - vnni_pipe_cons_seq.load()) >= kVnniPipeSlots) {
        if (stop.load() || (!tail_locked.load() && closing.load())) return false;
        _mm_pause();
        if (++spins == 4096u) {
            spins = 0u;
            if (!budget()) return false;
        }
    }
    uint8_t* dst_y2 = pipe_ring_slot_ptr(seq);
    run_vnni_hidden_layer(2, n_pi, y1_page, dst_y2, 1, nta_lim);
    return true;
}

bool calculate_vnni_stage1(Args& arg, const VnniPipeMeta& m, const uint8_t* src_y2,
                           unsigned seq_to_release, uint8_t* output, unsigned nta_lim) {
    uint8_t* y3_page = arg.batch.vnni_buf;
    uint8_t* y4_page = arg.batch.vnni_buf + kVnniPipeSlotBytes;
    const unsigned rem = m.count;
    const unsigned count_rows = rem * 16u;
    const unsigned n_pi = (count_rows + 5u) / 6u;

    run_vnni_hidden_layer(3, n_pi, src_y2, y3_page, 4, 0u);
    vnni_pipe_cons_seq.store(seq_to_release + 1u);
    if (stop.load() || (!tail_locked.load() && (closing.load() || !budget()))) return false;

    run_vnni_hidden_layer(4, n_pi, y3_page, y4_page, 3, nta_lim);
    if (stop.load() || (!tail_locked.load() && (closing.load() || !budget()))) return false;

    const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
    const uint32_t* b5 = model->b + 5u * width;
    constexpr unsigned kHeadSub = 9u;
    for (unsigned off = 0; off < rem; off += kHeadSub) {
        const unsigned nu = (rem - off < kHeadSub) ? (rem - off) : kHeadSub;
        const unsigned pi_sub = (nu * 16u + 5u) / 6u;
        const unsigned pi_off = (off * 16u) / 6u;
        panel_head_6x32_full(uint64_t(pi_sub), y4_page + size_t(pi_off) * 24576u,
                             w5, b5, reinterpret_cast<uint8_t*>(arg.batch.head));
        if (sha_ni) {
            amx_sha::digest_batch_sha2(digest_sha, digest, m.first + off, nu,
                                       arg.batch.head, output + off * 16u);
        } else {
            for (unsigned i = 0; i < nu; ++i)
                tpow::unit_digest_512_mid(digest, m.first + off + i,
                                          arg.batch.head + i * 128u, output + (off + i) * 16u);
        }
    }
    return true;
}

Job claim_pipe_chunk() {
    while (next.load() < __atomic_load_n(&capacity, __ATOMIC_ACQUIRE) &&
           !stop.load() && (tail_locked.load() || !closing.load()) && budget()) {
        const unsigned cur_est = next.load();
        const unsigned cap_est = __atomic_load_n(&capacity, __ATOMIC_RELAXED);
        const unsigned rem_est = (cap_est > cur_est) ? (cap_est - cur_est) : 0u;
        unsigned n = tail_locked.load()
            ? ((rem_est <= 24u) ? 6u : kVnniPipeChunk)
            : kVnniPipeChunk;
#if TPOW_LATE_JOIN
        if (!tail_locked.load()) {
            const uint64_t eta = eta_end_ns.load();
            if (eta != ~0ull) {
                const uint64_t wall = now(CLOCK_MONOTONIC);
                if (wall >= eta) n = 3u;
                else {
                    const uint64_t rem_ns = eta - wall;
                    if (rem_ns <= 20000000ull)       n = 3u;
                    else if (rem_ns <= 55000000ull)  n = 6u;
                    else if (rem_ns <= 130000000ull) n = 12u;
                    else                             n = kVnniPipeChunk;
                }
            } else if (drain_stage.load() >= 2u) {
                n = 6u;
            }
        }
#endif
        // A producer can publish only one ring slot per sequence.
        // Bound each claim independently of the tail estimate.
        const Job j = atomic_claim_capped(n < kVnniPipeChunk ? n : kVnniPipeChunk);
        if (j.count) return j;
        break;
    }
    return {};
}

void consume_vnni_pipe(Args& arg) {
    const unsigned nta_lim = vnni_nta_panels;
    if (arg.id == 0u) {
        unsigned seq = 0u;
        while (!stop.load()) {
            const Job job = claim_pipe_chunk();
            if (!job.count) {
                vnni_pipe_eof.store(true);
                return;
            }
            if (!calculate_vnni_stage0(arg, end_unit - job.delta, job.count, seq, nta_lim)) {
                vnni_pipe_eof.store(true);
                return;
            }
            vnni_pipe_meta[seq & (kVnniPipeSlots - 1u)] = {end_unit - job.delta, job.delta, job.count};
            vnni_pipe_prod_seq.store(seq + 1u);
            ++seq;
        }
        vnni_pipe_eof.store(true);
    } else {
        unsigned seq = 0u;
        uint64_t last_done_ns = now(CLOCK_MONOTONIC);
        while (!stop.load()) {
            unsigned spins = 0u;
            while (vnni_pipe_prod_seq.load() <= seq) {
                if (stop.load()) return;
                if (vnni_pipe_eof.load() && vnni_pipe_prod_seq.load() <= seq) return;
                if (!tail_locked.load() && closing.load()) { stop.store(true); return; }
                _mm_pause();
                if (++spins == 4096u) {
                    spins = 0u;
                    if (!budget()) { stop.store(true); return; }
                }
            }
            const VnniPipeMeta meta = vnni_pipe_meta[seq & (kVnniPipeSlots - 1u)];
            const uint8_t* slot_buf = pipe_ring_slot_ptr(seq);
            uint8_t* dst = results + (max_units - meta.delta) * 16u;
            if (!calculate_vnni_stage1(arg, meta, slot_buf, seq, dst, nta_lim)) {
                stop.store(true);
                return;
            }
            ready[(meta.delta - meta.count) / grain].store(meta.count);
            const uint64_t t_now = now(CLOCK_MONOTONIC);
            if (meta.count >= 6u && t_now > last_done_ns) {
                const uint64_t per_u = (t_now - last_done_ns) / meta.count;
                if (per_u > 50000ull && per_u < 100000000ull) {
                    const uint64_t prev = vnni_ns_per_unit.load();
                    vnni_ns_per_unit.store(prev ? ((prev * 3ull + per_u) >> 2) : per_u);
                }
            }
            last_done_ns = t_now;
            ++seq;
        }
    }
}

alignas(64) VnniPipeMeta vnni_coop_job;
void consume_vnni_coop(Args& arg) {
    constexpr unsigned kCoopMax = 144u;
    constexpr unsigned n_panels = width / 64u;
    uint64_t last_done_ns = now(CLOCK_MONOTONIC);
    while (!stop.load()) {
        if (arg.id == 0u) {
            Job j{};
            while (next.load() < __atomic_load_n(&capacity, __ATOMIC_ACQUIRE) &&
                   !stop.load() && (tail_locked.load() || !closing.load()) && budget()) {
                unsigned n = kCoopMax;
                if (tail_locked.load()) {
                    const unsigned cur_est = next.load();
                    const unsigned cap_est = __atomic_load_n(&capacity, __ATOMIC_RELAXED);
                    const unsigned rem_est = (cap_est > cur_est) ? (cap_est - cur_est) : 0u;
                    n = (rem_est > 72u) ? 48u : ((rem_est > 24u) ? 24u : ((rem_est > 12u) ? 12u : 6u));
                } else {
                    const uint64_t eta = eta_end_ns.load();
                    if (eta != ~0ull) {
                        const uint64_t wall = now(CLOCK_MONOTONIC);
                        const uint64_t rem_ns = (eta > wall) ? (eta - wall) : 0ull;
                        n = (rem_ns <= 180000000ull) ? 24u : ((rem_ns <= 520000000ull) ? 48u : kCoopMax);
                    } else if (approaching.load()) {
                        n = 24u;
                    }
                }
                j = atomic_claim_capped(n);
                break;
            }
            vnni_coop_job = {j.count ? (end_unit - j.delta) : 0ull, j.delta, j.count};
        }
        if (!synchronize(arg)) return;
        const VnniPipeMeta meta = vnni_coop_job;
        if (!meta.count) return;

        const unsigned u_half0 = (meta.count + 1u) / 2u;
        const unsigned my_off  = (arg.id == 0u) ? 0u : u_half0;
        const unsigned my_rem  = (arg.id == 0u) ? u_half0 : (meta.count - u_half0);
        uint8_t* page0 = arg.batch.vnni_buf;
        uint8_t* page1 = arg.batch.vnni_buf + kVnniPageBytes;
        const unsigned count_rows = my_rem * 16u;
        const unsigned n_pi = (count_rows + 5u) / 6u;

        if (my_rem > 0u) {
            gen_x0_fast512(inputs_fast512, meta.first + my_off, my_rem, page1);
            const unsigned pad_rows = n_pi * 6u - count_rows;
            if (pad_rows) __builtin_memset(page1 + size_t(count_rows) * 64u, 0, size_t(pad_rows) * 64u);
            for (unsigned p = 0; p < n_panels; ++p) {
                const uint8_t* wp0 = reinterpret_cast<const uint8_t*>(model->w) + size_t(p) * 4096u;
                panel_l0_6x64(uint64_t(n_pi), page1, wp0, model->b + size_t(p) * 64u, page0 + size_t(p) * 384u);
            }
        }
        for (int l = 1; l <= 4; ++l) {
            if (!synchronize(arg)) return;
            if (stop.load() || (!tail_locked.load() && (closing.load() || !budget()))) { cancel(); return; }
            if (my_rem > 0u) {
                run_vnni_hidden_layer(l, n_pi, (l & 1) ? page0 : page1, (l & 1) ? page1 : page0, 0, 0u);
            }
        }
        if (my_rem > 0u) {
            const uint8_t* w5 = reinterpret_cast<const uint8_t*>(model->w + start(5));
            const uint32_t* b5 = model->b + 5u * width;
            uint8_t* out_ptr = results + (max_units - meta.delta + my_off) * 16u;
            for (unsigned off = 0; off < my_rem; off += 9u) {
                const unsigned nu = (my_rem - off < 9u) ? (my_rem - off) : 9u;
                const unsigned pi_sub = (nu * 16u + 5u) / 6u;
                const unsigned pi_off = (off * 16u) / 6u;
                panel_head_6x32_full(uint64_t(pi_sub), page0 + size_t(pi_off) * 24576u,
                                     w5, b5, reinterpret_cast<uint8_t*>(arg.batch.head));
                if (sha_ni) amx_sha::digest_batch_sha2(digest_sha, digest, meta.first + my_off + off, nu,
                                                       arg.batch.head, out_ptr + off * 16u);
                else {
                    for (unsigned i = 0; i < nu; ++i)
                        tpow::unit_digest_512_mid(digest, meta.first + my_off + off + i,
                                                  arg.batch.head + i * 128u, out_ptr + (off + i) * 16u);
                }
            }
        }
        if (!synchronize(arg)) return;
        if (arg.id == 0u) {
            ready[(meta.delta - meta.count) / grain].store(meta.count);
            const uint64_t t_now = now(CLOCK_MONOTONIC);
            if (meta.count >= 48u && t_now > last_done_ns) {
                const uint64_t per_u = (t_now - last_done_ns) / meta.count;
                if (per_u > 50000ull && per_u < 100000000ull) {
                    const uint64_t prev = vnni_ns_per_unit.load();
                    vnni_ns_per_unit.store(prev ? ((prev * 3ull + per_u) >> 2) : per_u);
                }
            }
            last_done_ns = t_now;
        }
    }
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
    while (next.load()<__atomic_load_n(&capacity, __ATOMIC_ACQUIRE) && (tail_locked.load() || !closing.load()) && budget()) {
#if TPOW_LATE_JOIN
        unsigned n;
        if (vnni_mode) {
            const uint64_t eta = eta_end_ns.load();
            if (eta != ~0ull) {
                const uint64_t wall = now(CLOCK_MONOTONIC);
                if (wall >= eta) {
                    n = 1u;
                } else {
                    const uint64_t rem_ns = eta - wall;
                    if (rem_ns <= 25000000ull)       n = 1u;
                    else if (rem_ns <= 80000000ull)  n = 3u;
                    else if (rem_ns <= 220000000ull) n = 18u;
                    else if (rem_ns <= 480000000ull) n = 48u;
                    else                             n = vnni_claim0;
                }
            } else {
                const unsigned ds = drain_stage.load();
                n = (ds >= 2u) ? 3u : ((ds == 1u) ? 18u : vnni_claim0);
            }
        } else {
            n = plan.big*(approaching.load() ? 1 : plan.batch);
        }
#else
        unsigned n = vnni_mode ? (approaching.load() ? 3u : vnni_claim0)
                               : (plan.big*(approaching.load() ? 1 : plan.batch));
#endif
        {
            ClaimLock lk;
            const unsigned cap_now = __atomic_load_n(&capacity, __ATOMIC_RELAXED);
            const unsigned cur = next.load();
            if (cur >= cap_now || !n) break;
            const unsigned rem_cap = cap_now - cur;
            if (vnni_mode && tail_locked.load() && rem_cap <= 18u && n > 6u) n = 6u;
            if (n > rem_cap) n = rem_cap;
            next.store(cur + n);
            return {cur + n, n};
        }
    }
    return {};
}

void consume(Args& arg) {
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    if (vnni_mode && plan.workers == 2) {
        if (vnni_use_coop) { consume_vnni_coop(arg); return; }
        if (vnni_use_pipe) { consume_vnni_pipe(arg); return; }
    }
#endif
    while (!stop.load() && (tail_locked.load() || !closing.load())) {
        auto job=claim(arg);
        if (!job.count) break;
        auto* dst=results+(max_units-job.delta)*16;
#if T8_NATIVE && TPOW_VNNI_SUFFIX
        if (vnni_mode) {
            const uint64_t t0 = now(CLOCK_MONOTONIC);
            if (!calculate_vnni(arg, end_unit - job.delta, job.count, dst)) break;
            if (job.count >= 12u) {
                const uint64_t dt = now(CLOCK_MONOTONIC) - t0;
                const uint64_t per_u = dt / job.count;
                if (per_u > 100000ull && per_u < 100000000ull) {
                    const uint64_t prev = vnni_ns_per_unit.load();
                    vnni_ns_per_unit.store(prev ? ((prev * 3ull + per_u) >> 2) : per_u);
                }
            }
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
        if (!synchronize(arg)) return nullptr;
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
    vnni_claim0 = (cpuOnly ? (cap <= 48u ? 24u : vnni_claim_max)
                           : (cap < 65536u ? 24u : vnni_claim_max));
#endif
#if TPOW_LATE_JOIN
    if (vnni_mode && !cpuOnly && cap > 16384u) cap = 16384u;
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
    next.store(0); stop.store(false); closing.store(false); approaching.store(false);
    vnni_pipe_prod_seq.store(0u);
    vnni_pipe_cons_seq.store(0u);
    vnni_pipe_eof.store(false);
    tail_locked.store(false);
    __atomic_store_n(&claim_mtx, false, __ATOMIC_RELEASE);
#if TPOW_LATE_JOIN
    drain_stage.store(0u);
    eta_end_ns.store(~0ull);
    vnni_ns_per_unit.store(0ull);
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
        const int l3_0 = l3_domain(args[0].cpu);
        const int l3_1 = (found >= 2) ? l3_domain(args[1].cpu) : -1;
        const bool same_l3 = (l3_0 >= 0 && l3_1 >= 0 && l3_0 == l3_1);
        vnni_same_l3 = same_l3;
        vnni_claim_max = same_l3 ? 48u : 96u;
        size_t l3_sz = 0;
        {
            char spath[160];
            snprintf(spath, sizeof(spath), "/sys/devices/system/cpu/cpu%d/cache/index3/size", args[0].cpu);
            FILE* sf = fopen(spath, "r");
            if (sf) {
                unsigned long val = 0;
                char unit = 'K';
                if (fscanf(sf, "%lu%c", &val, &unit) >= 1 && val > 0) {
                    l3_sz = (unit == 'M' || unit == 'm') ? (size_t(val) << 20) : (size_t(val) << 10);
                }
                fclose(sf);
            }
            if (!l3_sz) {
                unsigned ca = 0, cb = 0, cc = 0, cd = 0;
                unsigned max_ext = 0, eb = 0, ec = 0, ed = 0;
                __get_cpuid(0x80000000u, &max_ext, &eb, &ec, &ed);
                const unsigned leaf = (max_ext >= 0x8000001Du) ? 0x8000001Du : 0x04u;
                for (unsigned sub = 0; sub < 8u; ++sub) {
                    if (!__get_cpuid_count(leaf, sub, &ca, &cb, &cc, &cd) || (ca & 0x1fu) == 0u) break;
                    if (((ca >> 5) & 7u) == 3u) {
                        const size_t ways = ((cb >> 22) & 0x3ffu) + 1u;
                        const size_t parts = ((cb >> 12) & 0x3ffu) + 1u;
                        const size_t line = (cb & 0xfffu) + 1u;
                        const size_t sets = size_t(cc) + 1u;
                        l3_sz = ways * parts * line * sets;
                        break;
                    }
                }
            }
        }
        vnni_l3_bytes = l3_sz ? l3_sz : (32ull << 20);
        const bool huge_l3 = (same_l3 && vnni_l3_bytes >= (76ull << 20)) || (!same_l3 && vnni_l3_bytes >= (38ull << 20));
        vnni_nta_panels = huge_l3 ? 0u : ((!same_l3 && vnni_l3_bytes >= (28ull << 20)) ? 8u : 16u);
        vnni_use_coop = (true) && same_l3 && (vnni_l3_bytes < (48ull << 20));
        vnni_use_pipe = (true) && !vnni_use_coop;
    }
#endif
#ifdef MADV_HUGEPAGE
    {
        const uintptr_t p0 = reinterpret_cast<uintptr_t>(&args[0]) & ~uintptr_t(4095u);
        const uintptr_t p1 = (reinterpret_cast<uintptr_t>(&args[0]) + sizeof(args) + 4095u) & ~uintptr_t(4095u);
        (void)madvise(reinterpret_cast<void*>(p0), p1 - p0, MADV_HUGEPAGE);
    }
#endif
#if TPOW_VNNI_SUFFIX
    if (vnni_mode) {
        for (int i = 0; i < plan.workers; ++i) {
            volatile uint8_t* p = args[i].batch.vnni_buf;
            for (size_t off = 0; off < sizeof(args[i].batch.vnni_buf); off += 4096u) p[off] = 0u;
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
    const unsigned cap = __atomic_load_n(&capacity, __ATOMIC_ACQUIRE);
    unsigned n=0;
    while (n<cap) {
        unsigned size=ready[n/grain].load();
        if (!size) break;
        n+=size;
    }
    return n;
}
void observe(uint64_t n,uint64_t confirmed,unsigned batch,unsigned grid) {
    if (stop.load() || tail_locked.load()) return;
    uint64_t nowWall=now(CLOCK_MONOTONIC);
    if (nowWall<wall_start || confirmed>n) { cancel(); return; }
    unsigned done=completed();
    // Two full GPU batches remain queued or about to be queued at
    // the penultimate observation. Use small claims for the drain.
    const uint64_t lead = vnni_mode ? (uint64_t(2) * batch + done + grid)
                                    : (uint64_t(2) * batch + done + grid + 2 * plan.big * plan.batch * threads);
#if TPOW_LATE_JOIN
    if (vnni_mode) {
        const uint64_t rem = n - confirmed;
        if (confirmed > 0u && nowWall > wall_start) {
            const uint64_t elapsed = nowWall - wall_start;
            const uint64_t margin = uint64_t(done) + 1ull * uint64_t(grid);
            const uint64_t join_target = (n > margin) ? (n - margin) : n;
            const uint64_t rem_join = (join_target > confirmed) ? (join_target - confirmed) : 0ull;
            const uint64_t est_rem = uint64_t((static_cast<unsigned __int128>(elapsed) * rem_join) / confirmed);
            eta_end_ns.store(nowWall + est_rem);
        }
        const uint64_t eta = eta_end_ns.load();
        if (eta != ~0ull) {
            if (eta <= nowWall + 140000000ull) {
                drain_stage.store(2u);
                approaching.store(true);
            } else if (eta <= nowWall + 360000000ull) {
                if (drain_stage.load() < 1u) drain_stage.store(1u);
                approaching.store(true);
            }
        } else if (rem <= uint64_t(2) * grid + done) {
            drain_stage.store(2u);
            approaching.store(true);
        } else if (rem <= lead) {
            if (drain_stage.load() < 1u) drain_stage.store(1u);
            approaching.store(true);
        }
        return;
    }
#endif
    if (n - confirmed <= lead) approaching.store(true);
}
unsigned join() {
    // A packer can leave before reaching phase two. Wake any peer
    // waiting in synchronize() before the host joins the worker pool.
    tail_locked.store(false);
    stop.store(true);
    closing.store(true);
    return wait_pool();
}

unsigned lock_tail(uint64_t safe_gpu_rem_ns, uint64_t gpu_left_units) {
    if (!active || stop.load() || !vnni_mode) {
        return join();
    }
    const uint64_t w = now(CLOCK_MONOTONIC);
    const uint64_t p = now(CLOCK_PROCESS_CPUTIME_ID);
    if (!wall_start || !cpu_start || w <= wall_start || p < cpu_start ||
        safe_gpu_rem_ns < 8000000ull || gpu_left_units == 0ull) {
        return join();
    }
    // Hard CPU-core ceiling check: never exceed 1.990 avg cores across (elapsed + safe_gpu_rem_ns)!
    const policy::Wide end_elapsed = policy::Wide(w - wall_start) + policy::Wide(safe_gpu_rem_ns);
    const policy::Wide max_cpu_ns = (end_elapsed * 1990u) / 1000u;
    const policy::Wide cur_used = policy::Wide(p - cpu_start) + 3000000ull; // 3.0ms margin for main thread drain+emit
    if (cur_used >= max_cpu_ns) {
        return join();
    }
    const uint64_t budget_wall_ns = uint64_t((max_cpu_ns - cur_used) / 2u);
    const uint64_t wall_cap_ns = (safe_gpu_rem_ns > 56000000ull)
        ? (safe_gpu_rem_ns - 14000000ull)
        : ((safe_gpu_rem_ns * 75ull) / 100ull);
    const uint64_t usable_ns = (budget_wall_ns < wall_cap_ns) ? budget_wall_ns : wall_cap_ns;

    unsigned target = 0u;
    bool abort_to_join = false;
    {
        ClaimLock lk;
        const unsigned old_cap = __atomic_load_n(&capacity, __ATOMIC_RELAXED);
        const unsigned cur_claimed = next.load();
        unsigned comp = 0u;
        while (comp < cur_claimed) {
            const unsigned sz = ready[comp / grain].load();
            if (!sz) break;
            comp += sz;
        }
        if (comp == 0u) {
            abort_to_join = true;
        } else {
            uint64_t ns_per_u = vnni_ns_per_unit.load();
            if (!ns_per_u || ns_per_u < 200000ull) {
                ns_per_u = (comp >= 18u && (w - wall_start) > 80000000ull)
                    ? ((w - wall_start) / comp)
                    : 1350000ull;
            }
            const unsigned in_flight = (cur_claimed > comp) ? (cur_claimed - comp) : 0u;
            // In-flight chunks are on average ~45% complete (and ~55% remaining across 2-stage pipe / dual workers)
            const uint64_t inflight_rem_ns = (uint64_t(in_flight) * ns_per_u * 60ull) / 100ull;
            const unsigned max_cap = (gpu_left_units < uint64_t(old_cap)) ? unsigned(gpu_left_units) : old_cap;
            if (cur_claimed > max_cap || inflight_rem_ns > wall_cap_ns) {
                abort_to_join = true;
            } else {
                const unsigned extra_u = (usable_ns > inflight_rem_ns + 1500000ull)
                    ? unsigned((usable_ns - inflight_rem_ns - 1500000ull) / ns_per_u)
                    : 0u;
                target = cur_claimed + extra_u;
                if (target > max_cap) target = max_cap;

                // GPU 48-unit visit wave alignment: snap target so (gpu_left_units - target) % 48 == 0!
                const unsigned rem48 = unsigned(gpu_left_units % 48ull);
                if (target >= rem48) {
                    const unsigned aligned_down = ((target - rem48) / 48u) * 48u + rem48;
                    const unsigned aligned_up   = aligned_down + 48u;
                    const uint64_t up_rem_ns = inflight_rem_ns + uint64_t(aligned_up > cur_claimed ? aligned_up - cur_claimed : 0u) * ns_per_u;
                    if (aligned_up <= max_cap && up_rem_ns <= usable_ns) {
                        target = aligned_up;
                    } else if (aligned_down >= cur_claimed) {
                        target = aligned_down;
                    } else {
                        // cur_claimed is between aligned_down and aligned_up: try snapping cur_claimed up to aligned_up if within 85% wall cap!
                        const uint64_t snap_cap_ns = (safe_gpu_rem_ns > 56000000ull)
                            ? (safe_gpu_rem_ns - 9000000ull)
                            : ((safe_gpu_rem_ns * 85ull) / 100ull);
                        if (aligned_up <= max_cap && up_rem_ns <= snap_cap_ns &&
                            up_rem_ns <= budget_wall_ns) {
                            target = aligned_up;
                        } else {
                            target = cur_claimed;
                        }
                    }
                }
                if (target < cur_claimed) target = cur_claimed;
                if (target == 0u) {
                    abort_to_join = true;
                } else {
                    __atomic_store_n(&capacity, target, __ATOMIC_RELEASE);
                    tail_locked.store(true);
                }
            }
        }
    }
    if (abort_to_join) return join();
    return target;
}

unsigned join_locked() {
    if (!tail_locked.load()) return join();
    const unsigned done = wait_pool();
    tail_locked.store(false);
    return done;
}
const uint8_t* suffix(unsigned n) { return results+(max_units-n)*16; }
bool check(const Model* weights,const uint8_t* seed,const uint8_t* reference) {
    const unsigned count=plan.big*plan.batch*plan.workers+grain;
    return cpu_run(weights,seed,count,count,0)==count &&
           __builtin_memcmp(suffix(count),reference,count*16)==0;
}
bool check_cpu(Model* weights,const uint8_t* seed,const uint8_t* reference) {
    // 32 units tests both worker threads, 2x12 serpentine chunks, AND an 8-unit non-multiple-of-6 tail!
    const unsigned count = 32u;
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
unsigned join() { return 0; }
unsigned lock_tail(uint64_t, uint64_t) { return 0; }
unsigned join_locked() { return 0; }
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
