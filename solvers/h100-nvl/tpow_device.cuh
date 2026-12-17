// TPoW-v1 building blocks usable on both host and device (EDITABLE — V7 lab).
//
// Optimized bit-exact primitives mirroring SPEC.md:
//   * Hardware PTX intrinsics on CUDA (lop3.b32, __funnelshift_r, __byte_perm)
//   * Precomputed 11-round PRG midstate + invariant schedule words w[16], w[17]
//   * Precomputed 10-round Digest midstate + unrolled word-aligned 512B unit_digest
//     (eliminates byte-by-byte absorption and local-memory buffer spills)
//   * 100% compatible with tools/cuda-host-test/host_test.cu on host CPU.
#pragma once
#include <stdint.h>
#include <string.h>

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

#if defined(__CUDACC__)
__constant__ uint32_t k_sha256_dev[64] = TPOW_SHA256_K;
#endif
static constexpr uint32_t k_sha256_host[64] = TPOW_SHA256_K;

TPOW_HD uint32_t sha_k(int i) {
#if defined(__CUDA_ARCH__)
    return k_sha256_dev[i];
#else
    return k_sha256_host[i];
#endif
}

TPOW_HD uint32_t rotr(uint32_t x, int n) {
#if defined(__CUDA_ARCH__)
    return __funnelshift_r(x, x, n);
#else
    return (x >> n) | (x << (32 - n));
#endif
}

TPOW_HD uint32_t bswap32(uint32_t x) {
#if defined(__CUDA_ARCH__)
    return __byte_perm(x, 0, 0x0123);
#else
    return (x >> 24) | ((x >> 8) & 0xff00u) | ((x << 8) & 0xff0000u) | (x << 24);
#endif
}

TPOW_HD uint32_t sha_ch(uint32_t e, uint32_t f, uint32_t g) {
#if defined(__CUDA_ARCH__)
    uint32_t r;
    asm("lop3.b32 %0, %1, %2, %3, 0xCA;" : "=r"(r) : "r"(e), "r"(f), "r"(g));
    return r;
#else
    return (e & f) ^ (~e & g);
#endif
}

TPOW_HD uint32_t sha_mj(uint32_t a, uint32_t b, uint32_t c) {
#if defined(__CUDA_ARCH__)
    uint32_t r;
    asm("lop3.b32 %0, %1, %2, %3, 0xE8;" : "=r"(r) : "r"(a), "r"(b), "r"(c));
    return r;
#else
    return (a & b) ^ (a & c) ^ (b & c);
#endif
}

TPOW_HD uint32_t sha_xor3(uint32_t x, uint32_t y, uint32_t z) {
#if defined(__CUDA_ARCH__)
    uint32_t r;
    asm("lop3.b32 %0, %1, %2, %3, 0x96;" : "=r"(r) : "r"(x), "r"(y), "r"(z));
    return r;
#else
    return x ^ y ^ z;
#endif
}

TPOW_HD uint32_t sha_S0(uint32_t a) { return sha_xor3(rotr(a, 2), rotr(a, 13), rotr(a, 22)); }
TPOW_HD uint32_t sha_S1(uint32_t e) { return sha_xor3(rotr(e, 6), rotr(e, 11), rotr(e, 25)); }
TPOW_HD uint32_t sha_s0(uint32_t x) { return sha_xor3(rotr(x, 7), rotr(x, 18), x >> 3); }
TPOW_HD uint32_t sha_s1(uint32_t x) { return sha_xor3(rotr(x, 17), rotr(x, 19), x >> 10); }

TPOW_HD void sha256_iv(uint32_t st[8]) {
    st[0] = 0x6a09e667u; st[1] = 0xbb67ae85u; st[2] = 0x3c6ef372u; st[3] = 0xa54ff53au;
    st[4] = 0x510e527fu; st[5] = 0x9b05688cu; st[6] = 0x1f83d9abu; st[7] = 0x5be0cd19u;
}

TPOW_HD void sha256_round(uint32_t& a, uint32_t& b, uint32_t& c, uint32_t& d,
                          uint32_t& e, uint32_t& f, uint32_t& g, uint32_t& h,
                          uint32_t ki, uint32_t wi) {
    uint32_t t1 = h + sha_S1(e) + sha_ch(e, f, g) + ki + wi;
    uint32_t t2 = sha_S0(a) + sha_mj(a, b, c);
    h = g; g = f; f = e; e = d + t1;
    d = c; c = b; b = a; a = t1 + t2;
}

// One SHA-256 compression on 16 big-endian message words.
TPOW_HD void sha256_compress(uint32_t st[8], const uint32_t msg[16]) {
    uint32_t w[16];
TPOW_UNROLL
    for (int i = 0; i < 16; ++i) w[i] = msg[i];
    uint32_t a = st[0], b = st[1], c = st[2], d = st[3], e = st[4], f = st[5], g = st[6], h = st[7];
TPOW_UNROLL
    for (int i = 0; i < 16; ++i) {
        sha256_round(a, b, c, d, e, f, g, h, sha_k(i), w[i]);
    }
TPOW_UNROLL
    for (int i = 16; i < 64; ++i) {
        uint32_t wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
        w[i & 15] = wi;
        sha256_round(a, b, c, d, e, f, g, h, sha_k(i), wi);
    }
    st[0] += a; st[1] += b; st[2] += c; st[3] += d; st[4] += e; st[5] += f; st[6] += g; st[7] += h;
}

TPOW_HD uint32_t load_be32(const uint8_t* p) {
#if defined(__CUDA_ARCH__)
    if ((reinterpret_cast<uintptr_t>(p) & 3u) == 0u) {
        return bswap32(*reinterpret_cast<const uint32_t*>(p));
    }
#endif
    return (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16) | (uint32_t(p[2]) << 8) | uint32_t(p[3]);
}

// Seed as 8 big-endian words (word i = bytes 4i..4i+3 read big-endian).
struct SeedWords { uint32_t w[8]; };

inline SeedWords seed_words(const uint8_t seed[32]) {
    SeedWords s;
    for (int i = 0; i < 8; ++i) s.w[i] = load_be32(seed + 4 * i);
    return s;
}

// Precomputed 11-round SHA-256 midstate for PRG(seed, stream, ctr), plus invariant w[16], w[17].
struct PrgMidstate {
    uint32_t st[8];     // (a..h) immediately after round 10
    uint32_t w[11];     // m[0..10]
    uint32_t w16;       // w[0] + s0(w[1]) + w[9] + s1(0)
    uint32_t w17;       // w[1] + s0(w[2]) + w[10] + s1(52*8)
};

TPOW_HD PrgMidstate make_prg_midstate(const SeedWords& s, uint32_t stream) {
    PrgMidstate mid;
    mid.w[0] = 0x74706f77u;  // "tpow"
    mid.w[1] = 0x2f763150u;  // "/v1P"
TPOW_UNROLL
    for (int i = 0; i < 8; ++i) mid.w[2 + i] = s.w[i];
    mid.w[10] = bswap32(stream);
    mid.w16 = mid.w[0] + sha_s0(mid.w[1]) + mid.w[9];
    mid.w17 = mid.w[1] + sha_s0(mid.w[2]) + mid.w[10] + sha_s1(52u * 8u);

    uint32_t iv[8];
    sha256_iv(iv);
    uint32_t a = iv[0], b = iv[1], c = iv[2], d = iv[3], e = iv[4], f = iv[5], g = iv[6], h = iv[7];
TPOW_UNROLL
    for (int i = 0; i < 11; ++i) {
        sha256_round(a, b, c, d, e, f, g, h, sha_k(i), mid.w[i]);
    }
    mid.st[0] = a; mid.st[1] = b; mid.st[2] = c; mid.st[3] = d;
    mid.st[4] = e; mid.st[5] = f; mid.st[6] = g; mid.st[7] = h;
    return mid;
}

// Fast PRG block resuming directly at round 11 from PrgMidstate.
TPOW_HD void prg_block_mid(const PrgMidstate& mid, uint64_t ctr, uint32_t out[8]) {
    uint32_t w[16];
TPOW_UNROLL
    for (int i = 0; i < 11; ++i) w[i] = mid.w[i];
    w[11] = bswap32(static_cast<uint32_t>(ctr));
    w[12] = bswap32(static_cast<uint32_t>(ctr >> 32));
    w[13] = 0x80000000u;
    w[14] = 0u;
    w[15] = 52u * 8u;

    uint32_t a = mid.st[0], b = mid.st[1], c = mid.st[2], d = mid.st[3];
    uint32_t e = mid.st[4], f = mid.st[5], g = mid.st[6], h = mid.st[7];
TPOW_UNROLL
    for (int i = 11; i < 16; ++i) {
        sha256_round(a, b, c, d, e, f, g, h, sha_k(i), w[i]);
    }
    w[0] = mid.w16;
    sha256_round(a, b, c, d, e, f, g, h, sha_k(16), w[0]);
    w[1] = mid.w17;
    sha256_round(a, b, c, d, e, f, g, h, sha_k(17), w[1]);
TPOW_UNROLL
    for (int i = 18; i < 64; ++i) {
        uint32_t wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
        w[i & 15] = wi;
        sha256_round(a, b, c, d, e, f, g, h, sha_k(i), wi);
    }
    out[0] = 0x6a09e667u + a; out[1] = 0xbb67ae85u + b; out[2] = 0x3c6ef372u + c; out[3] = 0xa54ff53au + d;
    out[4] = 0x510e527fu + e; out[5] = 0x9b05688cu + f; out[6] = 0x1f83d9abu + g; out[7] = 0x5be0cd19u + h;
}

// PRG block = SHA-256("tpow/v1P" || seed || le32(stream) || le64(ctr)), single compression.
TPOW_HD void prg_block(const SeedWords& s, uint32_t stream, uint64_t ctr, uint32_t out[8]) {
    PrgMidstate mid = make_prg_midstate(s, stream);
    prg_block_mid(mid, ctr, out);
}

// Precomputed 10-round SHA-256 midstate for Block 0 of unit_digest("tpow/v1D" || seed || ...).
struct DigestMidstate {
    uint32_t st[8];     // (a..h) immediately after round 9
    uint32_t w[10];     // m[0..9] = "tpow/v1D" || seed
};

TPOW_HD DigestMidstate make_digest_midstate(const SeedWords& s) {
    DigestMidstate mid;
    mid.w[0] = 0x74706f77u;  // "tpow"
    mid.w[1] = 0x2f763144u;  // "/v1D"
TPOW_UNROLL
    for (int i = 0; i < 8; ++i) mid.w[2 + i] = s.w[i];
    uint32_t iv[8];
    sha256_iv(iv);
    uint32_t a = iv[0], b = iv[1], c = iv[2], d = iv[3], e = iv[4], f = iv[5], g = iv[6], h = iv[7];
TPOW_UNROLL
    for (int i = 0; i < 10; ++i) {
        sha256_round(a, b, c, d, e, f, g, h, sha_k(i), mid.w[i]);
    }
    mid.st[0] = a; mid.st[1] = b; mid.st[2] = c; mid.st[3] = d;
    mid.st[4] = e; mid.st[5] = f; mid.st[6] = g; mid.st[7] = h;
    return mid;
}

// Fast register-resident 9-block SHA-256 for tpow-v1 unit digest (y_bytes == 512, total 560 bytes).
TPOW_HD void unit_digest_512_mid(const DigestMidstate& mid, uint64_t unit, const uint8_t* y, uint8_t out[16]) {
    uint32_t st[8];
    // Block 0: resume from round 10
    {
        uint32_t w[16];
TPOW_UNROLL
        for (int i = 0; i < 10; ++i) w[i] = mid.w[i];
        w[10] = bswap32(static_cast<uint32_t>(unit));
        w[11] = bswap32(static_cast<uint32_t>(unit >> 32));
        w[12] = load_be32(y + 0);
        w[13] = load_be32(y + 4);
        w[14] = load_be32(y + 8);
        w[15] = load_be32(y + 12);

        uint32_t a = mid.st[0], b = mid.st[1], c = mid.st[2], d = mid.st[3];
        uint32_t e = mid.st[4], f = mid.st[5], g = mid.st[6], h = mid.st[7];
TPOW_UNROLL
        for (int i = 10; i < 16; ++i) {
            sha256_round(a, b, c, d, e, f, g, h, sha_k(i), w[i]);
        }
TPOW_UNROLL
        for (int i = 16; i < 64; ++i) {
            uint32_t wi = w[i & 15] + sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + sha_s1(w[(i - 2) & 15]);
            w[i & 15] = wi;
            sha256_round(a, b, c, d, e, f, g, h, sha_k(i), wi);
        }
        st[0] = 0x6a09e667u + a; st[1] = 0xbb67ae85u + b; st[2] = 0x3c6ef372u + c; st[3] = 0xa54ff53au + d;
        st[4] = 0x510e527fu + e; st[5] = 0x9b05688cu + f; st[6] = 0x1f83d9abu + g; st[7] = 0x5be0cd19u + h;
    }

    // Blocks 1..7: y[16..463] (7 full 64-byte blocks)
    for (int blk = 0; blk < 7; ++blk) {
        uint32_t m[16];
        const uint8_t* p = y + 16 + blk * 64;
TPOW_UNROLL
        for (int j = 0; j < 16; ++j) m[j] = load_be32(p + 4 * j);
        sha256_compress(st, m);
    }

    // Block 8: y[464..511] (48 bytes) + padding + bit length (560 * 8 = 4480)
    {
        uint32_t m[16];
        const uint8_t* p = y + 464;
TPOW_UNROLL
        for (int j = 0; j < 12; ++j) m[j] = load_be32(p + 4 * j);
        m[12] = 0x80000000u;
        m[13] = 0u;
        m[14] = 0u;
        m[15] = 560u * 8u;
        sha256_compress(st, m);
    }

    // Emit first 16 bytes (st[0..3] in big-endian byte order)
TPOW_UNROLL
    for (int i = 0; i < 4; ++i) {
        out[4 * i + 0] = uint8_t(st[i] >> 24);
        out[4 * i + 1] = uint8_t(st[i] >> 16);
        out[4 * i + 2] = uint8_t(st[i] >> 8);
        out[4 * i + 3] = uint8_t(st[i]);
    }
}

// Byte-oriented streaming SHA-256 (general fallback for non-512B test shapes).
struct Sha256 {
    uint32_t st[8];
    uint32_t buf[16];
    uint32_t nbuf;
    uint64_t total;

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

// D_u = SHA-256("tpow/v1D" || seed || le64(u) || y_rows)[0..16]
TPOW_HD void unit_digest(const uint8_t seed[32], uint64_t unit, const int8_t* y, uint32_t y_bytes,
                         uint8_t out[16]) {
    if (y_bytes == 512u) {
        SeedWords sw;
        for (int i = 0; i < 8; ++i) sw.w[i] = load_be32(seed + 4 * i);
        DigestMidstate mid = make_digest_midstate(sw);
        unit_digest_512_mid(mid, unit, reinterpret_cast<const uint8_t*>(y), out);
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
