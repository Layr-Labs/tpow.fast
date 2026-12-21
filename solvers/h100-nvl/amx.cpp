#include "amx_policy.h"
#include "tpow_device.cuh"

#include <stdlib.h>
#include <string.h>

#if defined(__linux__) && defined(__x86_64__) && !defined(T8_EMULATE) && \
    ((defined(__GNUC__) && __GNUC__ >= 11) || (defined(__clang__) && __clang_major__ >= 15))
#define VNNI_NATIVE 1
#include <cpuid.h>
#include <immintrin.h>
#else
#define VNNI_NATIVE 0
#endif

#if VNNI_NATIVE || defined(T8_EMULATE)
#include <pthread.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>
#if VNNI_NATIVE
#include <sched.h>
#if defined(__linux__)
#include <sys/mman.h>
#endif
#endif

#include "engine.cuh"

#if VNNI_NATIVE
// 2-way pipelined SHA-NI PRG & unit digest with 10-round precomputed midstates.
// All SHA-NI functions are explicitly target-attributed and entry points are noinline
// so zero SHA-NI instructions can execute before runtime CPUID verification.
namespace amx_sha {

#define SHA_INLINE __attribute__((always_inline, target("sha,sse4.1,ssse3"))) inline
#define SHA_TARGET __attribute__((noinline, target("sha,sse4.1,ssse3")))

struct State {
    __m128i abef, cdgh;
};

struct alignas(16) Midstate {
    uint32_t w_raw[11];
    uint32_t pad;
    uint32_t abef_raw[4];
    uint32_t cdgh_raw[4];
    uint32_t msg1_01_raw[4];
};

SHA_INLINE State initial() {
    return {_mm_setr_epi32(0x9b05688cu, 0x510e527fu, 0xbb67ae85u, 0x6a09e667u),
            _mm_setr_epi32(0x5be0cd19u, 0x1f83d9abu, 0xa54ff53au, 0x3c6ef372u)};
}

SHA_INLINE __m128i byteswap(__m128i a) {
    return _mm_shuffle_epi8(a, _mm_setr_epi8(3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12));
}

SHA_INLINE __m128i load128(const uint32_t* p) {
    return _mm_loadu_si128(reinterpret_cast<const __m128i*>(p));
}

SHA_INLINE __m128i pack_rev(__m128i words) {
    return _mm_shuffle_epi8(words, _mm_setr_epi8(15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0));
}

SHA_INLINE void write16(uint8_t* out, __m128i words) {
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out), pack_rev(words));
}

SHA_INLINE void write16_xor80(uint8_t* out, __m128i words, __m128i mask80) {
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out), _mm_xor_si128(pack_rev(words), mask80));
}

// Precompute the first 10 invariant rounds (t=0, t=1, first half of t=2) and msg1(w0, w1).
// Works for both PRG ("tpow/v1P" || seed || le32(stream)) and Digest block 0 ("tpow/v1D" || seed).
SHA_TARGET void make_midstate(const uint32_t* w10_or_11, bool has_w10, Midstate* out) {
    alignas(16) static constexpr uint32_t K[64] = TPOW_SHA256_K;
    for (int i = 0; i < 10; ++i) out->w_raw[i] = w10_or_11[i];
    out->w_raw[10] = has_w10 ? w10_or_11[10] : 0u;
    out->pad = 0u;

    const __m128i w0 = load128(out->w_raw);
    const __m128i w1 = load128(out->w_raw + 4);
    const __m128i w2 = _mm_setr_epi32(int(out->w_raw[8]), int(out->w_raw[9]), int(out->w_raw[10]), 0);

    State s = initial();
    __m128i wk = _mm_add_epi32(w0, load128(K + 0));
    s.cdgh = _mm_sha256rnds2_epu32(s.cdgh, s.abef, wk);
    s.abef = _mm_sha256rnds2_epu32(s.abef, s.cdgh, _mm_srli_si128(wk, 8));

    wk = _mm_add_epi32(w1, load128(K + 4));
    s.cdgh = _mm_sha256rnds2_epu32(s.cdgh, s.abef, wk);
    s.abef = _mm_sha256rnds2_epu32(s.abef, s.cdgh, _mm_srli_si128(wk, 8));

    wk = _mm_add_epi32(w2, load128(K + 8));
    s.cdgh = _mm_sha256rnds2_epu32(s.cdgh, s.abef, wk);

    const __m128i m1 = _mm_sha256msg1_epu32(w0, w1);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out->abef_raw), s.abef);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out->cdgh_raw), s.cdgh);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out->msg1_01_raw), m1);
}

// Shared core macro for 2-way interleaved SHA-NI PRG with 10-round precomputed midstate.
// Outputs 2 x 32 bytes directly in 4 XMM registers (hi0, lo0, hi1, lo1) in big-endian byte order.
#define AMX_SHA_PRG2_REGS(MID, CTR0, CTR1, HI0, LO0, HI1, LO1)                                     \
    do {                                                                                           \
        alignas(16) static constexpr uint32_t K_[64] = TPOW_SHA256_K;                              \
        const __m128i init_abef_ =                                                                 \
            _mm_setr_epi32(0x9b05688cu, 0x510e527fu, 0xbb67ae85u, 0x6a09e667u);                    \
        const __m128i init_cdgh_ =                                                                 \
            _mm_setr_epi32(0x5be0cd19u, 0x1f83d9abu, 0xa54ff53au, 0x3c6ef372u);                    \
        __m128i abef0_ = _mm_loadu_si128(reinterpret_cast<const __m128i*>((MID).abef_raw));        \
        __m128i cdgh0_ = _mm_loadu_si128(reinterpret_cast<const __m128i*>((MID).cdgh_raw));        \
        __m128i abef1_ = abef0_, cdgh1_ = cdgh0_;                                                  \
        const __m128i w1_init_ =                                                                   \
            _mm_loadu_si128(reinterpret_cast<const __m128i*>((MID).w_raw + 4));                    \
        const __m128i msg1_01_ =                                                                   \
            _mm_loadu_si128(reinterpret_cast<const __m128i*>((MID).msg1_01_raw));                  \
        __m128i a_[4], b_[4];                                                                      \
        a_[1] = w1_init_;                                                                          \
        b_[1] = w1_init_;                                                                          \
        a_[2] = _mm_setr_epi32(int((MID).w_raw[8]), int((MID).w_raw[9]), int((MID).w_raw[10]),     \
                               int(tpow::bswap32(uint32_t(CTR0))));                                \
        b_[2] = _mm_setr_epi32(int((MID).w_raw[8]), int((MID).w_raw[9]), int((MID).w_raw[10]),     \
                               int(tpow::bswap32(uint32_t(CTR1))));                                \
        a_[3] = _mm_setr_epi32(int(tpow::bswap32(uint32_t((CTR0) >> 32))), int(0x80000000u), 0,    \
                               52 * 8);                                                            \
        b_[3] = _mm_setr_epi32(int(tpow::bswap32(uint32_t((CTR1) >> 32))), int(0x80000000u), 0,    \
                               52 * 8);                                                            \
        {                                                                                          \
            const __m128i k2_ = _mm_load_si128(reinterpret_cast<const __m128i*>(K_ + 8));          \
            const __m128i wk0_ = _mm_add_epi32(a_[2], k2_);                                        \
            const __m128i wk1_ = _mm_add_epi32(b_[2], k2_);                                        \
            abef0_ = _mm_sha256rnds2_epu32(abef0_, cdgh0_, _mm_srli_si128(wk0_, 8));               \
            abef1_ = _mm_sha256rnds2_epu32(abef1_, cdgh1_, _mm_srli_si128(wk1_, 8));               \
        }                                                                                          \
        {                                                                                          \
            const __m128i k3_ = _mm_load_si128(reinterpret_cast<const __m128i*>(K_ + 12));         \
            const __m128i wk0_ = _mm_add_epi32(a_[3], k3_);                                        \
            const __m128i wk1_ = _mm_add_epi32(b_[3], k3_);                                        \
            cdgh0_ = _mm_sha256rnds2_epu32(cdgh0_, abef0_, wk0_);                                  \
            cdgh1_ = _mm_sha256rnds2_epu32(cdgh1_, abef1_, wk1_);                                  \
            abef0_ = _mm_sha256rnds2_epu32(abef0_, cdgh0_, _mm_srli_si128(wk0_, 8));               \
            abef1_ = _mm_sha256rnds2_epu32(abef1_, cdgh1_, _mm_srli_si128(wk1_, 8));               \
        }                                                                                          \
        {                                                                                          \
            __m128i x0_ = _mm_add_epi32(msg1_01_, _mm_alignr_epi8(a_[3], a_[2], 4));               \
            __m128i x1_ = _mm_add_epi32(msg1_01_, _mm_alignr_epi8(b_[3], b_[2], 4));               \
            a_[0] = _mm_sha256msg2_epu32(x0_, a_[3]);                                              \
            b_[0] = _mm_sha256msg2_epu32(x1_, b_[3]);                                              \
            const __m128i k4_ = _mm_load_si128(reinterpret_cast<const __m128i*>(K_ + 16));         \
            const __m128i wk0_ = _mm_add_epi32(a_[0], k4_);                                        \
            const __m128i wk1_ = _mm_add_epi32(b_[0], k4_);                                        \
            cdgh0_ = _mm_sha256rnds2_epu32(cdgh0_, abef0_, wk0_);                                  \
            cdgh1_ = _mm_sha256rnds2_epu32(cdgh1_, abef1_, wk1_);                                  \
            abef0_ = _mm_sha256rnds2_epu32(abef0_, cdgh0_, _mm_srli_si128(wk0_, 8));               \
            abef1_ = _mm_sha256rnds2_epu32(abef1_, cdgh1_, _mm_srli_si128(wk1_, 8));               \
        }                                                                                          \
        for (int t_ = 5; t_ < 16; ++t_) {                                                          \
            const int i_ = t_ & 3;                                                                 \
            const int i1_ = (i_ + 1) & 3, i2_ = (i_ + 2) & 3, i3_ = (i_ + 3) & 3;                  \
            __m128i x0_ = _mm_sha256msg1_epu32(a_[i_], a_[i1_]);                                   \
            __m128i x1_ = _mm_sha256msg1_epu32(b_[i_], b_[i1_]);                                   \
            x0_ = _mm_add_epi32(x0_, _mm_alignr_epi8(a_[i3_], a_[i2_], 4));                        \
            x1_ = _mm_add_epi32(x1_, _mm_alignr_epi8(b_[i3_], b_[i2_], 4));                        \
            a_[i_] = _mm_sha256msg2_epu32(x0_, a_[i3_]);                                           \
            b_[i_] = _mm_sha256msg2_epu32(x1_, b_[i3_]);                                           \
            const __m128i kt_ = _mm_load_si128(reinterpret_cast<const __m128i*>(K_ + 4 * t_));     \
            const __m128i wk0_ = _mm_add_epi32(a_[i_], kt_);                                       \
            const __m128i wk1_ = _mm_add_epi32(b_[i_], kt_);                                       \
            cdgh0_ = _mm_sha256rnds2_epu32(cdgh0_, abef0_, wk0_);                                  \
            cdgh1_ = _mm_sha256rnds2_epu32(cdgh1_, abef1_, wk1_);                                  \
            abef0_ = _mm_sha256rnds2_epu32(abef0_, cdgh0_, _mm_srli_si128(wk0_, 8));               \
            abef1_ = _mm_sha256rnds2_epu32(abef1_, cdgh1_, _mm_srli_si128(wk1_, 8));               \
        }                                                                                          \
        abef0_ = _mm_add_epi32(init_abef_, abef0_);                                                \
        cdgh0_ = _mm_add_epi32(init_cdgh_, cdgh0_);                                                \
        abef1_ = _mm_add_epi32(init_abef_, abef1_);                                                \
        cdgh1_ = _mm_add_epi32(init_cdgh_, cdgh1_);                                                \
        const __m128i rev_ =                                                                       \
            _mm_setr_epi8(15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0);                   \
        (HI0) = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh0_, abef0_), rev_);                        \
        (LO0) = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh0_, abef0_), rev_);                        \
        (HI1) = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh1_, abef1_), rev_);                        \
        (LO1) = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh1_, abef1_), rev_);                        \
    } while (0)

// 2-way interleaved SHA-NI PRG: computes two 32-byte blocks in parallel.
template <bool Xor80>
SHA_TARGET void prg2_impl(const Midstate& mid, uint64_t ctr0, uint8_t* out0,
                          uint64_t ctr1, uint8_t* out1) {
    __m128i hi0, lo0, hi1, lo1;
    AMX_SHA_PRG2_REGS(mid, ctr0, ctr1, hi0, lo0, hi1, lo1);
    if constexpr (Xor80) {
        const __m128i m80 = _mm_set1_epi8(char(0x80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out0), _mm_xor_si128(hi0, m80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out0 + 16), _mm_xor_si128(lo0, m80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out1), _mm_xor_si128(hi1, m80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out1 + 16), _mm_xor_si128(lo1, m80));
    } else {
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out0), hi0);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out0 + 16), lo0);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out1), hi1);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out1 + 16), lo1);
    }
}

SHA_INLINE void compress1(State& s, __m128i w0, __m128i w1, __m128i w2, __m128i w3) {
    alignas(16) static constexpr uint32_t K[64] = TPOW_SHA256_K;
    __m128i w[4] = {w0, w1, w2, w3};
    __m128i abef = s.abef, cdgh = s.cdgh;
    #pragma GCC unroll 16
    for (int t = 0; t < 16; ++t) {
        const int i = t & 3;
        if (t >= 4) {
            __m128i x = _mm_sha256msg1_epu32(w[i], w[(i + 1) & 3]);
            x = _mm_add_epi32(x, _mm_alignr_epi8(w[(i + 3) & 3], w[(i + 2) & 3], 4));
            w[i] = _mm_sha256msg2_epu32(x, w[(i + 3) & 3]);
        }
        const __m128i wk = _mm_add_epi32(w[i], load128(K + 4 * t));
        cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk);
        abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk, 8));
    }
    s.abef = _mm_add_epi32(s.abef, abef);
    s.cdgh = _mm_add_epi32(s.cdgh, cdgh);
}

SHA_INLINE void compress2(State& s0, State& s1,
                          __m128i a0, __m128i a1, __m128i a2, __m128i a3,
                          __m128i b0, __m128i b1, __m128i b2, __m128i b3) {
    alignas(16) static constexpr uint32_t K[64] = TPOW_SHA256_K;
    __m128i a[4] = {a0, a1, a2, a3};
    __m128i b[4] = {b0, b1, b2, b3};
    __m128i abef0 = s0.abef, cdgh0 = s0.cdgh;
    __m128i abef1 = s1.abef, cdgh1 = s1.cdgh;
    #pragma GCC unroll 16
    for (int t = 0; t < 16; ++t) {
        const int i = t & 3;
        if (t >= 4) {
            const int i1 = (i + 1) & 3, i2 = (i + 2) & 3, i3 = (i + 3) & 3;
            __m128i x0 = _mm_sha256msg1_epu32(a[i], a[i1]);
            __m128i x1 = _mm_sha256msg1_epu32(b[i], b[i1]);
            x0 = _mm_add_epi32(x0, _mm_alignr_epi8(a[i3], a[i2], 4));
            x1 = _mm_add_epi32(x1, _mm_alignr_epi8(b[i3], b[i2], 4));
            a[i] = _mm_sha256msg2_epu32(x0, a[i3]);
            b[i] = _mm_sha256msg2_epu32(x1, b[i3]);
        }
        const __m128i kt = load128(K + 4 * t);
        const __m128i wk0 = _mm_add_epi32(a[i], kt);
        const __m128i wk1 = _mm_add_epi32(b[i], kt);
        cdgh0 = _mm_sha256rnds2_epu32(cdgh0, abef0, wk0);
        cdgh1 = _mm_sha256rnds2_epu32(cdgh1, abef1, wk1);
        abef0 = _mm_sha256rnds2_epu32(abef0, cdgh0, _mm_srli_si128(wk0, 8));
        abef1 = _mm_sha256rnds2_epu32(abef1, cdgh1, _mm_srli_si128(wk1, 8));
    }
    s0.abef = _mm_add_epi32(s0.abef, abef0);
    s0.cdgh = _mm_add_epi32(s0.cdgh, cdgh0);
    s1.abef = _mm_add_epi32(s1.abef, abef1);
    s1.cdgh = _mm_add_epi32(s1.cdgh, cdgh1);
}

SHA_TARGET void digest1(const Midstate& mid, uint64_t unit, const uint32_t* y, uint8_t* out) {
    State s = initial();
    compress1(s, load128(mid.w_raw), load128(mid.w_raw + 4),
              _mm_setr_epi32(int(mid.w_raw[8]), int(mid.w_raw[9]),
                             int(tpow::bswap32(uint32_t(unit))),
                             int(tpow::bswap32(uint32_t(unit >> 32)))),
              byteswap(load128(y)));
    y += 4;
    for (int i = 0; i < 7; ++i, y += 16) {
        compress1(s, byteswap(load128(y)), byteswap(load128(y + 4)),
                  byteswap(load128(y + 8)), byteswap(load128(y + 12)));
    }
    compress1(s, byteswap(load128(y)), byteswap(load128(y + 4)), byteswap(load128(y + 8)),
              _mm_setr_epi32(int(0x80000000u), 0, 0, 560 * 8));
    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
}

// 2-way interleaved SHA-NI unit digest: hashes two 560-byte units simultaneously.
SHA_TARGET void digest2(const Midstate& mid,
                        uint64_t u0, const uint32_t* y0, uint8_t* out0,
                        uint64_t u1, const uint32_t* y1, uint8_t* out1) {
    State s0 = initial(), s1 = initial();
    const __m128i w0 = load128(mid.w_raw);
    const __m128i w1 = load128(mid.w_raw + 4);
    compress2(s0, s1,
              w0, w1,
              _mm_setr_epi32(int(mid.w_raw[8]), int(mid.w_raw[9]),
                             int(tpow::bswap32(uint32_t(u0))),
                             int(tpow::bswap32(uint32_t(u0 >> 32)))),
              byteswap(load128(y0)),
              w0, w1,
              _mm_setr_epi32(int(mid.w_raw[8]), int(mid.w_raw[9]),
                             int(tpow::bswap32(uint32_t(u1))),
                             int(tpow::bswap32(uint32_t(u1 >> 32)))),
              byteswap(load128(y1)));
    y0 += 4;
    y1 += 4;
    for (int i = 0; i < 7; ++i, y0 += 16, y1 += 16) {
        compress2(s0, s1,
                  byteswap(load128(y0)), byteswap(load128(y0 + 4)),
                  byteswap(load128(y0 + 8)), byteswap(load128(y0 + 12)),
                  byteswap(load128(y1)), byteswap(load128(y1 + 4)),
                  byteswap(load128(y1 + 8)), byteswap(load128(y1 + 12)));
    }
    const __m128i tail = _mm_setr_epi32(int(0x80000000u), 0, 0, 560 * 8);
    compress2(s0, s1,
              byteswap(load128(y0)), byteswap(load128(y0 + 4)), byteswap(load128(y0 + 8)), tail,
              byteswap(load128(y1)), byteswap(load128(y1 + 4)), byteswap(load128(y1 + 8)), tail);
    write16(out0, _mm_unpackhi_epi64(s0.cdgh, s0.abef));
    write16(out1, _mm_unpackhi_epi64(s1.cdgh, s1.abef));
}

// Batched pure-SSE/SHA-NI PRG chunk generator (16 rows x n_blks blocks -> L1D buffer).
// Strictly separated from AVX-512 so zero SSE/AVX-512 state-transition penalties occur.
SHA_TARGET void prg_chunk(const Midstate& mid, uint64_t row0, uint64_t blocks_per_row,
                          int blk0, int n_blks, uint8_t (*out)[16][32]) {
    for (int b = 0; b < n_blks; ++b) {
        const uint64_t blk = uint64_t(blk0 + b);
        for (int r = 0; r < 16; r += 2) {
            const uint64_t c0 = (row0 + uint64_t(r)) * blocks_per_row + blk;
            const uint64_t c1 = (row0 + uint64_t(r + 1)) * blocks_per_row + blk;
            __m128i hi0, lo0, hi1, lo1;
            AMX_SHA_PRG2_REGS(mid, c0, c1, hi0, lo0, hi1, lo1);
            _mm_store_si128(reinterpret_cast<__m128i*>(out[b][r] + 0), hi0);
            _mm_store_si128(reinterpret_cast<__m128i*>(out[b][r] + 16), lo0);
            _mm_store_si128(reinterpret_cast<__m128i*>(out[b][r + 1] + 0), hi1);
            _mm_store_si128(reinterpret_cast<__m128i*>(out[b][r + 1] + 16), lo1);
        }
    }
}

SHA_TARGET void prg_x0_batch(const Midstate& mid, uint64_t ctr0, unsigned n_blocks, uint8_t* out) {
    const __m128i m80 = _mm_set1_epi8(char(0x80));
    for (unsigned i = 0; i < n_blocks; i += 2) {
        __m128i hi0, lo0, hi1, lo1;
        AMX_SHA_PRG2_REGS(mid, ctr0 + i, ctr0 + i + 1, hi0, lo0, hi1, lo1);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out + size_t(i) * 32u + 0), _mm_xor_si128(hi0, m80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out + size_t(i) * 32u + 16), _mm_xor_si128(lo0, m80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out + size_t(i + 1) * 32u + 0), _mm_xor_si128(hi1, m80));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(out + size_t(i + 1) * 32u + 16), _mm_xor_si128(lo1, m80));
    }
}

#undef SHA_INLINE
#undef SHA_TARGET

}  // namespace amx_sha
#endif  // VNNI_NATIVE

namespace amx {
namespace {

constexpr int max_threads = threads;
constexpr unsigned max_chunk = chunk_units;
constexpr int max_rows = int(max_chunk) * 16;

// 261 balanced model-generation tasks across layers 0..5:
//   0..3     : L0 (16 panels of 64x64 each = 64 panels total)
//   4..259   : L1..L4 (4 * 64 = 256 panels of 64x4096 each)
//   260      : L5 (1 panel of 32x4096)
constexpr unsigned kModelTasks = 261;

template <class T>
struct Atomic {
    T x{};
    T load() const { return __atomic_load_n(&x, __ATOMIC_ACQUIRE); }
    void store(T v) { __atomic_store_n(&x, v, __ATOMIC_RELEASE); }
    T fetch_add(T v) { return __atomic_fetch_add(&x, v, __ATOMIC_ACQ_REL); }
    T fetch_sub(T v) { return __atomic_fetch_sub(&x, v, __ATOMIC_ACQ_REL); }
    bool claim(T& expected, T value) {
        return __atomic_compare_exchange_n(&x, &expected, value, false,
                                           __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
    }
};

struct alignas(64) Scratch {
    alignas(64) uint8_t x0[max_rows * 64];
    alignas(64) uint8_t buf0[max_rows * row_stride];
    alignas(64) uint8_t buf1[max_rows * row_stride];
    alignas(64) uint32_t head[max_chunk * 128];
};

struct alignas(64) Args {
    int cpu = -1;
    unsigned id = 0;
    Atomic<unsigned> phase;
    Scratch* scratch = nullptr;
};

struct Job {
    unsigned delta = 0;
    unsigned count = 0;
};

// Persistent host allocations (created once in amx::init(), 0 GPU memory).
Model* g_model = nullptr;
Scratch* g_scratch[max_threads] = {};
bool g_initialized = false;
bool g_sha_ni = false;
int g_worker_count = 0;

Args args[max_threads];
pthread_t pool[max_threads];
int active = 0;

// Per-run state.
tpow::SeedWords g_seed_words;
tpow::PrgMidstate g_w_mid[6];
tpow::PrgMidstate g_b_mid[6];
tpow::PrgMidstate g_x_mid;
tpow::DigestMidstate g_d_mid;
#if VNNI_NATIVE
amx_sha::Midstate g_sha_w[6];
amx_sha::Midstate g_sha_b[6];
amx_sha::Midstate g_sha_x;
amx_sha::Midstate g_sha_d;
#endif

uint64_t end_unit = 0;
uint64_t wall_start = 0;
uint64_t cpu_start = 0;
uint64_t deadline = 0;
uint64_t model_done_wall = 0;
unsigned capacity = 0;
bool unlimited = false;
bool skip_model_gen = false;

alignas(64) Atomic<bool> stop, closing, approaching;
alignas(64) Atomic<unsigned> drain_stage;   // 0: 48u, 1: 24u, 2: 6u, 3: 1u drain
alignas(64) Atomic<unsigned> big_inflight;  // multi-unit claims currently owned by workers
alignas(64) Atomic<unsigned> next_unit;
alignas(64) Atomic<unsigned> model_task;
Atomic<unsigned> ready[max_units / grain];
alignas(64) uint8_t results[size_t(max_units) * 16];

uint64_t now(clockid_t id) {
    timespec ts{};
    if (clock_gettime(id, &ts)) return 0;
    return uint64_t(ts.tv_sec) * 1000000000ull + uint64_t(ts.tv_nsec);
}

bool cancel() {
    stop.store(true);
    return false;
}

// allow_finish_on_closing: true only for 1-unit drain jobs so join() completes in <= 4 ms
// without discarding nearly-finished drain work, while multi-unit jobs abort immediately.
bool budget(bool allow_finish_on_closing) {
    while (!stop.load()) {
        if (closing.load() && !allow_finish_on_closing) return false;
        const uint64_t wall = now(CLOCK_MONOTONIC);
        if (deadline && wall >= deadline) return cancel();
        if (unlimited) return true;
        const int delay = policy::pause_ns(wall_start, cpu_start, wall,
                                           now(CLOCK_PROCESS_CPUTIME_ID));
        if (delay < 0) return cancel();
        if (!delay) return true;
        if (closing.load()) return false;
        const timespec ts = {0, delay};
        if (nanosleep(&ts, nullptr) != 0) return cancel();
    }
    return false;
}

bool synchronize(Args& arg) {
    const unsigned phase = arg.phase.load() + 1;
    arg.phase.store(phase);
    for (int i = 0; i < g_worker_count; ++i) {
        auto& peer = args[i];
        unsigned spins = 0;
        while (peer.phase.load() < phase) {
            if (stop.load()) return false;
#if VNNI_NATIVE
            _mm_pause();
#endif
            if (++spins == 4096) {
                spins = 0;
                if (!budget(false)) return false;
            }
        }
    }
    return !stop.load();
}

inline void prg_block_scalar(const tpow::PrgMidstate& mid, uint64_t ctr, uint8_t* out, bool xor80) {
    uint32_t w[8];
    tpow::prg_block_mid(mid, ctr, w);
    for (int i = 0; i < 8; ++i) {
        uint32_t v = tpow::bswap32(w[i]);
        if (xor80) v ^= 0x80808080u;
        __builtin_memcpy(out + 4 * i, &v, 4);
    }
}

inline void prg2(int layer_or_neg1_for_x, bool is_bias, uint64_t c0, uint8_t* o0,
                 uint64_t c1, uint8_t* o1, bool xor80) {
#if VNNI_NATIVE
    if (g_sha_ni) {
        const amx_sha::Midstate& m =
            (layer_or_neg1_for_x < 0) ? g_sha_x : (is_bias ? g_sha_b[layer_or_neg1_for_x] : g_sha_w[layer_or_neg1_for_x]);
        if (xor80) amx_sha::prg2_impl<true>(m, c0, o0, c1, o1);
        else amx_sha::prg2_impl<false>(m, c0, o0, c1, o1);
        return;
    }
#endif
    const tpow::PrgMidstate& m =
        (layer_or_neg1_for_x < 0) ? g_x_mid : (is_bias ? g_b_mid[layer_or_neg1_for_x] : g_w_mid[layer_or_neg1_for_x]);
    prg_block_scalar(m, c0, o0, xor80);
    prg_block_scalar(m, c1, o1, xor80);
}

// Generate and VNNI-pack one panel of layer `l` (panel width P = 64 for l=0..4, 32 for l=5),
// computing exact row sums and folding -128 * S_l[j] (+ 0x80000000u output shift for l < 5) into b_l.
// Keeps legacy-SSE SHA-NI and AVX-512 strictly separated across an 8 KiB L1D chunk buffer so GCC
// emits clean vzeroupper boundaries (zero SSE/AVX-512 transition penalties and zero ZMM spills).
void pack_panel(int l, int panel_idx) {
    constexpr int kBlkChunk = 16;  // 16 blocks x 16 rows x 32 B = 8 KiB (L1D resident)
    const int K = in_width(l);
    const int P = panel_cols(l);
    const int j0 = panel_idx * P;
    const int blocks_per_row = K / 32;
    uint32_t* panel_dst = reinterpret_cast<uint32_t*>(
        g_model->w + start(l) + size_t(panel_idx) * size_t(P) * size_t(K));
    uint32_t* bias_dst = g_model->b + bias_start(l) + j0;

    alignas(64) int32_t sums[64] = {};
    alignas(64) uint8_t tmp[kBlkChunk][16][32];

    for (int c_base = 0; c_base < P; c_base += 16) {
        int32_t* s16 = sums + c_base;
        for (int blk0 = 0; blk0 < blocks_per_row; blk0 += kBlkChunk) {
            const int n_blks = (blocks_per_row - blk0 < kBlkChunk) ? (blocks_per_row - blk0) : kBlkChunk;
#if VNNI_NATIVE
            if (g_sha_ni) {
                amx_sha::prg_chunk(g_sha_w[l], uint64_t(j0 + c_base), uint64_t(blocks_per_row),
                                   blk0, n_blks, tmp);
            } else
#endif
            {
                for (int b = 0; b < n_blks; ++b) {
                    const uint64_t blk = uint64_t(blk0 + b);
                    for (int r = 0; r < 16; r += 2) {
                        const uint64_t c0 = uint64_t(j0 + c_base + r) * uint64_t(blocks_per_row) + blk;
                        const uint64_t c1 = uint64_t(j0 + c_base + r + 1) * uint64_t(blocks_per_row) + blk;
                        prg2(l, false, c0, tmp[b][r], c1, tmp[b][r + 1], false);
                    }
                }
            }
            amx_vnni::scatter_and_sum_chunk(tmp, n_blks, panel_dst, P, c_base, blk0, s16);
        }
    }

    // Generate P canonical biases (P / 8 PRG blocks, always even: 8 for P=64, 4 for P=32).
    alignas(64) uint8_t raw_b[64 * 4];
    const int b_blocks = P / 8;
    const uint64_t b_ctr0 = uint64_t(j0) / 8u;
    for (int i = 0; i < b_blocks; i += 2) {
        prg2(l, true, b_ctr0 + uint64_t(i), raw_b + i * 32,
             b_ctr0 + uint64_t(i + 1), raw_b + (i + 1) * 32, false);
    }
    const uint32_t flip = (l < 5) ? 0x80000000u : 0u;
    for (int c = 0; c < P; ++c) {
        uint32_t b_raw;
        __builtin_memcpy(&b_raw, raw_b + c * 4, 4);
        bias_dst[c] = ((b_raw - 128u * uint32_t(sums[c])) * tpow::Q_MUL) ^ flip;
    }
}

bool build_model(Args& arg) {
    if (!skip_model_gen) {
        for (;;) {
            if (!budget(false)) return false;
            const unsigned task = model_task.fetch_add(1);
            if (task >= kModelTasks) break;
            if (task < 4u) {
                const int p0 = int(task) * 16;
                for (int p = p0; p < p0 + 16; ++p) pack_panel(0, p);
            } else if (task < 260u) {
                const unsigned idx = task - 4u;
                const int l = 1 + int(idx / 64u);
                const int p = int(idx % 64u);
                pack_panel(l, p);
            } else {
                pack_panel(5, 0);
            }
        }
    }
    if (!synchronize(arg)) return false;
    if (arg.id == 0) model_done_wall = now(CLOCK_MONOTONIC);
    return true;
}

bool calculate(Args& arg, uint64_t first, unsigned units, uint8_t* output) {
    Scratch& s = *arg.scratch;
    const int rows = int(units) * 16;
    const bool drain_job = (units == 1);

    // 1. Input PRG -> u8 shifted activations (x0 ^ 0x80), 32 blocks/unit (always even).
    const unsigned x_blocks = units * 32u;
    const uint64_t x_ctr0 = first * 32ull;
#if VNNI_NATIVE
    if (g_sha_ni) {
        amx_sha::prg_x0_batch(g_sha_x, x_ctr0, x_blocks, s.x0);
    } else
#endif
    {
        for (unsigned i = 0; i < x_blocks; i += 2) {
            prg2(-1, false, x_ctr0 + i, s.x0 + size_t(i) * 32u,
                 x_ctr0 + i + 1, s.x0 + size_t(i + 1) * 32u, true);
        }
    }

    // 2. Layer 0 (embed: K=64, N=4096): 64 panels -> s.buf0 (u8 shifted).
    if (!budget(drain_job)) return false;
    {
        const int8_t* w0 = g_model->w + start(0);
        const uint32_t* b0 = g_model->b + bias_start(0);
        for (int p = 0; p < 64; ++p) {
            amx_vnni::run_panel_64<64, 64, row_stride>(
                rows, s.x0, w0 + size_t(p) * 64u * 64u, b0 + p * 64, s.buf0 + p * 64);
        }
    }

    // 3. Layers 1..4 (hidden: K=4096, N=4096): ping-pong s.buf0 <-> s.buf1.
    // Check budget every ~0.4-0.5 ms of work (every panel for 24-48u, 4 panels for 6u, 16 for 1u)
    // to keep CLOCK_PROCESS_CPUTIME_ID syscall overhead < 0.1% while pacing tightly.
    const int check_mask = (units >= 24u) ? 0 : ((units >= 3u) ? 3 : 15);
    uint8_t* src_buf = s.buf0;
    uint8_t* dst_buf = s.buf1;
    for (int l = 1; l <= 4; ++l) {
        const int8_t* wl = g_model->w + start(l);
        const uint32_t* bl = g_model->b + bias_start(l);
        for (int p = 0; p < 64; ++p) {
            if ((p & check_mask) == 0 && !budget(drain_job)) return false;
            amx_vnni::run_panel_64<4096, row_stride, row_stride>(
                rows, src_buf, wl + size_t(p) * 64u * 4096u, bl + p * 64, dst_buf + p * 64);
        }
        uint8_t* tmp = src_buf;
        src_buf = dst_buf;
        dst_buf = tmp;
    }

    // 4. Layer 5 (head: K=4096, N=32): 8x32 microkernel -> unshifted canonical int8 in s.head.
    if (!budget(drain_job)) return false;
    {
        const int8_t* w5 = g_model->w + start(5);
        const uint32_t* b5 = g_model->b + bias_start(5);
        uint8_t* head_bytes = reinterpret_cast<uint8_t*>(s.head);
        for (int r = 0; r < rows; r += 8) {
            amx_vnni::tile_8x32<row_stride>(src_buf + size_t(r) * row_stride, w5, b5,
                                            head_bytes + size_t(r) * 32u);
        }
    }

    // 5. Unit digests (9-block SHA-256, 2-way interleaved SHA-NI when available).
    unsigned i = 0;
#if VNNI_NATIVE
    if (g_sha_ni) {
        for (; i + 1 < units; i += 2) {
            amx_sha::digest2(g_sha_d,
                             first + i, s.head + size_t(i) * 128u, output + size_t(i) * 16u,
                             first + i + 1, s.head + size_t(i + 1) * 128u, output + size_t(i + 1) * 16u);
        }
        if (i < units) {
            amx_sha::digest1(g_sha_d, first + i, s.head + size_t(i) * 128u, output + size_t(i) * 16u);
        }
        return true;
    }
#endif
    for (; i < units; ++i) {
        tpow::unit_digest_512_mid(g_d_mid, first + i, s.head + size_t(i) * 128u,
                                  output + size_t(i) * 16u);
    }
    return true;
}

Job claim() {
    unsigned before = next_unit.load();
    while (before < capacity && !closing.load() && budget(false)) {
        unsigned stage = approaching.load() ? 3u : drain_stage.load();
        unsigned n = (stage == 0u) ? chunk_units
                   : (stage == 1u ? 24u : (stage == 2u ? 6u : drain));
        if (n > chunk_units) n = chunk_units;
        if (n > capacity - before) n = capacity - before;
        if (!n) break;
        // Register a multi-unit claim BEFORE the CAS so join_settled() never observes a
        // zero in-flight count while a worker is about to start a long claim.
        if (n > 1) big_inflight.fetch_add(1);
        if (next_unit.claim(before, before + n)) return {before + n, n};
        if (n > 1) big_inflight.fetch_sub(1);
    }
    return {};
}

#if VNNI_NATIVE
int read_sysfs_int(const char* path) {
    FILE* f = fopen(path, "r");
    if (!f) return -1;
    int value = -1;
    if (fscanf(f, "%d", &value) != 1) value = -1;
    fclose(f);
    return value;
}

int topology(int cpu, const char* key) {
    char path[128];
    snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/topology/%s", cpu, key);
    return read_sysfs_int(path);
}

int l3_cache_id(int cpu) {
    char path[128];
    snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cache/index3/id", cpu);
    return read_sysfs_int(path);
}

void bind_best_effort(const Args& arg) {
    if (arg.cpu < 0) return;
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(arg.cpu, &mask);
    (void)pthread_setaffinity_np(pthread_self(), sizeof(mask), &mask);
}
#endif

void* worker(void* p) {
    auto& arg = *static_cast<Args*>(p);
#if VNNI_NATIVE
    bind_best_effort(arg);
#endif
    if (!build_model(arg)) return nullptr;

    while (!stop.load()) {
        const Job job = claim();
        if (!job.count) break;
        uint8_t* dst = results + size_t(max_units - job.delta) * 16u;
        const bool ok = calculate(arg, end_unit - job.delta, job.count, dst);
        if (ok) ready[(job.delta - job.count) / grain].store(job.count);
        if (job.count > 1) big_inflight.fetch_sub(1);
        if (!ok) break;
    }
    return nullptr;
}

void prepare_seed(const uint8_t* seed) {
    g_seed_words = tpow::seed_words(seed);
    for (int l = 0; l < 6; ++l) {
        g_w_mid[l] = tpow::make_prg_midstate(g_seed_words, tpow::stream_w(uint32_t(l)));
        g_b_mid[l] = tpow::make_prg_midstate(g_seed_words, tpow::stream_b(uint32_t(l)));
    }
    g_x_mid = tpow::make_prg_midstate(g_seed_words, tpow::STREAM_X);
    g_d_mid = tpow::make_digest_midstate(g_seed_words);
#if VNNI_NATIVE
    if (g_sha_ni) {
        for (int l = 0; l < 6; ++l) {
            amx_sha::make_midstate(g_w_mid[l].w, true, &g_sha_w[l]);
            amx_sha::make_midstate(g_b_mid[l].w, true, &g_sha_b[l]);
        }
        amx_sha::make_midstate(g_x_mid.w, true, &g_sha_x);
        amx_sha::make_midstate(g_d_mid.w, false, &g_sha_d);
    }
#endif
}

void start_pool(const uint8_t* seed, uint64_t end, unsigned cap, bool cpu_only,
                uint64_t ns_deadline, bool reuse_model) {
    wall_start = now(CLOCK_MONOTONIC);
    cpu_start = now(CLOCK_PROCESS_CPUTIME_ID);
    model_done_wall = wall_start;
    capacity = (wall_start && cpu_start && g_initialized && g_worker_count > 0) ? cap : 0;
    end_unit = end;
    unlimited = cpu_only;
    deadline = ns_deadline ? (wall_start + ns_deadline) : 0;
    skip_model_gen = reuse_model;

    if (!capacity) return;

    prepare_seed(seed);
    next_unit.store(0);
    model_task.store(0);
    big_inflight.store(0);
    stop.store(false);
    closing.store(false);
    approaching.store(false);
    drain_stage.store(0u);
    for (unsigned i = 0; i < capacity / grain; ++i) ready[i].store(0);
    for (int i = 0; i < g_worker_count; ++i) {
        args[i].id = unsigned(i);
        args[i].phase.store(0);
    }

    for (active = 0; active < g_worker_count; ++active) {
        if (pthread_create(&pool[active], nullptr, worker, &args[active]) != 0) {
            cancel();
            break;
        }
    }
}

unsigned wait_pool() {
    for (int i = 0; i < active; ++i) pthread_join(pool[i], nullptr);
    active = 0;
    return completed();
}

void* alloc_aligned64(size_t bytes) {
    void* ptr = nullptr;
    if (posix_memalign(&ptr, 64, bytes) != 0) return nullptr;
    return ptr;
}

void* alloc_huge_or_64(size_t bytes) {
#if defined(__linux__) && defined(MADV_HUGEPAGE)
    constexpr size_t kHpAlign = 2ull << 20;
    const size_t padded = (bytes + kHpAlign - 1u) & ~(kHpAlign - 1u);
    void* ptr = nullptr;
    if (posix_memalign(&ptr, kHpAlign, padded) == 0 && ptr) {
        (void)madvise(ptr, padded, MADV_HUGEPAGE);
        return ptr;
    }
#endif
    return alloc_aligned64(bytes);
}

bool self_test() {
    // Official tpow-v1 KAT vectors (seed = 00 01 02 ... 1f, tests/vectors/tpow-v1.json):
    uint8_t seed[32];
    for (int i = 0; i < 32; ++i) seed[i] = uint8_t(i);
    static constexpr uint8_t kWantD03[4][16] = {
        {0x76, 0x94, 0x0d, 0x52, 0xe4, 0xc2, 0xde, 0xe6,
         0x22, 0x32, 0xba, 0x4f, 0x78, 0x24, 0x91, 0xb6},  // D_0
        {0x5a, 0x64, 0xd5, 0xd8, 0x87, 0xb4, 0xcd, 0x86,
         0xcb, 0x3a, 0x84, 0x3c, 0x63, 0xc3, 0x6d, 0xe3},  // D_1
        {0x98, 0xc1, 0x49, 0x60, 0xbc, 0x04, 0x2d, 0x57,
         0x01, 0x75, 0x35, 0x20, 0x94, 0x7f, 0x12, 0x3a},  // D_2
        {0x7f, 0x8e, 0x80, 0x43, 0x8e, 0x15, 0xea, 0xf2,
         0x5c, 0xc8, 0xc1, 0xa8, 0xd9, 0x66, 0x72, 0x0a},  // D_3
    };
    static constexpr uint8_t kWantD240[16] = {
        0xed, 0x42, 0xcc, 0x12, 0x66, 0x05, 0x0c, 0x5a,
        0xe1, 0xf5, 0x15, 0x7b, 0x81, 0x66, 0x45, 0xd6};

    // Pass 1: build model + compute units [0, 7):
    //   - 6-unit claim [1, 7) exercises pure 6x64 steady-state + digest2 (checked on D_1, D_2, D_3)
    //   - 1-unit claim [0, 1) exercises 6+6+4 drain + digest1 (checked on D_0)
    //   - Both threads execute concurrently and publish contiguous suffix.
    start_pool(seed, 7ull, 7u, true, 0, false);
    if (wait_pool() != 7u) return false;
    const uint8_t* got = suffix(7u);
    for (int u = 0; u < 4; ++u) {
        if (memcmp(got + size_t(u) * 16u, kWantD03[u], 16) != 0) return false;
    }

    // Pass 2: reuse model + compute unit 2^40 (exercises 64-bit counter in PRG & digest).
    constexpr uint64_t kHighUnit = 1ull << 40;
    start_pool(seed, kHighUnit + 1ull, 1u, true, 0, true);
    if (wait_pool() != 1u) return false;
    if (memcmp(suffix(1u), kWantD240, 16) != 0) return false;

    return true;
}

}  // namespace

bool supported() {
#if VNNI_NATIVE
    unsigned a = 0, b = 0, c = 0, d = 0;
    if (!__get_cpuid(1, &a, &b, &c, &d)) return false;
    constexpr unsigned kLeaf1Ecx = (1u << 9) | (1u << 19) | (1u << 27);  // SSSE3 | SSE4.1 | OSXSAVE
    if ((c & kLeaf1Ecx) != kLeaf1Ecx) return false;

    // Verify OS enabled SSE + AVX + AVX-512 opmask/ZMM state in XCR0 (0xE6).
    // Does NOT require Intel AMX XCR0 bits — runs natively on AMD EPYC 9654 & Intel Xeon!
    unsigned lo = 0, hi = 0;
    asm volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
    if ((lo & 0xE6u) != 0xE6u) return false;

    if (!__get_cpuid_count(7, 0, &a, &b, &c, &d)) return false;
    constexpr unsigned kAvx512Ebx = (1u << 16) | (1u << 17) | (1u << 30) | (1u << 31);  // F|DQ|BW|VL
    constexpr unsigned kVnniEcx = (1u << 11);                                            // AVX512_VNNI
    if ((b & kAvx512Ebx) != kAvx512Ebx || (c & kVnniEcx) != kVnniEcx) return false;

    g_sha_ni = (b & (1u << 29)) != 0;

    cpu_set_t mask;
    if (sched_getaffinity(0, sizeof(mask), &mask) != 0) return false;
    policy::Core cores[CPU_SETSIZE];
    int n = 0;
    for (int i = 0; i < CPU_SETSIZE; ++i) {
        if (CPU_ISSET(i, &mask)) {
            cores[n++] = {i, topology(i, "physical_package_id"),
                          topology(i, "core_id"), l3_cache_id(i)};
        }
    }
    if (n <= 0) return false;

    int caller_cpu = sched_getcpu();
    policy::Core exclude = {caller_cpu,
                            caller_cpu >= 0 ? topology(caller_cpu, "physical_package_id") : -1,
                            caller_cpu >= 0 ? topology(caller_cpu, "core_id") : -1,
                            caller_cpu >= 0 ? l3_cache_id(caller_cpu) : -1};
    int ids[max_threads] = {-1, -1};
    int wanted = (n >= max_threads) ? max_threads : n;
    if (policy::select(cores, n, ids, wanted, exclude)) {
        for (int i = 0; i < wanted; ++i) args[i].cpu = ids[i];
    } else {
        for (int i = 0; i < wanted; ++i) args[i].cpu = cores[i].cpu;
    }
    g_worker_count = wanted;
    return g_worker_count > 0;
#else
    g_sha_ni = false;
    g_worker_count = max_threads;
    for (int i = 0; i < g_worker_count; ++i) args[i].cpu = -1;
    return true;
#endif
}

bool init() {
    if (g_initialized) return true;
    if (!supported()) return false;
    if (!g_model) {
        g_model = static_cast<Model*>(alloc_huge_or_64(sizeof(Model)));
        if (!g_model) return false;
    }
    for (int i = 0; i < g_worker_count; ++i) {
        if (!g_scratch[i]) {
            g_scratch[i] = static_cast<Scratch*>(alloc_huge_or_64(sizeof(Scratch)));
            if (!g_scratch[i]) return false;
        }
        args[i].scratch = g_scratch[i];
    }
    g_initialized = true;
    if (!self_test()) {
        g_initialized = false;
        return false;
    }
    return true;
}

void begin(const uint8_t* seed, uint64_t end, uint64_t units) {
    if (!g_initialized) return;
    start_pool(seed, end, policy::capacity(units), false, 0, false);
}

unsigned completed() {
    unsigned n = 0;
    while (n < capacity) {
        const unsigned size = ready[n / grain].load();
        if (!size) break;
        n += size;
    }
    return n;
}

void observe(uint64_t n, uint64_t confirmed, unsigned batch, unsigned grid) {
    if (stop.load()) return;
    const uint64_t now_wall = now(CLOCK_MONOTONIC);
    if (now_wall < wall_start || confirmed > n) {
        cancel();
        return;
    }
    const unsigned done = completed();
    const uint64_t rem_gpu = n - confirmed;
    const uint64_t tail_buf = uint64_t(done) + uint64_t(grid);
    // Smooth 48 -> 24 -> 6 -> 1 drain ramp so 93% of run stays at 48u (8x L3/DRAM W reuse)
    // while both workers are guaranteed in 1u drain mode ~170 ms before LATE_JOIN.
    if (rem_gpu <= uint64_t(batch) + tail_buf + uint64_t(grid)) {
        drain_stage.store(3u);
        approaching.store(true);
    } else if (rem_gpu <= uint64_t(2) * batch + tail_buf) {
        if (drain_stage.load() < 2u) drain_stage.store(2u);
    } else if (rem_gpu <= uint64_t(3) * batch + tail_buf) {
        if (drain_stage.load() < 1u) drain_stage.store(1u);
    }
}

unsigned join() {
    closing.store(true);
    return wait_pool();
}

unsigned join_settled(uint64_t max_wait_ns) {
    approaching.store(true);
    const uint64_t t0 = now(CLOCK_MONOTONIC);
    while (!stop.load() && big_inflight.load() != 0) {
        if (now(CLOCK_MONOTONIC) - t0 >= max_wait_ns) break;
        const timespec ts = {0, 500000};  // 0.5 ms of sleep = 0 CPU cores
        if (nanosleep(&ts, nullptr) != 0) break;
    }
    return join();
}

unsigned join_aligned(uint64_t max_suffix, unsigned align_grain, uint64_t max_wait_ns) {
    if (align_grain > 1u && max_wait_ns > 0 && !stop.load()) {
        approaching.store(true);
        const uint64_t t0 = now(CLOCK_MONOTONIC);
        const unsigned cur = completed();
        if (uint64_t(cur) < max_suffix) {
            const unsigned rem = unsigned((max_suffix - uint64_t(cur)) % uint64_t(align_grain));
            // Snap across a fine-tail GPU step cliff when within 12 units (<= 6 ms, hidden behind L4+head).
            if (rem > 0u && rem <= 12u) {
                const uint64_t target_done = uint64_t(cur) + uint64_t(rem);
                while (!stop.load() && uint64_t(completed()) < target_done) {
                    const uint64_t elapsed = now(CLOCK_MONOTONIC) - t0;
                    if (elapsed >= max_wait_ns) break;
                    const timespec ts = {0, 500000};  // 0.5 ms sleep (0 CPU cores)
                    if (nanosleep(&ts, nullptr) != 0) break;
                }
            }
        }
    }
    return join();
}

void abort() {
    stop.store(true);
    closing.store(true);
    (void)wait_pool();
}

const uint8_t* suffix(unsigned count) {
    return results + size_t(max_units - count) * 16u;
}

#ifdef TPOW_VNNI_BENCH
bool bench_run(const uint8_t* seed, uint64_t first_unit, unsigned n_units,
               uint64_t deadline_ns, bool paced, BenchStats* stats, uint8_t* out_digests) {
    if (!init()) return false;
    if (n_units == 0 || n_units > unsigned(max_units)) return false;
    const uint64_t w0 = now(CLOCK_MONOTONIC);
    const uint64_t p0 = now(CLOCK_PROCESS_CPUTIME_ID);
    start_pool(seed, first_unit + n_units, n_units, !paced, deadline_ns, false);
    const unsigned done = wait_pool();
    const uint64_t w1 = now(CLOCK_MONOTONIC);
    const uint64_t p1 = now(CLOCK_PROCESS_CPUTIME_ID);
    if (out_digests && done > 0) {
        memcpy(out_digests, suffix(done), size_t(done) * 16u);
    }
    if (stats) {
        stats->model_ns = (model_done_wall >= w0) ? (model_done_wall - w0) : 0;
        stats->total_ns = w1 - w0;
        stats->cpu_ns = p1 - p0;
        stats->units = done;
        stats->sha_ni = g_sha_ni;
        stats->vnni = (VNNI_NATIVE != 0);
        for (int i = 0; i < g_worker_count && i < 4; ++i) stats->cpus[i] = args[i].cpu;
    }
    return true;
}
#endif

}  // namespace amx

#else  // unsupported platform

namespace amx {
bool supported() { return false; }
bool init() { return false; }
void begin(const uint8_t*, uint64_t, uint64_t) {}
unsigned completed() { return 0; }
void observe(uint64_t, uint64_t, unsigned, unsigned) {}
unsigned join() { return 0; }
unsigned join_aligned(uint64_t, unsigned, uint64_t) { return 0; }
unsigned join_settled(uint64_t) { return 0; }
void abort() {}
const uint8_t* suffix(unsigned) { return nullptr; }
#ifdef TPOW_VNNI_BENCH
bool bench_run(const uint8_t*, uint64_t, unsigned, uint64_t, bool, BenchStats*, uint8_t*) {
    return false;
}
#endif
}  // namespace amx

#endif
