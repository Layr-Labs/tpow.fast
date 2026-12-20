// TPoW-v1 building blocks usable on both host and device (EDITABLE).
//
// Everything here mirrors SPEC.md and the Rust reference (src/spec.rs,
// src/prg.rs, src/model.rs). tools/cuda-host-test checks these functions on
// the CPU against tests/vectors/*.json, so they can be validated without a GPU.
#pragma once
#include <stdint.h>

#if defined(__CUDACC__)
#define TPOW_HD __host__ __device__ __forceinline__
#else
#define TPOW_HD inline
#endif

#if defined(__CUDA_ARCH__)
#define TPOW_UNROLL _Pragma("unroll")
#else
#define TPOW_UNROLL
#endif

namespace tpow {

constexpr uint32_t Q_MUL = 0x9E3779B1u;
constexpr uint32_t STREAM_X = 0x58000000u;
TPOW_HD uint32_t stream_w(uint32_t l) { return 0x57000000u | l; }
TPOW_HD uint32_t stream_b(uint32_t l) { return 0x42000000u | l; }

// q(c, b) = int8(((c + b) * Q_MUL mod 2^32) >> 24)
TPOW_HD int8_t q(int32_t c, uint32_t b) {
    return static_cast<int8_t>(static_cast<uint8_t>(((static_cast<uint32_t>(c) + b) * Q_MUL) >> 24));
}

#define TPOW_SHA256_K                                                                              \
    {0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u, 0x3956c25bu, 0x59f111f1u, 0x923f82a4u,    \
     0xab1c5ed5u, 0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u, 0x72be5d74u, 0x80deb1feu,    \
     0x9bdc06a7u, 0xc19bf174u, 0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu, 0x2de92c6fu,    \
     0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau, 0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,    \
     0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u, 0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu,    \
     0x53380d13u, 0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u, 0xa2bfe8a1u, 0xa81a664bu,    \
     0xc24b8b70u, 0xc76c51a3u, 0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u, 0x19a4c116u,    \
     0x1e376c08u, 0x2748774cu, 0x34b0bcb5u, 0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,    \
     0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u, 0x90befffau, 0xa4506cebu, 0xbef9a3f7u,    \
     0xc67178f2u}

TPOW_HD uint32_t sha_k(int i) {
    constexpr uint32_t K[64] = TPOW_SHA256_K;
    return K[i];
}

TPOW_HD uint32_t rotr(uint32_t x, int n) {
#if defined(__CUDA_ARCH__)
    return __funnelshift_r(x, x, static_cast<unsigned>(n));
#else
    return (x >> n) | (x << (32 - n));
#endif
}

TPOW_HD uint32_t sha_s0(uint32_t x) { return rotr(x, 7) ^ rotr(x, 18) ^ (x >> 3); }
TPOW_HD uint32_t sha_s1(uint32_t x) { return rotr(x, 17) ^ rotr(x, 19) ^ (x >> 10); }

TPOW_HD void sha256_iv(uint32_t st[8]) {
    st[0] = 0x6a09e667u; st[1] = 0xbb67ae85u; st[2] = 0x3c6ef372u; st[3] = 0xa54ff53au;
    st[4] = 0x510e527fu; st[5] = 0x9b05688cu; st[6] = 0x1f83d9abu; st[7] = 0x5be0cd19u;
}

// One SHA-256 compression on 16 big-endian message words.
TPOW_HD void sha256_compress(uint32_t st[8], const uint32_t msg[16]) {
    uint32_t w[16];
TPOW_UNROLL
    for (int i = 0; i < 16; ++i) w[i] = msg[i];
    uint32_t a = st[0], b = st[1], c = st[2], d = st[3], e = st[4], f = st[5], g = st[6], h = st[7];
TPOW_UNROLL
    for (int i = 0; i < 64; ++i) {
        uint32_t wi;
        if (i < 16) {
            wi = w[i];
        } else {
            wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
            w[i & 15] = wi;
        }
        uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        uint32_t ch = (e & f) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + sha_k(i) + wi;
        uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + mj;
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    st[0] += a; st[1] += b; st[2] += c; st[3] += d; st[4] += e; st[5] += f; st[6] += g; st[7] += h;
}

TPOW_HD uint32_t bswap32(uint32_t x) {
#if defined(__CUDA_ARCH__)
    return __byte_perm(x, 0u, 0x0123u);
#else
    return (x >> 24) | ((x >> 8) & 0xff00u) | ((x << 8) & 0xff0000u) | (x << 24);
#endif
}

// Seed as 8 big-endian words (word i = bytes 4i..4i+3 read big-endian).
struct SeedWords { uint32_t w[8]; };

inline SeedWords seed_words(const uint8_t seed[32]) {
    SeedWords s;
    for (int i = 0; i < 8; ++i)
        s.w[i] = (uint32_t(seed[4 * i]) << 24) | (uint32_t(seed[4 * i + 1]) << 16) |
                 (uint32_t(seed[4 * i + 2]) << 8) | uint32_t(seed[4 * i + 3]);
    return s;
}

// Extended 11-round SHA-256 midstate for PRG blocks:
// m[0..10] = "tpow/v1P" || seed || le32(stream) and m[13..15] = {0x80000000, 0, 416}
// are invariant across all ctr values, allowing us to prefold invariant schedule terms
// through round 32 and eliminate dead w[0..9] copies plus 15 s0/s1 evaluations per block.
// (w[11] is retained so host amx.cpp compiles unchanged.)
struct PrgMidstate {
    uint32_t w[11];
    uint32_t w16;
    uint32_t w17;
    uint32_t c18, c19, c20, c21, c22, c23, c24, c25, c31, c32;
    uint32_t act[8];
};

TPOW_HD PrgMidstate make_prg_midstate(const SeedWords& s, uint32_t stream) {
    PrgMidstate mid;
    mid.w[0] = 0x74706f77u;  // "tpow"
    mid.w[1] = 0x2f763150u;  // "/v1P"
    for (int i = 0; i < 8; ++i) mid.w[2 + i] = s.w[i];
    mid.w[10] = bswap32(stream);

    mid.w16 = mid.w[0] + sha_s0(mid.w[1]) + mid.w[9];
    mid.w17 = mid.w[1] + sha_s0(mid.w[2]) + mid.w[10] + sha_s1(416u);

    mid.c18 = mid.w[2] + sha_s0(mid.w[3]) + sha_s1(mid.w16);
    mid.c19 = mid.w[3] + sha_s0(mid.w[4]) + sha_s1(mid.w17);
    mid.c20 = mid.w[4] + sha_s0(mid.w[5]) + 0x80000000u;
    mid.c21 = mid.w[5] + sha_s0(mid.w[6]);
    mid.c22 = mid.w[6] + sha_s0(mid.w[7]) + 416u;
    mid.c23 = mid.w[7] + sha_s0(mid.w[8]) + mid.w16;
    mid.c24 = mid.w[8] + sha_s0(mid.w[9]) + mid.w17;
    mid.c25 = mid.w[9] + sha_s0(mid.w[10]);
    mid.c31 = 416u + sha_s0(mid.w16);
    mid.c32 = mid.w16 + sha_s0(mid.w17);

    uint32_t a = 0x6a09e667u, b = 0xbb67ae85u, c = 0x3c6ef372u, d = 0xa54ff53au;
    uint32_t e = 0x510e527fu, f = 0x9b05688cu, g = 0x1f83d9abu, h = 0x5be0cd19u;
    for (int i = 0; i < 11; ++i) {
        uint32_t wi = mid.w[i];
        uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        uint32_t ch = (e & f) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + sha_k(i) + wi;
        uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + mj;
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    mid.act[0] = a; mid.act[1] = b; mid.act[2] = c; mid.act[3] = d;
    mid.act[4] = e; mid.act[5] = f; mid.act[6] = g; mid.act[7] = h;
    return mid;
}

TPOW_HD void prg_block_mid(const PrgMidstate& mid, uint64_t ctr, uint32_t out[8]) {
    uint32_t w[16];
    const uint32_t w11 = bswap32(static_cast<uint32_t>(ctr));
    const uint32_t w12 = bswap32(static_cast<uint32_t>(ctr >> 32));

    uint32_t a = mid.act[0], b = mid.act[1], c = mid.act[2], d = mid.act[3];
    uint32_t e = mid.act[4], f = mid.act[5], g = mid.act[6], h = mid.act[7];
TPOW_UNROLL
    for (int i = 11; i < 64; ++i) {
        uint32_t wi;
        if (i == 11)      { wi = w11; }
        else if (i == 12) { wi = w12; }
        else if (i == 13) { wi = 0x80000000u; }
        else if (i == 14) { wi = 0u; }
        else if (i == 15) { wi = 416u; }
        else if (i == 16) { wi = mid.w16; w[0] = wi; }
        else if (i == 17) { wi = mid.w17; w[1] = wi; }
        else if (i == 18) { wi = mid.c18 + w11; w[2] = wi; }
        else if (i == 19) { wi = mid.c19 + w12; w[3] = wi; }
        else if (i == 20) { wi = mid.c20 + sha_s1(w[2]); w[4] = wi; }
        else if (i == 21) { wi = mid.c21 + sha_s1(w[3]); w[5] = wi; }
        else if (i == 22) { wi = mid.c22 + sha_s1(w[4]); w[6] = wi; }
        else if (i == 23) { wi = mid.c23 + sha_s1(w[5]); w[7] = wi; }
        else if (i == 24) { wi = mid.c24 + sha_s1(w[6]); w[8] = wi; }
        else if (i == 25) { wi = mid.c25 + w[2] + sha_s1(w[7]); w[9] = wi; }
        else if (i == 26) { wi = mid.w[10] + sha_s0(w11) + w[3] + sha_s1(w[8]); w[10] = wi; }
        else if (i == 27) { wi = w11 + sha_s0(w12) + w[4] + sha_s1(w[9]); w[11] = wi; }
        else if (i == 28) { wi = w12 + 0x11002000u + w[5] + sha_s1(w[10]); w[12] = wi; }
        else if (i == 29) { wi = 0x80000000u + w[6] + sha_s1(w[11]); w[13] = wi; }
        else if (i == 30) { wi = 0x40680037u + w[7] + sha_s1(w[12]); w[14] = wi; }
        else if (i == 31) { wi = mid.c31 + w[8] + sha_s1(w[13]); w[15] = wi; }
        else if (i == 32) { wi = mid.c32 + w[9] + sha_s1(w[14]); w[0] = wi; }
        else {
            wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
            w[i & 15] = wi;
        }
        uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        uint32_t ch = (e & f) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + sha_k(i) + wi;
        uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + mj;
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    out[0] = 0x6a09e667u + a; out[1] = 0xbb67ae85u + b;
    out[2] = 0x3c6ef372u + c; out[3] = 0xa54ff53au + d;
    out[4] = 0x510e527fu + e; out[5] = 0x9b05688cu + f;
    out[6] = 0x1f83d9abu + g; out[7] = 0x5be0cd19u + h;
}

// PRG block = SHA-256("tpow/v1P" || seed || le32(stream) || le64(ctr)), single compression.
// Output as 8 state words; byte j of the block is byte (j&3) of word j>>2, big-endian.
TPOW_HD void prg_block(const SeedWords& s, uint32_t stream, uint64_t ctr, uint32_t out[8]) {
    PrgMidstate mid = make_prg_midstate(s, stream);
    prg_block_mid(mid, ctr, out);
}

// Byte-oriented streaming SHA-256 (used for unit digests).
struct Sha256 {
    uint32_t st[8];
    uint32_t buf[16];
    uint32_t nbuf;   // bytes in buf
    uint64_t total;  // bytes absorbed

    TPOW_HD void init() { sha256_iv(st); nbuf = 0; total = 0; }

    TPOW_HD void put(uint8_t byte) {
        uint32_t wi = nbuf >> 2, sh = 24 - 8 * (nbuf & 3);
        if ((nbuf & 3) == 0) buf[wi] = 0;
        buf[wi] |= uint32_t(byte) << sh;
        ++nbuf;
        ++total;
        if (nbuf == 64) { sha256_compress(st, buf); nbuf = 0; }
    }

    TPOW_HD void update(const uint8_t* p, uint32_t n) { for (uint32_t i = 0; i < n; ++i) put(p[i]); }

    TPOW_HD void final(uint8_t out[32]) {
        uint64_t bits = total * 8;
        put(0x80);
        while (nbuf != 56) put(0);
        for (int i = 7; i >= 0; --i) put(static_cast<uint8_t>(bits >> (8 * i)));
        for (int i = 0; i < 8; ++i) {
            out[4 * i] = uint8_t(st[i] >> 24); out[4 * i + 1] = uint8_t(st[i] >> 16);
            out[4 * i + 2] = uint8_t(st[i] >> 8); out[4 * i + 3] = uint8_t(st[i]);
        }
    }
};

// Extended 10-round SHA-256 midstate for Block 0 of unit_digest_512:
// m[0..9] = "tpow/v1D" || seed are invariant across all units for a given seed,
// allowing c16..c24 = w[k] + s0(w[k+1]) (k = 0..8) to be precomputed once per seed.
struct DigestMidstate {
    uint32_t w[10];
    uint32_t c16[9];
    uint32_t act[8];
};

TPOW_HD DigestMidstate make_digest_midstate(const SeedWords& sw) {
    DigestMidstate mid;
    mid.w[0] = 0x74706f77u;  // "tpow"
    mid.w[1] = 0x2f763144u;  // "/v1D"
    for (int i = 0; i < 8; ++i) mid.w[2 + i] = sw.w[i];
    for (int k = 0; k < 9; ++k) mid.c16[k] = mid.w[k] + sha_s0(mid.w[k + 1]);

    uint32_t a = 0x6a09e667u, b = 0xbb67ae85u, c = 0x3c6ef372u, d = 0xa54ff53au;
    uint32_t e = 0x510e527fu, f = 0x9b05688cu, g = 0x1f83d9abu, h = 0x5be0cd19u;
    for (int i = 0; i < 10; ++i) {
        uint32_t wi = mid.w[i];
        uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        uint32_t ch = (e & f) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + sha_k(i) + wi;
        uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + mj;
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    mid.act[0] = a; mid.act[1] = b; mid.act[2] = c; mid.act[3] = d;
    mid.act[4] = e; mid.act[5] = f; mid.act[6] = g; mid.act[7] = h;
    return mid;
}

// Vectorized message loads + unified L1I-resident Block 1..8 loop.
TPOW_HD void unit_digest_512_mid(const DigestMidstate& mid, uint64_t unit, const uint32_t* y32, uint8_t out[16]) {
    uint32_t st[8];
#if defined(__CUDA_ARCH__)
    const bool aligned16 = (reinterpret_cast<uintptr_t>(y32) & 15u) == 0u;
#endif
    {
        uint32_t w[16];
        w[9]  = mid.w[9];
        w[10] = bswap32(static_cast<uint32_t>(unit));
        w[11] = bswap32(static_cast<uint32_t>(unit >> 32));
#if defined(__CUDA_ARCH__)
        if (aligned16) {
            uint4 v0 = reinterpret_cast<const uint4*>(y32)[0];
            w[12] = bswap32(v0.x);
            w[13] = bswap32(v0.y);
            w[14] = bswap32(v0.z);
            w[15] = bswap32(v0.w);
        } else
#endif
        {
            w[12] = bswap32(y32[0]);
            w[13] = bswap32(y32[1]);
            w[14] = bswap32(y32[2]);
            w[15] = bswap32(y32[3]);
        }

        uint32_t a = mid.act[0], b = mid.act[1], c = mid.act[2], d = mid.act[3];
        uint32_t e = mid.act[4], f = mid.act[5], g = mid.act[6], h = mid.act[7];
TPOW_UNROLL
        for (int i = 10; i < 64; ++i) {
            uint32_t wi;
            if (i < 16) {
                wi = w[i];
            } else if (i < 25) {
                wi = mid.c16[i - 16] + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
                w[i & 15] = wi;
            } else {
                wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
                w[i & 15] = wi;
            }
            uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
            uint32_t ch = (e & f) ^ (~e & g);
            uint32_t t1 = h + S1 + ch + sha_k(i) + wi;
            uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
            uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + mj;
            h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
        }
        st[0] = 0x6a09e667u + a; st[1] = 0xbb67ae85u + b;
        st[2] = 0x3c6ef372u + c; st[3] = 0xa54ff53au + d;
        st[4] = 0x510e527fu + e; st[5] = 0x9b05688cu + f;
        st[6] = 0x1f83d9abu + g; st[7] = 0x5be0cd19u + h;
    }

    uint32_t m[16];
#if defined(__CUDA_ARCH__)
    #pragma unroll 1
#endif
    for (int blk = 0; blk < 8; ++blk) {
        const uint32_t* p = y32 + 4 + blk * 16;
#if defined(__CUDA_ARCH__)
        if (aligned16) {
            const uint4* pv = reinterpret_cast<const uint4*>(p);
TPOW_UNROLL
            for (int q = 0; q < 3; ++q) {
                uint4 v = pv[q];
                m[4 * q + 0] = bswap32(v.x);
                m[4 * q + 1] = bswap32(v.y);
                m[4 * q + 2] = bswap32(v.z);
                m[4 * q + 3] = bswap32(v.w);
            }
            if (blk < 7) {
                uint4 v = pv[3];
                m[12] = bswap32(v.x);
                m[13] = bswap32(v.y);
                m[14] = bswap32(v.z);
                m[15] = bswap32(v.w);
            } else {
                m[12] = 0x80000000u;
                m[13] = 0u;
                m[14] = 0u;
                m[15] = 560u * 8u;
            }
        } else
#endif
        {
TPOW_UNROLL
            for (int i = 0; i < 12; ++i) m[i] = bswap32(p[i]);
            if (blk < 7) {
TPOW_UNROLL
                for (int i = 12; i < 16; ++i) m[i] = bswap32(p[i]);
            } else {
                m[12] = 0x80000000u;
                m[13] = 0u;
                m[14] = 0u;
                m[15] = 560u * 8u;
            }
        }
        sha256_compress(st, m);
    }

    for (int i = 0; i < 4; ++i) {
        out[4 * i]     = uint8_t(st[i] >> 24);
        out[4 * i + 1] = uint8_t(st[i] >> 16);
        out[4 * i + 2] = uint8_t(st[i] >> 8);
        out[4 * i + 3] = uint8_t(st[i]);
    }
}

// Pre-swapped Big-Endian (BE128) unit digest: y32_be[0..127] are already stored in big-endian SHA-256 word
// order in 16B-aligned SMEM (via `off ^ 1u` + `__byte_perm(..., 0x0037)` in Phase 1), eliminating 128 bswap32
// PRMT instructions per unit (-536.9M PRMTs/trial) while `#pragma unroll 1` across the 8 compression blocks keeps
// head_digest_graph_kernel L1I-resident (~2,950 insns = 46 KiB vs 197 KiB unrolled) and 76 KiB dynamic SMEM caps at 2 CTAs/SM.
TPOW_HD void unit_digest_512_be128_mid(const DigestMidstate& mid, uint64_t unit, const uint32_t* y32_be, uint8_t out[16]) {
    uint32_t st[8];
#if defined(__CUDA_ARCH__)
    const bool aligned16 = (reinterpret_cast<uintptr_t>(y32_be) & 15u) == 0u;
#endif
    {
        uint32_t w[16];
        w[9]  = mid.w[9];
        w[10] = bswap32(static_cast<uint32_t>(unit));
        w[11] = bswap32(static_cast<uint32_t>(unit >> 32));
#if defined(__CUDA_ARCH__)
        if (aligned16) {
            uint4 v0 = reinterpret_cast<const uint4*>(y32_be)[0];
            w[12] = v0.x;
            w[13] = v0.y;
            w[14] = v0.z;
            w[15] = v0.w;
        } else
#endif
        {
            w[12] = y32_be[0];
            w[13] = y32_be[1];
            w[14] = y32_be[2];
            w[15] = y32_be[3];
        }

        uint32_t a = mid.act[0], b = mid.act[1], c = mid.act[2], d = mid.act[3];
        uint32_t e = mid.act[4], f = mid.act[5], g = mid.act[6], h = mid.act[7];
TPOW_UNROLL
        for (int i = 10; i < 64; ++i) {
            uint32_t wi;
            if (i < 16) {
                wi = w[i];
            } else if (i < 25) {
                wi = mid.c16[i - 16] + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
                w[i & 15] = wi;
            } else {
                wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
                w[i & 15] = wi;
            }
            uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
            uint32_t ch = (e & f) ^ (~e & g);
            uint32_t t1 = h + S1 + ch + sha_k(i) + wi;
            uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
            uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + mj;
            h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
        }
        st[0] = 0x6a09e667u + a; st[1] = 0xbb67ae85u + b;
        st[2] = 0x3c6ef372u + c; st[3] = 0xa54ff53au + d;
        st[4] = 0x510e527fu + e; st[5] = 0x9b05688cu + f;
        st[6] = 0x1f83d9abu + g; st[7] = 0x5be0cd19u + h;
    }

    uint32_t m[16];
#if defined(__CUDA_ARCH__)
    #pragma unroll 1
#endif
    for (int blk = 0; blk < 8; ++blk) {
        const uint32_t* p = y32_be + 4 + blk * 16;
#if defined(__CUDA_ARCH__)
        if (aligned16) {
            const uint4* pv = reinterpret_cast<const uint4*>(p);
TPOW_UNROLL
            for (int q = 0; q < 3; ++q) {
                uint4 v = pv[q];
                m[4 * q + 0] = v.x;
                m[4 * q + 1] = v.y;
                m[4 * q + 2] = v.z;
                m[4 * q + 3] = v.w;
            }
            if (blk < 7) {
                uint4 v = pv[3];
                m[12] = v.x;
                m[13] = v.y;
                m[14] = v.z;
                m[15] = v.w;
            } else {
                m[12] = 0x80000000u;
                m[13] = 0u;
                m[14] = 0u;
                m[15] = 560u * 8u;
            }
        } else
#endif
        {
TPOW_UNROLL
            for (int i = 0; i < 12; ++i) m[i] = p[i];
            if (blk < 7) {
TPOW_UNROLL
                for (int i = 12; i < 16; ++i) m[i] = p[i];
            } else {
                m[12] = 0x80000000u;
                m[13] = 0u;
                m[14] = 0u;
                m[15] = 560u * 8u;
            }
        }
        sha256_compress(st, m);
    }

    for (int i = 0; i < 4; ++i) {
        out[4 * i]     = uint8_t(st[i] >> 24);
        out[4 * i + 1] = uint8_t(st[i] >> 16);
        out[4 * i + 2] = uint8_t(st[i] >> 8);
        out[4 * i + 3] = uint8_t(st[i]);
    }
}

// Fast word-aligned SHA-256 unit digest for standard tpow-v1 (y_bytes == 512, 4-byte aligned).
// Message = "tpow/v1D"(8) || seed(32) || le64(unit)(8) || y(512) = 560 bytes -> exactly 9 blocks.
TPOW_HD void unit_digest_512(const SeedWords& sw, uint64_t unit, const uint32_t* y32, uint8_t out[16]) {
    DigestMidstate mid = make_digest_midstate(sw);
    unit_digest_512_mid(mid, unit, y32, out);
}

// D_u = SHA-256("tpow/v1D" || seed || le64(u) || y_rows)[0..16]
TPOW_HD void unit_digest(const uint8_t seed[32], uint64_t unit, const int8_t* y, uint32_t y_bytes, uint8_t out[16]) {
    if (y_bytes == 512u && (reinterpret_cast<uintptr_t>(y) & 3u) == 0u) {
        SeedWords sw;
        for (int i = 0; i < 8; ++i)
            sw.w[i] = (uint32_t(seed[4 * i]) << 24) | (uint32_t(seed[4 * i + 1]) << 16) |
                      (uint32_t(seed[4 * i + 2]) << 8) | uint32_t(seed[4 * i + 3]);
        unit_digest_512(sw, unit, reinterpret_cast<const uint32_t*>(y), out);
        return;
    }
    Sha256 h;
    h.init();
    const uint8_t prefix[8] = {'t', 'p', 'o', 'w', '/', 'v', '1', 'D'};
    h.update(prefix, 8);
    h.update(seed, 32);
    for (int i = 0; i < 8; ++i) h.put(static_cast<uint8_t>(unit >> (8 * i)));
    h.update(reinterpret_cast<const uint8_t*>(y), y_bytes);
    uint8_t full[32];
    h.final(full);
    for (int i = 0; i < 16; ++i) out[i] = full[i];
}

struct GemmArgs {
    int m, n, k, lda, ldb, ldc;
    bool transa, transb;
};

TPOW_HD GemmArgs layer_gemm_args(int out, int in, int rows) {
    GemmArgs g;
    g.m = out; g.n = rows; g.k = in;
    g.lda = in; g.ldb = in; g.ldc = out;
    g.transa = true; g.transb = false;
    return g;
}

}  // namespace tpow
