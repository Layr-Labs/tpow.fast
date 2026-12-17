// Per-unit digest for m * h = 512 head-output bytes per unit (EDITABLE).
//
// D_u = SHA-256("tpow/v1D" || seed || le64(u) || y_u)[0 .. 16), y_u = the unit's 512 head-output bytes.
// The message is 48 + 512 = 560 bytes, so it is 9 compression blocks; the 48-byte prefix puts y_u on a
// 4-byte boundary of the message, so every message word is one byte-swapped 32-bit word of y_u:
//   block 0: "tpow" "/v1D" seed[8 words] le64(u)[2 words] y_u[0 .. 16)
//   blocks 1 .. 7: y_u[16 + 64 (b - 1) .. + 64)
//   block 8: y_u[464 .. 512), 0x80, zeros, bit length 4,480
// One thread per unit, 16-byte loads, words in registers (tpow::unit_digest builds the same message one
// byte at a time through a buffer in local memory). digest512_strided_kernel is the same per-unit code in a
// grid-stride loop, for a grid of a few 768-thread blocks (one per SM).
#pragma once
#include <stdint.h>
#include "tpow_device.cuh"

namespace tpow_digest {

constexpr uint32_t kUnitBytes = 512;
constexpr int kThreads = 64;
constexpr int kStridedThreads = 768;

// Digest of unit u from its 512 head-output bytes yu (16-byte aligned) into out16 (16-byte aligned).
// Block 0 starts from the per-seed 10-round midstate (tpow::make_digest_midstate, computed once on the host): its
// first ten message words ("tpow/v1D" || seed) are the same for every unit, so rounds 0 .. 9 are not recomputed.
__device__ __forceinline__ void digest512_unit(const tpow::DigestMidstate& dm, uint64_t u,
                                               const int8_t* __restrict__ yu, uint8_t* __restrict__ out16) {
    const uint4* yv = reinterpret_cast<const uint4*>(yu);
    uint32_t st[8], m[16];
    uint4 v = __ldg(yv);
    tpow::digest_block0_mid(dm, u, tpow::bswap32(v.x), tpow::bswap32(v.y), tpow::bswap32(v.z), tpow::bswap32(v.w), st);
#pragma unroll 1
    for (int b = 0; b < 7; ++b) {
#pragma unroll
        for (int q = 0; q < 4; ++q) {
            v = __ldg(yv + 1 + 4 * b + q);
            m[4 * q] = tpow::bswap32(v.x); m[4 * q + 1] = tpow::bswap32(v.y);
            m[4 * q + 2] = tpow::bswap32(v.z); m[4 * q + 3] = tpow::bswap32(v.w);
        }
        tpow::sha256_compress(st, m);
    }
#pragma unroll
    for (int q = 0; q < 3; ++q) {
        v = __ldg(yv + 29 + q);
        m[4 * q] = tpow::bswap32(v.x); m[4 * q + 1] = tpow::bswap32(v.y);
        m[4 * q + 2] = tpow::bswap32(v.z); m[4 * q + 3] = tpow::bswap32(v.w);
    }
    m[12] = 0x80000000u;
    m[13] = 0;
    m[14] = 0;
    m[15] = (48u + kUnitBytes) * 8u;
    tpow::sha256_compress(st, m);
    uint4 o;
    o.x = tpow::bswap32(st[0]); o.y = tpow::bswap32(st[1]); o.z = tpow::bswap32(st[2]); o.w = tpow::bswap32(st[3]);
    *reinterpret_cast<uint4*>(out16) = o;
}

__global__ void __launch_bounds__(kThreads)
digest512_kernel(tpow::DigestMidstate dm, uint64_t first_unit, uint32_t n_units, const int8_t* __restrict__ y,
                 uint8_t* __restrict__ out) {
    const uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n_units) return;
    digest512_unit(dm, first_unit + i, y + uint64_t(i) * kUnitBytes, out + 16ull * i);
}

__global__ void __launch_bounds__(kStridedThreads)
digest512_strided_kernel(tpow::DigestMidstate dm, uint64_t first_unit, uint32_t n_units, const int8_t* __restrict__ y,
                         uint8_t* __restrict__ out) {
    for (uint32_t i = blockIdx.x * blockDim.x + threadIdx.x; i < n_units; i += gridDim.x * blockDim.x)
        digest512_unit(dm, first_unit + i, y + uint64_t(i) * kUnitBytes, out + 16ull * i);
}

inline bool supported(uint32_t unit_bytes) { return unit_bytes == kUnitBytes; }

inline void launch(const tpow::SeedWords& sw, uint64_t first_unit, uint32_t n_units, const int8_t* y, uint8_t* out,
                   cudaStream_t stream) {
    const tpow::DigestMidstate dm = tpow::make_digest_midstate(sw);
    digest512_kernel<<<(n_units + kThreads - 1) / kThreads, kThreads, 0, stream>>>(dm, first_unit, n_units, y, out);
}

inline void launch_strided(const tpow::SeedWords& sw, uint64_t first_unit, uint32_t n_units, const int8_t* y,
                           uint8_t* out, int blocks, cudaStream_t stream) {
    const tpow::DigestMidstate dm = tpow::make_digest_midstate(sw);
    digest512_strided_kernel<<<blocks, kStridedThreads, 0, stream>>>(dm, first_unit, n_units, y, out);
}

}  // namespace tpow_digest
