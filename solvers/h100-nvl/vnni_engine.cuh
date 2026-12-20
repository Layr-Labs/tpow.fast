#pragma once
#include <stdint.h>
#include <string.h>
#include "tpow_device.cuh"

#if defined(__linux__) && defined(__x86_64__) && \
    ((defined(__GNUC__) && __GNUC__ >= 11) || (defined(__clang__) && __clang_major__ >= 15))
#include <immintrin.h>

namespace vnni {

#define VNNI_ISA __attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))
#define VNNI_NOINLINE __attribute__((noinline))

constexpr int kWidth = 4096;
constexpr int kL0Off = 0;
constexpr int kL1Off = 64 * kWidth;
constexpr int kL2Off = kL1Off + kWidth * kWidth;
constexpr int kL3Off = kL2Off + kWidth * kWidth;
constexpr int kL4Off = kL3Off + kWidth * kWidth;
constexpr int kL5Off = kL4Off + kWidth * kWidth;
constexpr size_t kTotalWeights = size_t(kL5Off) + size_t(32) * kWidth;
constexpr size_t kTotalBiases = 5 * kWidth + 32;

inline constexpr size_t layer_w_off(int l) {
    return l == 0 ? kL0Off : (kL1Off + size_t(l - 1) * kWidth * kWidth);
}
inline constexpr int layer_in(int l) { return l == 0 ? 64 : kWidth; }
inline constexpr int layer_out(int l) { return l == 5 ? 32 : kWidth; }

struct alignas(64) Model {
    int8_t w[kTotalWeights];
    uint32_t b[kTotalBiases]; // prefolded: (b_raw - 128 * rowsum(w)) * Q_MUL mod 2^32
};

// Zero-spill 6x64 INT8 VNNI (u8 x s8 -> s32) microkernel.
// a0: pointer to 6 rows of uint8_t (row stride = stride_a bytes, >= 64)
// b:  pointer to packed 64-col weight panel: [k_iters][4 x 64B], int8_t
// out: 6 x 64 int32_t (64-byte aligned)
VNNI_ISA VNNI_NOINLINE inline void kloop_6x64(
    const uint8_t* __restrict__ a0,
    intptr_t stride_a,
    const int8_t* __restrict__ b,
    intptr_t k_iters,
    int32_t* __restrict__ out) {
    const uint8_t* a3 = a0 + 3 * stride_a;
    intptr_t s1 = stride_a;
    intptr_t s2 = stride_a * 2;
    asm volatile(
        "vpxord %%zmm0,  %%zmm0,  %%zmm0\n\t"
        "vpxord %%zmm1,  %%zmm1,  %%zmm1\n\t"
        "vpxord %%zmm2,  %%zmm2,  %%zmm2\n\t"
        "vpxord %%zmm3,  %%zmm3,  %%zmm3\n\t"
        "vpxord %%zmm4,  %%zmm4,  %%zmm4\n\t"
        "vpxord %%zmm5,  %%zmm5,  %%zmm5\n\t"
        "vpxord %%zmm6,  %%zmm6,  %%zmm6\n\t"
        "vpxord %%zmm7,  %%zmm7,  %%zmm7\n\t"
        "vpxord %%zmm8,  %%zmm8,  %%zmm8\n\t"
        "vpxord %%zmm9,  %%zmm9,  %%zmm9\n\t"
        "vpxord %%zmm10, %%zmm10, %%zmm10\n\t"
        "vpxord %%zmm11, %%zmm11, %%zmm11\n\t"
        "vpxord %%zmm12, %%zmm12, %%zmm12\n\t"
        "vpxord %%zmm13, %%zmm13, %%zmm13\n\t"
        "vpxord %%zmm14, %%zmm14, %%zmm14\n\t"
        "vpxord %%zmm15, %%zmm15, %%zmm15\n\t"
        "vpxord %%zmm16, %%zmm16, %%zmm16\n\t"
        "vpxord %%zmm17, %%zmm17, %%zmm17\n\t"
        "vpxord %%zmm18, %%zmm18, %%zmm18\n\t"
        "vpxord %%zmm19, %%zmm19, %%zmm19\n\t"
        "vpxord %%zmm20, %%zmm20, %%zmm20\n\t"
        "vpxord %%zmm21, %%zmm21, %%zmm21\n\t"
        "vpxord %%zmm22, %%zmm22, %%zmm22\n\t"
        "vpxord %%zmm23, %%zmm23, %%zmm23\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa64    0(%[b]), %%zmm24\n\t"
        "vmovdqa64   64(%[b]), %%zmm25\n\t"
        "vmovdqa64  128(%[b]), %%zmm26\n\t"
        "vmovdqa64  192(%[b]), %%zmm27\n\t"
        "vpbroadcastd (%[a0]), %%zmm28\n\t"
        "vpbroadcastd (%[a0], %[s1], 1), %%zmm29\n\t"
        "vpbroadcastd (%[a0], %[s2], 1), %%zmm30\n\t"
        "vpbroadcastd (%[a3]), %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "vpdpbusd %%zmm26, %%zmm28, %%zmm2\n\t"
        "vpdpbusd %%zmm27, %%zmm28, %%zmm3\n\t"
        "vpbroadcastd (%[a3], %[s1], 1), %%zmm28\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm5\n\t"
        "vpdpbusd %%zmm26, %%zmm29, %%zmm6\n\t"
        "vpdpbusd %%zmm27, %%zmm29, %%zmm7\n\t"
        "vpbroadcastd (%[a3], %[s2], 1), %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm8\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm9\n\t"
        "vpdpbusd %%zmm26, %%zmm30, %%zmm10\n\t"
        "vpdpbusd %%zmm27, %%zmm30, %%zmm11\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm12\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm13\n\t"
        "vpdpbusd %%zmm26, %%zmm31, %%zmm14\n\t"
        "vpdpbusd %%zmm27, %%zmm31, %%zmm15\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm16\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm17\n\t"
        "vpdpbusd %%zmm26, %%zmm28, %%zmm18\n\t"
        "vpdpbusd %%zmm27, %%zmm28, %%zmm19\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm20\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm21\n\t"
        "vpdpbusd %%zmm26, %%zmm29, %%zmm22\n\t"
        "vpdpbusd %%zmm27, %%zmm29, %%zmm23\n\t"
        "addq $4, %[a0]\n\t"
        "addq $4, %[a3]\n\t"
        "addq $256, %[b]\n\t"
        "decq %[cnt]\n\t"
        "jnz 1b\n\t"
        "vmovdqa64 %%zmm0,     0(%[out])\n\t"
        "vmovdqa64 %%zmm1,    64(%[out])\n\t"
        "vmovdqa64 %%zmm2,   128(%[out])\n\t"
        "vmovdqa64 %%zmm3,   192(%[out])\n\t"
        "vmovdqa64 %%zmm4,   256(%[out])\n\t"
        "vmovdqa64 %%zmm5,   320(%[out])\n\t"
        "vmovdqa64 %%zmm6,   384(%[out])\n\t"
        "vmovdqa64 %%zmm7,   448(%[out])\n\t"
        "vmovdqa64 %%zmm8,   512(%[out])\n\t"
        "vmovdqa64 %%zmm9,   576(%[out])\n\t"
        "vmovdqa64 %%zmm10,  640(%[out])\n\t"
        "vmovdqa64 %%zmm11,  704(%[out])\n\t"
        "vmovdqa64 %%zmm12,  768(%[out])\n\t"
        "vmovdqa64 %%zmm13,  832(%[out])\n\t"
        "vmovdqa64 %%zmm14,  896(%[out])\n\t"
        "vmovdqa64 %%zmm15,  960(%[out])\n\t"
        "vmovdqa64 %%zmm16, 1024(%[out])\n\t"
        "vmovdqa64 %%zmm17, 1088(%[out])\n\t"
        "vmovdqa64 %%zmm18, 1152(%[out])\n\t"
        "vmovdqa64 %%zmm19, 1216(%[out])\n\t"
        "vmovdqa64 %%zmm20, 1280(%[out])\n\t"
        "vmovdqa64 %%zmm21, 1344(%[out])\n\t"
        "vmovdqa64 %%zmm22, 1408(%[out])\n\t"
        "vmovdqa64 %%zmm23, 1472(%[out])\n\t"
        : [a0] "+r"(a0), [a3] "+r"(a3), [b] "+r"(b), [cnt] "+r"(k_iters)
        : [s1] "r"(s1), [s2] "r"(s2), [out] "r"(out)
        : "cc", "memory",
          "zmm0",  "zmm1",  "zmm2",  "zmm3",  "zmm4",  "zmm5",  "zmm6",  "zmm7",
          "zmm8",  "zmm9",  "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
          "zmm16", "zmm17", "zmm18", "zmm19", "zmm20", "zmm21", "zmm22", "zmm23",
          "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
}

// Zero-spill 4x64 INT8 VNNI microkernel (handles remainder rows when rows % 6 != 0).
VNNI_ISA VNNI_NOINLINE inline void kloop_4x64(
    const uint8_t* __restrict__ a0,
    intptr_t stride_a,
    const int8_t* __restrict__ b,
    intptr_t k_iters,
    int32_t* __restrict__ out) {
    const uint8_t* a2 = a0 + 2 * stride_a;
    intptr_t s1 = stride_a;
    asm volatile(
        "vpxord %%zmm0,  %%zmm0,  %%zmm0\n\t"
        "vpxord %%zmm1,  %%zmm1,  %%zmm1\n\t"
        "vpxord %%zmm2,  %%zmm2,  %%zmm2\n\t"
        "vpxord %%zmm3,  %%zmm3,  %%zmm3\n\t"
        "vpxord %%zmm4,  %%zmm4,  %%zmm4\n\t"
        "vpxord %%zmm5,  %%zmm5,  %%zmm5\n\t"
        "vpxord %%zmm6,  %%zmm6,  %%zmm6\n\t"
        "vpxord %%zmm7,  %%zmm7,  %%zmm7\n\t"
        "vpxord %%zmm8,  %%zmm8,  %%zmm8\n\t"
        "vpxord %%zmm9,  %%zmm9,  %%zmm9\n\t"
        "vpxord %%zmm10, %%zmm10, %%zmm10\n\t"
        "vpxord %%zmm11, %%zmm11, %%zmm11\n\t"
        "vpxord %%zmm12, %%zmm12, %%zmm12\n\t"
        "vpxord %%zmm13, %%zmm13, %%zmm13\n\t"
        "vpxord %%zmm14, %%zmm14, %%zmm14\n\t"
        "vpxord %%zmm15, %%zmm15, %%zmm15\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa64    0(%[b]), %%zmm24\n\t"
        "vmovdqa64   64(%[b]), %%zmm25\n\t"
        "vmovdqa64  128(%[b]), %%zmm26\n\t"
        "vmovdqa64  192(%[b]), %%zmm27\n\t"
        "vpbroadcastd (%[a0]), %%zmm28\n\t"
        "vpbroadcastd (%[a0], %[s1], 1), %%zmm29\n\t"
        "vpbroadcastd (%[a2]), %%zmm30\n\t"
        "vpbroadcastd (%[a2], %[s1], 1), %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "vpdpbusd %%zmm26, %%zmm28, %%zmm2\n\t"
        "vpdpbusd %%zmm27, %%zmm28, %%zmm3\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm5\n\t"
        "vpdpbusd %%zmm26, %%zmm29, %%zmm6\n\t"
        "vpdpbusd %%zmm27, %%zmm29, %%zmm7\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm8\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm9\n\t"
        "vpdpbusd %%zmm26, %%zmm30, %%zmm10\n\t"
        "vpdpbusd %%zmm27, %%zmm30, %%zmm11\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm12\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm13\n\t"
        "vpdpbusd %%zmm26, %%zmm31, %%zmm14\n\t"
        "vpdpbusd %%zmm27, %%zmm31, %%zmm15\n\t"
        "addq $4, %[a0]\n\t"
        "addq $4, %[a2]\n\t"
        "addq $256, %[b]\n\t"
        "decq %[cnt]\n\t"
        "jnz 1b\n\t"
        "vmovdqa64 %%zmm0,    0(%[out])\n\t"
        "vmovdqa64 %%zmm1,   64(%[out])\n\t"
        "vmovdqa64 %%zmm2,  128(%[out])\n\t"
        "vmovdqa64 %%zmm3,  192(%[out])\n\t"
        "vmovdqa64 %%zmm4,  256(%[out])\n\t"
        "vmovdqa64 %%zmm5,  320(%[out])\n\t"
        "vmovdqa64 %%zmm6,  384(%[out])\n\t"
        "vmovdqa64 %%zmm7,  448(%[out])\n\t"
        "vmovdqa64 %%zmm8,  512(%[out])\n\t"
        "vmovdqa64 %%zmm9,  576(%[out])\n\t"
        "vmovdqa64 %%zmm10, 640(%[out])\n\t"
        "vmovdqa64 %%zmm11, 704(%[out])\n\t"
        "vmovdqa64 %%zmm12, 768(%[out])\n\t"
        "vmovdqa64 %%zmm13, 832(%[out])\n\t"
        "vmovdqa64 %%zmm14, 896(%[out])\n\t"
        "vmovdqa64 %%zmm15, 960(%[out])\n\t"
        : [a0] "+r"(a0), [a2] "+r"(a2), [b] "+r"(b), [cnt] "+r"(k_iters)
        : [s1] "r"(s1), [out] "r"(out)
        : "cc", "memory",
          "zmm0",  "zmm1",  "zmm2",  "zmm3",  "zmm4",  "zmm5",  "zmm6",  "zmm7",
          "zmm8",  "zmm9",  "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
          "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
}

// Zero-spill 8x32 INT8 VNNI microkernel for Head layer (N=32, K=4096).
VNNI_ISA VNNI_NOINLINE inline void kloop_8x32(
    const uint8_t* __restrict__ a0,
    intptr_t stride_a,
    const int8_t* __restrict__ b,
    intptr_t k_iters,
    int32_t* __restrict__ out) {
    const uint8_t* a4 = a0 + 4 * stride_a;
    intptr_t s1 = stride_a;
    intptr_t s2 = stride_a * 2;
    intptr_t s3 = stride_a * 3;
    asm volatile(
        "vpxord %%zmm0,  %%zmm0,  %%zmm0\n\t"
        "vpxord %%zmm1,  %%zmm1,  %%zmm1\n\t"
        "vpxord %%zmm2,  %%zmm2,  %%zmm2\n\t"
        "vpxord %%zmm3,  %%zmm3,  %%zmm3\n\t"
        "vpxord %%zmm4,  %%zmm4,  %%zmm4\n\t"
        "vpxord %%zmm5,  %%zmm5,  %%zmm5\n\t"
        "vpxord %%zmm6,  %%zmm6,  %%zmm6\n\t"
        "vpxord %%zmm7,  %%zmm7,  %%zmm7\n\t"
        "vpxord %%zmm8,  %%zmm8,  %%zmm8\n\t"
        "vpxord %%zmm9,  %%zmm9,  %%zmm9\n\t"
        "vpxord %%zmm10, %%zmm10, %%zmm10\n\t"
        "vpxord %%zmm11, %%zmm11, %%zmm11\n\t"
        "vpxord %%zmm12, %%zmm12, %%zmm12\n\t"
        "vpxord %%zmm13, %%zmm13, %%zmm13\n\t"
        "vpxord %%zmm14, %%zmm14, %%zmm14\n\t"
        "vpxord %%zmm15, %%zmm15, %%zmm15\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa64   0(%[b]), %%zmm24\n\t"
        "vmovdqa64  64(%[b]), %%zmm25\n\t"
        "vpbroadcastd (%[a0]), %%zmm26\n\t"
        "vpbroadcastd (%[a0], %[s1], 1), %%zmm27\n\t"
        "vpbroadcastd (%[a0], %[s2], 1), %%zmm28\n\t"
        "vpbroadcastd (%[a0], %[s3], 1), %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm26, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm26, %%zmm1\n\t"
        "vpbroadcastd (%[a4]), %%zmm30\n\t"
        "vpdpbusd %%zmm24, %%zmm27, %%zmm2\n\t"
        "vpdpbusd %%zmm25, %%zmm27, %%zmm3\n\t"
        "vpbroadcastd (%[a4], %[s1], 1), %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm5\n\t"
        "vpbroadcastd (%[a4], %[s2], 1), %%zmm26\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm6\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm7\n\t"
        "vpbroadcastd (%[a4], %[s3], 1), %%zmm27\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm8\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm9\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm10\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm11\n\t"
        "vpdpbusd %%zmm24, %%zmm26, %%zmm12\n\t"
        "vpdpbusd %%zmm25, %%zmm26, %%zmm13\n\t"
        "vpdpbusd %%zmm24, %%zmm27, %%zmm14\n\t"
        "vpdpbusd %%zmm25, %%zmm27, %%zmm15\n\t"
        "addq $4, %[a0]\n\t"
        "addq $4, %[a4]\n\t"
        "addq $128, %[b]\n\t"
        "decq %[cnt]\n\t"
        "jnz 1b\n\t"
        "vmovdqa64 %%zmm0,    0(%[out])\n\t"
        "vmovdqa64 %%zmm1,   64(%[out])\n\t"
        "vmovdqa64 %%zmm2,  128(%[out])\n\t"
        "vmovdqa64 %%zmm3,  192(%[out])\n\t"
        "vmovdqa64 %%zmm4,  256(%[out])\n\t"
        "vmovdqa64 %%zmm5,  320(%[out])\n\t"
        "vmovdqa64 %%zmm6,  384(%[out])\n\t"
        "vmovdqa64 %%zmm7,  448(%[out])\n\t"
        "vmovdqa64 %%zmm8,  512(%[out])\n\t"
        "vmovdqa64 %%zmm9,  576(%[out])\n\t"
        "vmovdqa64 %%zmm10, 640(%[out])\n\t"
        "vmovdqa64 %%zmm11, 704(%[out])\n\t"
        "vmovdqa64 %%zmm12, 768(%[out])\n\t"
        "vmovdqa64 %%zmm13, 832(%[out])\n\t"
        "vmovdqa64 %%zmm14, 896(%[out])\n\t"
        "vmovdqa64 %%zmm15, 960(%[out])\n\t"
        : [a0] "+r"(a0), [a4] "+r"(a4), [b] "+r"(b), [cnt] "+r"(k_iters)
        : [s1] "r"(s1), [s2] "r"(s2), [s3] "r"(s3), [out] "r"(out)
        : "cc", "memory",
          "zmm0",  "zmm1",  "zmm2",  "zmm3",  "zmm4",  "zmm5",  "zmm6",  "zmm7",
          "zmm8",  "zmm9",  "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
          "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
}

// Requantize `nrows` x 64 int32 accumulators into 64B-aligned uint8_t (y_s ^ 0x80).
VNNI_ISA inline void requant_64_u8(
    const int32_t* __restrict__ acc,
    const uint32_t* __restrict__ bias,
    uint8_t* __restrict__ dst,
    int stride_y,
    int nrows) {
    const __m512i qmul = _mm512_set1_epi32(int(tpow::Q_MUL));
    const __m512i b0 = _mm512_loadu_si512(bias + 0);
    const __m512i b1 = _mm512_loadu_si512(bias + 16);
    const __m512i b2 = _mm512_loadu_si512(bias + 32);
    const __m512i b3 = _mm512_loadu_si512(bias + 48);
    const __m512i x80 = _mm512_set1_epi8(char(0x80));
    for (int r = 0; r < nrows; ++r) {
        const int32_t* p = acc + r * 64;
        __m512i v0 = _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(_mm512_load_si512(p +  0), qmul), b0), 24);
        __m512i v1 = _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(_mm512_load_si512(p + 16), qmul), b1), 24);
        __m512i v2 = _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(_mm512_load_si512(p + 32), qmul), b2), 24);
        __m512i v3 = _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(_mm512_load_si512(p + 48), qmul), b3), 24);
        __m128i c0 = _mm512_cvtepi32_epi8(v0);
        __m128i c1 = _mm512_cvtepi32_epi8(v1);
        __m128i c2 = _mm512_cvtepi32_epi8(v2);
        __m128i c3 = _mm512_cvtepi32_epi8(v3);
        __m512i z = _mm512_castsi128_si512(c0);
        z = _mm512_inserti32x4(z, c1, 1);
        z = _mm512_inserti32x4(z, c2, 2);
        z = _mm512_inserti32x4(z, c3, 3);
        z = _mm512_xor_si512(z, x80);
        _mm512_store_si512(dst + r * stride_y, z);
    }
}

// Requantize 8 x 32 int32 accumulators into raw signed int8_t (no XOR 0x80) for Head L5.
VNNI_ISA inline void requant_8x32_s8(
    const int32_t* __restrict__ acc,
    const uint32_t* __restrict__ bias,
    uint8_t* __restrict__ dst) {
    const __m512i qmul = _mm512_set1_epi32(int(tpow::Q_MUL));
    const __m512i b0 = _mm512_loadu_si512(bias + 0);
    const __m512i b1 = _mm512_loadu_si512(bias + 16);
    #pragma GCC unroll 4
    for (int r = 0; r < 8; ++r) {
        const int32_t* p = acc + r * 32;
        __m512i v0 = _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(_mm512_load_si512(p +  0), qmul), b0), 24);
        __m512i v1 = _mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(_mm512_load_si512(p + 16), qmul), b1), 24);
        __m128i c0 = _mm512_cvtepi32_epi8(v0);
        __m128i c1 = _mm512_cvtepi32_epi8(v1);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(dst + r * 32), c0);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(dst + r * 32 + 16), c1);
    }
}

// Run one 64-col-paneled layer (L0: K=64,N=4096; L1..L4: K=4096,N=4096).
// BudgetFn() is called every 256 cols to allow timely pacing/cancellation.
template <int K, int N, typename BudgetFn>
VNNI_ISA inline bool run_layer_64(
    const uint8_t* __restrict__ a,
    const int8_t* __restrict__ w,
    const uint32_t* __restrict__ b,
    uint8_t* __restrict__ y,
    int nrows,
    BudgetFn&& check_budget) {
    alignas(64) int32_t acc[6 * 64];
    constexpr int kIters = K / 4;
    for (int j0 = 0; j0 < N; j0 += 64) {
        if ((j0 & 255) == 0 && !check_budget()) return false;
        const int8_t* wp = w + size_t(j0) * K;
        const uint32_t* bp = b + j0;
        const int8_t* wp_next = (j0 + 64 < N) ? (wp + size_t(64) * K) : nullptr;
        int r = 0;
        for (; r + 6 <= nrows; r += 6) {
            if (wp_next) {
                const size_t pf_off = size_t(r) * 1024u;
                if (pf_off + 256u <= size_t(64) * K) {
                    _mm_prefetch(reinterpret_cast<const char*>(wp_next + pf_off +   0), _MM_HINT_T1);
                    _mm_prefetch(reinterpret_cast<const char*>(wp_next + pf_off +  64), _MM_HINT_T1);
                    _mm_prefetch(reinterpret_cast<const char*>(wp_next + pf_off + 128), _MM_HINT_T1);
                    _mm_prefetch(reinterpret_cast<const char*>(wp_next + pf_off + 192), _MM_HINT_T1);
                }
            }
            kloop_6x64(a + size_t(r) * K, K, wp, kIters, acc);
            requant_64_u8(acc, bp, y + size_t(r) * N + j0, N, 6);
        }
        if (r < nrows) {
            // nrows is always a multiple of 16, so remainder mod 6 is 0, 2, or 4.
            // If remainder == 2, we safely process 4 rows starting at nrows - 4
            // (overwriting 2 already-computed rows with identical values) or just 4 rows if padded.
            int rem = nrows - r;
            int r_start = (rem == 4) ? r : (nrows - 4);
            kloop_4x64(a + size_t(r_start) * K, K, wp, kIters, acc);
            requant_64_u8(acc, bp, y + size_t(r_start) * N + j0, N, 4);
        }
    }
    return true;
}

// Run Head layer L5 (K=4096, N=32). nrows is a multiple of 16.
template <typename BudgetFn>
VNNI_ISA inline bool run_layer_head(
    const uint8_t* __restrict__ a,
    const int8_t* __restrict__ w,
    const uint32_t* __restrict__ b,
    uint8_t* __restrict__ y,
    int nrows,
    BudgetFn&& check_budget) {
    if (!check_budget()) return false;
    alignas(64) int32_t acc[8 * 32];
    for (int r = 0; r < nrows; r += 8) {
        kloop_8x32(a + size_t(r) * kWidth, kWidth, w, kWidth / 4, acc);
        requant_8x32_s8(acc, b, y + size_t(r) * 32);
    }
    return true;
}

// Pack one 64-col (or 32-col for L5) weight panel + prefolded biases using caller's PRG callback.
// PrgFn(uint64_t ctr, uint8_t out32[32])
template <typename PrgFn>
VNNI_ISA inline void pack_panel(
    int l, int j0, int cols,
    const tpow::PrgMidstate& mw, const tpow::PrgMidstate& mb,
    int8_t* dst_w, uint32_t* dst_b, PrgFn&& prg_fn) {
    const int K = layer_in(l);
    const int stripes = K / 32;
    const int panel_stride = cols * 4; // 256 for 64-col, 128 for 32-col
    int32_t rowsum[64] = {};

    // Process 16 output rows at a time -> produces one 64-byte ZMM chunk per k4
    for (int c0 = 0; c0 < cols; c0 += 16) {
        alignas(64) uint8_t raw[16][32];
        for (int s = 0; s < stripes; ++s) {
            for (int r = 0; r < 16; ++r) {
                const uint64_t ctr = uint64_t(j0 + c0 + r) * uint64_t(stripes) + uint64_t(s);
                prg_fn(mw, ctr, raw[r]);
                // Accumulate signed byte sum of raw[r][0..31]
                const __m256i v = _mm256_load_si256(reinterpret_cast<const __m256i*>(raw[r]));
                const __m512i v16 = _mm512_cvtepi8_epi16(v);
                const __m512i v32 = _mm512_madd_epi16(v16, _mm512_set1_epi16(1));
                rowsum[c0 + r] += _mm512_reduce_add_epi32(v32);
            }
            // Transpose 16 rows x 8 uint32_t -> 8 k4-steps x 16 uint32_t (64 bytes each)
            for (int t = 0; t < 8; ++t) {
                uint32_t* out = reinterpret_cast<uint32_t*>(
                    dst_w + size_t(s * 8 + t) * panel_stride + c0 * 4);
                #pragma GCC unroll 8
                for (int r = 0; r < 16; ++r) {
                    uint32_t w32;
                    memcpy(&w32, raw[r] + t * 4, 4);
                    out[r] = w32;
                }
            }
        }
    }

    // Generate biases for [j0 .. j0 + cols - 1] (8 biases per PRG block)
    for (int c = 0; c < cols; c += 8) {
        alignas(32) uint8_t braw[32];
        prg_fn(mb, uint64_t(j0 + c) / 8u, braw);
        for (int i = 0; i < 8; ++i) {
            uint32_t b32;
            memcpy(&b32, braw + i * 4, 4);
            // Fold -128 * rowsum into bias before Q_MUL
            const uint32_t adj = b32 - uint32_t(128 * rowsum[c + i]);
            dst_b[c + i] = adj * tpow::Q_MUL;
        }
    }
}

} // namespace vnni
#endif
