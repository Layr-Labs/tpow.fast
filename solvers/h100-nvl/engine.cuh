#pragma once

// Zero-spill pure-CPU AVX-512 VNNI microkernels (6x64, 4x64, 8x32) with fused
// requantization and zero-overhead u8-shifted activation pipeline, plus scalar
// fallback for emulation / non-x86 local testing.
//
// Included only by amx.cpp after <immintrin.h> (when VNNI_NATIVE == 1) and tpow_device.cuh.

namespace amx_vnni {

#if VNNI_NATIVE

#define VNNI_TARGET __attribute__((noinline, target("avx512f,avx512bw,avx512dq,avx512vl,avx512vnni")))

// Helper macros for hand-scheduled, zero-spill AT&T inline-asm VNNI K-steps.
// Uses a single base pointer %[a] + constant row offsets (5 GPRs total -> 0 push/pop, 0 ZMM spills!).
// AT&T operand order for vpdpbusd: vpdpbusd src2(s8_weights), src1(u8_act), dst(s32_acc).

#define VNNI_ASM_PREFETCH_W(W_OFF)                                                                 \
    "prefetcht0 " #W_OFF "+1024(%[w])\n\t"                                                         \
    "prefetcht0 " #W_OFF "+1088(%[w])\n\t"                                                         \
    "prefetcht0 " #W_OFF "+1152(%[w])\n\t"                                                         \
    "prefetcht0 " #W_OFF "+1216(%[w])\n\t"

#define VNNI_ASM_STEP_6x64(K_OFF, W_OFF, S1, S2, S3, S4, S5)                                       \
    "vmovdqa64 " #W_OFF "+0(%[w]), %%zmm24\n\t"                                                    \
    "vmovdqa64 " #W_OFF "+64(%[w]), %%zmm25\n\t"                                                   \
    "vmovdqa64 " #W_OFF "+128(%[w]), %%zmm26\n\t"                                                  \
    "vmovdqa64 " #W_OFF "+192(%[w]), %%zmm27\n\t"                                                  \
    "vpbroadcastd " #K_OFF "(%[a], %[k]), %%zmm28\n\t"                                             \
    "vpbroadcastd " #K_OFF "+" #S1 "(%[a], %[k]), %%zmm29\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"                                                        \
    "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"                                                        \
    "vpdpbusd %%zmm26, %%zmm28, %%zmm2\n\t"                                                        \
    "vpdpbusd %%zmm27, %%zmm28, %%zmm3\n\t"                                                        \
    "vpbroadcastd " #K_OFF "+" #S2 "(%[a], %[k]), %%zmm30\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm29, %%zmm4\n\t"                                                        \
    "vpdpbusd %%zmm25, %%zmm29, %%zmm5\n\t"                                                        \
    "vpdpbusd %%zmm26, %%zmm29, %%zmm6\n\t"                                                        \
    "vpdpbusd %%zmm27, %%zmm29, %%zmm7\n\t"                                                        \
    "vpbroadcastd " #K_OFF "+" #S3 "(%[a], %[k]), %%zmm31\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm30, %%zmm8\n\t"                                                        \
    "vpdpbusd %%zmm25, %%zmm30, %%zmm9\n\t"                                                        \
    "vpdpbusd %%zmm26, %%zmm30, %%zmm10\n\t"                                                       \
    "vpdpbusd %%zmm27, %%zmm30, %%zmm11\n\t"                                                       \
    "vpbroadcastd " #K_OFF "+" #S4 "(%[a], %[k]), %%zmm28\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm31, %%zmm12\n\t"                                                       \
    "vpdpbusd %%zmm25, %%zmm31, %%zmm13\n\t"                                                       \
    "vpdpbusd %%zmm26, %%zmm31, %%zmm14\n\t"                                                       \
    "vpdpbusd %%zmm27, %%zmm31, %%zmm15\n\t"                                                       \
    "vpbroadcastd " #K_OFF "+" #S5 "(%[a], %[k]), %%zmm29\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm28, %%zmm16\n\t"                                                       \
    "vpdpbusd %%zmm25, %%zmm28, %%zmm17\n\t"                                                       \
    "vpdpbusd %%zmm26, %%zmm28, %%zmm18\n\t"                                                       \
    "vpdpbusd %%zmm27, %%zmm28, %%zmm19\n\t"                                                       \
    "vpdpbusd %%zmm24, %%zmm29, %%zmm20\n\t"                                                       \
    "vpdpbusd %%zmm25, %%zmm29, %%zmm21\n\t"                                                       \
    "vpdpbusd %%zmm26, %%zmm29, %%zmm22\n\t"                                                       \
    "vpdpbusd %%zmm27, %%zmm29, %%zmm23\n\t"

#define VNNI_ASM_STEP_4x64(K_OFF, W_OFF, S1, S2, S3)                                               \
    "vmovdqa64 " #W_OFF "+0(%[w]), %%zmm24\n\t"                                                    \
    "vmovdqa64 " #W_OFF "+64(%[w]), %%zmm25\n\t"                                                   \
    "vmovdqa64 " #W_OFF "+128(%[w]), %%zmm26\n\t"                                                  \
    "vmovdqa64 " #W_OFF "+192(%[w]), %%zmm27\n\t"                                                  \
    "vpbroadcastd " #K_OFF "(%[a], %[k]), %%zmm28\n\t"                                             \
    "vpbroadcastd " #K_OFF "+" #S1 "(%[a], %[k]), %%zmm29\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"                                                        \
    "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"                                                        \
    "vpdpbusd %%zmm26, %%zmm28, %%zmm2\n\t"                                                        \
    "vpdpbusd %%zmm27, %%zmm28, %%zmm3\n\t"                                                        \
    "vpbroadcastd " #K_OFF "+" #S2 "(%[a], %[k]), %%zmm30\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm29, %%zmm4\n\t"                                                        \
    "vpdpbusd %%zmm25, %%zmm29, %%zmm5\n\t"                                                        \
    "vpdpbusd %%zmm26, %%zmm29, %%zmm6\n\t"                                                        \
    "vpdpbusd %%zmm27, %%zmm29, %%zmm7\n\t"                                                        \
    "vpbroadcastd " #K_OFF "+" #S3 "(%[a], %[k]), %%zmm31\n\t"                                     \
    "vpdpbusd %%zmm24, %%zmm30, %%zmm8\n\t"                                                        \
    "vpdpbusd %%zmm25, %%zmm30, %%zmm9\n\t"                                                        \
    "vpdpbusd %%zmm26, %%zmm30, %%zmm10\n\t"                                                       \
    "vpdpbusd %%zmm27, %%zmm30, %%zmm11\n\t"                                                       \
    "vpdpbusd %%zmm24, %%zmm31, %%zmm12\n\t"                                                       \
    "vpdpbusd %%zmm25, %%zmm31, %%zmm13\n\t"                                                       \
    "vpdpbusd %%zmm26, %%zmm31, %%zmm14\n\t"                                                       \
    "vpdpbusd %%zmm27, %%zmm31, %%zmm15\n\t"

#define VNNI_ASM_REQ64(R0, R1, R2, R3, Y_OFF)                                                      \
    "vpmulld %%zmm28, %%" #R0 ", %%" #R0 "\n\t"                                                    \
    "vpmulld %%zmm28, %%" #R1 ", %%" #R1 "\n\t"                                                    \
    "vpmulld %%zmm28, %%" #R2 ", %%" #R2 "\n\t"                                                    \
    "vpmulld %%zmm28, %%" #R3 ", %%" #R3 "\n\t"                                                    \
    "vpaddd  %%zmm24, %%" #R0 ", %%" #R0 "\n\t"                                                    \
    "vpaddd  %%zmm25, %%" #R1 ", %%" #R1 "\n\t"                                                    \
    "vpaddd  %%zmm26, %%" #R2 ", %%" #R2 "\n\t"                                                    \
    "vpaddd  %%zmm27, %%" #R3 ", %%" #R3 "\n\t"                                                    \
    "vpsrld  $24, %%" #R0 ", %%" #R0 "\n\t"                                                        \
    "vpsrld  $24, %%" #R1 ", %%" #R1 "\n\t"                                                        \
    "vpsrld  $24, %%" #R2 ", %%" #R2 "\n\t"                                                        \
    "vpsrld  $24, %%" #R3 ", %%" #R3 "\n\t"                                                        \
    "vpmovdb %%" #R0 ", " #Y_OFF "+0(%[y])\n\t"                                                    \
    "vpmovdb %%" #R1 ", " #Y_OFF "+16(%[y])\n\t"                                                   \
    "vpmovdb %%" #R2 ", " #Y_OFF "+32(%[y])\n\t"                                                   \
    "vpmovdb %%" #R3 ", " #Y_OFF "+48(%[y])\n\t"

#define VNNI_ASM_REQ32(R0, R1, Y_OFF)                                                              \
    "vpmulld %%zmm28, %%" #R0 ", %%" #R0 "\n\t"                                                    \
    "vpmulld %%zmm28, %%" #R1 ", %%" #R1 "\n\t"                                                    \
    "vpaddd  %%zmm24, %%" #R0 ", %%" #R0 "\n\t"                                                    \
    "vpaddd  %%zmm25, %%" #R1 ", %%" #R1 "\n\t"                                                    \
    "vpsrld  $24, %%" #R0 ", %%" #R0 "\n\t"                                                        \
    "vpsrld  $24, %%" #R1 ", %%" #R1 "\n\t"                                                        \
    "vpmovdb %%" #R0 ", " #Y_OFF "+0(%[y])\n\t"                                                    \
    "vpmovdb %%" #R1 ", " #Y_OFF "+16(%[y])\n\t"

// Static verification that AStride/YStride match the exact immediate displacements below.
static_assert(amx::row_stride == 4160, "Update immediate row displacements in engine.cuh");

// 6 rows x 64 cols zero-spill AVX-512 VNNI microkernel (24 acc + 4 W + 4 A = 32 ZMMs, 5 GPRs, 0 spills).
template <int K, int AStride, int YStride>
VNNI_TARGET void tile_6x64(const uint8_t* __restrict__ a,
                           const int8_t* __restrict__ w,
                           const uint32_t* __restrict__ bias,
                           uint8_t* __restrict__ y) {
    static_assert((K == 4096 && AStride == 4160 && YStride == 4160) ||
                  (K == 64 && AStride == 64 && YStride == 4160));
    static constexpr uint32_t kQMul = tpow::Q_MUL;
    int64_t k = 0;

    if constexpr (K == 4096) {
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
            VNNI_ASM_PREFETCH_W(0)
            VNNI_ASM_STEP_6x64(0, 0, 4160, 8320, 12480, 16640, 20800)
            VNNI_ASM_PREFETCH_W(256)
            VNNI_ASM_STEP_6x64(4, 256, 4160, 8320, 12480, 16640, 20800)
            "addq $512, %[w]\n\t"
            "addq $8, %[k]\n\t"
            "cmpq $4096, %[k]\n\t"
            "jb 1b\n\t"
            "vpbroadcastd %[qmul], %%zmm28\n\t"
            "vmovdqa64   0(%[b]), %%zmm24\n\t"
            "vmovdqa64  64(%[b]), %%zmm25\n\t"
            "vmovdqa64 128(%[b]), %%zmm26\n\t"
            "vmovdqa64 192(%[b]), %%zmm27\n\t"
            VNNI_ASM_REQ64(zmm0,  zmm1,  zmm2,  zmm3,      0)
            VNNI_ASM_REQ64(zmm4,  zmm5,  zmm6,  zmm7,   4160)
            VNNI_ASM_REQ64(zmm8,  zmm9,  zmm10, zmm11,  8320)
            VNNI_ASM_REQ64(zmm12, zmm13, zmm14, zmm15, 12480)
            VNNI_ASM_REQ64(zmm16, zmm17, zmm18, zmm19, 16640)
            VNNI_ASM_REQ64(zmm20, zmm21, zmm22, zmm23, 20800)
            : [w] "+r"(w), [k] "+r"(k)
            : [a] "r"(a), [b] "r"(bias), [y] "r"(y), [qmul] "m"(kQMul)
            : "cc", "memory",
              "zmm0", "zmm1", "zmm2", "zmm3", "zmm4", "zmm5", "zmm6", "zmm7",
              "zmm8", "zmm9", "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
              "zmm16", "zmm17", "zmm18", "zmm19", "zmm20", "zmm21", "zmm22", "zmm23",
              "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
    } else {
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
            VNNI_ASM_STEP_6x64(0, 0, 64, 128, 192, 256, 320)
            VNNI_ASM_STEP_6x64(4, 256, 64, 128, 192, 256, 320)
            "addq $512, %[w]\n\t"
            "addq $8, %[k]\n\t"
            "cmpq $64, %[k]\n\t"
            "jb 1b\n\t"
            "vpbroadcastd %[qmul], %%zmm28\n\t"
            "vmovdqa64   0(%[b]), %%zmm24\n\t"
            "vmovdqa64  64(%[b]), %%zmm25\n\t"
            "vmovdqa64 128(%[b]), %%zmm26\n\t"
            "vmovdqa64 192(%[b]), %%zmm27\n\t"
            VNNI_ASM_REQ64(zmm0,  zmm1,  zmm2,  zmm3,      0)
            VNNI_ASM_REQ64(zmm4,  zmm5,  zmm6,  zmm7,   4160)
            VNNI_ASM_REQ64(zmm8,  zmm9,  zmm10, zmm11,  8320)
            VNNI_ASM_REQ64(zmm12, zmm13, zmm14, zmm15, 12480)
            VNNI_ASM_REQ64(zmm16, zmm17, zmm18, zmm19, 16640)
            VNNI_ASM_REQ64(zmm20, zmm21, zmm22, zmm23, 20800)
            : [w] "+r"(w), [k] "+r"(k)
            : [a] "r"(a), [b] "r"(bias), [y] "r"(y), [qmul] "m"(kQMul)
            : "cc", "memory",
              "zmm0", "zmm1", "zmm2", "zmm3", "zmm4", "zmm5", "zmm6", "zmm7",
              "zmm8", "zmm9", "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
              "zmm16", "zmm17", "zmm18", "zmm19", "zmm20", "zmm21", "zmm22", "zmm23",
              "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
    }
}

// 4 rows x 64 cols zero-spill microkernel (16 acc + 4 W + 4 A = 24 ZMMs, 5 GPRs, 0 spills).
template <int K, int AStride, int YStride>
VNNI_TARGET void tile_4x64(const uint8_t* __restrict__ a,
                           const int8_t* __restrict__ w,
                           const uint32_t* __restrict__ bias,
                           uint8_t* __restrict__ y) {
    static_assert((K == 4096 && AStride == 4160 && YStride == 4160) ||
                  (K == 64 && AStride == 64 && YStride == 4160));
    static constexpr uint32_t kQMul = tpow::Q_MUL;
    int64_t k = 0;

    if constexpr (K == 4096) {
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
            VNNI_ASM_PREFETCH_W(0)
            VNNI_ASM_STEP_4x64(0, 0, 4160, 8320, 12480)
            VNNI_ASM_PREFETCH_W(256)
            VNNI_ASM_STEP_4x64(4, 256, 4160, 8320, 12480)
            "addq $512, %[w]\n\t"
            "addq $8, %[k]\n\t"
            "cmpq $4096, %[k]\n\t"
            "jb 1b\n\t"
            "vpbroadcastd %[qmul], %%zmm28\n\t"
            "vmovdqa64   0(%[b]), %%zmm24\n\t"
            "vmovdqa64  64(%[b]), %%zmm25\n\t"
            "vmovdqa64 128(%[b]), %%zmm26\n\t"
            "vmovdqa64 192(%[b]), %%zmm27\n\t"
            VNNI_ASM_REQ64(zmm0,  zmm1,  zmm2,  zmm3,      0)
            VNNI_ASM_REQ64(zmm4,  zmm5,  zmm6,  zmm7,   4160)
            VNNI_ASM_REQ64(zmm8,  zmm9,  zmm10, zmm11,  8320)
            VNNI_ASM_REQ64(zmm12, zmm13, zmm14, zmm15, 12480)
            : [w] "+r"(w), [k] "+r"(k)
            : [a] "r"(a), [b] "r"(bias), [y] "r"(y), [qmul] "m"(kQMul)
            : "cc", "memory",
              "zmm0", "zmm1", "zmm2", "zmm3", "zmm4", "zmm5", "zmm6", "zmm7",
              "zmm8", "zmm9", "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
              "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
    } else {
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
            VNNI_ASM_STEP_4x64(0, 0, 64, 128, 192)
            VNNI_ASM_STEP_4x64(4, 256, 64, 128, 192)
            "addq $512, %[w]\n\t"
            "addq $8, %[k]\n\t"
            "cmpq $64, %[k]\n\t"
            "jb 1b\n\t"
            "vpbroadcastd %[qmul], %%zmm28\n\t"
            "vmovdqa64   0(%[b]), %%zmm24\n\t"
            "vmovdqa64  64(%[b]), %%zmm25\n\t"
            "vmovdqa64 128(%[b]), %%zmm26\n\t"
            "vmovdqa64 192(%[b]), %%zmm27\n\t"
            VNNI_ASM_REQ64(zmm0,  zmm1,  zmm2,  zmm3,      0)
            VNNI_ASM_REQ64(zmm4,  zmm5,  zmm6,  zmm7,   4160)
            VNNI_ASM_REQ64(zmm8,  zmm9,  zmm10, zmm11,  8320)
            VNNI_ASM_REQ64(zmm12, zmm13, zmm14, zmm15, 12480)
            : [w] "+r"(w), [k] "+r"(k)
            : [a] "r"(a), [b] "r"(bias), [y] "r"(y), [qmul] "m"(kQMul)
            : "cc", "memory",
              "zmm0", "zmm1", "zmm2", "zmm3", "zmm4", "zmm5", "zmm6", "zmm7",
              "zmm8", "zmm9", "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
              "zmm24", "zmm25", "zmm26", "zmm27", "zmm28", "zmm29", "zmm30", "zmm31");
    }
}

// 8 rows x 32 cols zero-spill head microkernel (16 acc + 2 W + 4 A = 22 ZMMs, 5 GPRs, 0 spills).
template <int AStride>
VNNI_TARGET void tile_8x32(const uint8_t* __restrict__ a,
                           const int8_t* __restrict__ w,
                           const uint32_t* __restrict__ bias,
                           uint8_t* __restrict__ y) {
    static_assert(AStride == 4160);
    static constexpr uint32_t kQMul = tpow::Q_MUL;
    int64_t k = 0;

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
        "vmovdqa64  0(%[w]), %%zmm24\n\t"
        "vmovdqa64 64(%[w]), %%zmm25\n\t"
        "vpbroadcastd     0(%[a], %[k]), %%zmm28\n\t"
        "vpbroadcastd  4160(%[a], %[k]), %%zmm29\n\t"
        "vpbroadcastd  8320(%[a], %[k]), %%zmm30\n\t"
        "vpbroadcastd 12480(%[a], %[k]), %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm2\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm3\n\t"
        "vpbroadcastd 16640(%[a], %[k]), %%zmm28\n\t"
        "vpbroadcastd 20800(%[a], %[k]), %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm5\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm6\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm7\n\t"
        "vpbroadcastd 24960(%[a], %[k]), %%zmm30\n\t"
        "vpbroadcastd 29120(%[a], %[k]), %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm8\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm9\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm10\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm11\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm12\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm13\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm14\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm15\n\t"
        "addq $128, %[w]\n\t"
        "addq $4, %[k]\n\t"
        "cmpq $4096, %[k]\n\t"
        "jb 1b\n\t"
        "vpbroadcastd %[qmul], %%zmm28\n\t"
        "vmovdqa64  0(%[b]), %%zmm24\n\t"
        "vmovdqa64 64(%[b]), %%zmm25\n\t"
        VNNI_ASM_REQ32(zmm0,  zmm1,   0)
        VNNI_ASM_REQ32(zmm2,  zmm3,  32)
        VNNI_ASM_REQ32(zmm4,  zmm5,  64)
        VNNI_ASM_REQ32(zmm6,  zmm7,  96)
        VNNI_ASM_REQ32(zmm8,  zmm9, 128)
        VNNI_ASM_REQ32(zmm10, zmm11, 160)
        VNNI_ASM_REQ32(zmm12, zmm13, 192)
        VNNI_ASM_REQ32(zmm14, zmm15, 224)
        : [w] "+r"(w), [k] "+r"(k)
        : [a] "r"(a), [b] "r"(bias), [y] "r"(y), [qmul] "m"(kQMul)
        : "cc", "memory",
          "zmm0", "zmm1", "zmm2", "zmm3", "zmm4", "zmm5", "zmm6", "zmm7",
          "zmm8", "zmm9", "zmm10", "zmm11", "zmm12", "zmm13", "zmm14", "zmm15",
          "zmm24", "zmm25", "zmm28", "zmm29", "zmm30", "zmm31");
}

// Register-only 4x4 VEX/AVX-512 transpose + VNNI row-sum accumulation over `n_blks` blocks
// (pure AVX-512 function — strictly separated from legacy-SSE SHA-NI so GCC emits vzeroupper).
VNNI_TARGET void scatter_and_sum_chunk(const uint8_t (*tmp)[16][32], int n_blks,
                                       uint32_t* __restrict__ panel_dst,
                                       int P, int c_base, int blk0,
                                       int32_t sums[16]) {
    const __m512i ones = _mm512_set1_epi8(1);
    __m512i acc = _mm512_loadu_si512(sums);
    for (int b = 0; b < n_blks; ++b) {
        __m128i ch[4][8];
        #pragma GCC unroll 4
        for (int q = 0; q < 4; ++q) {
            const __m128i a0 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 0] + 0));
            const __m128i b0 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 0] + 16));
            const __m128i a1 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 1] + 0));
            const __m128i b1 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 1] + 16));
            const __m128i a2 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 2] + 0));
            const __m128i b2 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 2] + 16));
            const __m128i a3 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 3] + 0));
            const __m128i b3 = _mm_load_si128(reinterpret_cast<const __m128i*>(tmp[b][4 * q + 3] + 16));

            const __m128i t0 = _mm_unpacklo_epi32(a0, a1);
            const __m128i t1 = _mm_unpackhi_epi32(a0, a1);
            const __m128i t2 = _mm_unpacklo_epi32(a2, a3);
            const __m128i t3 = _mm_unpackhi_epi32(a2, a3);
            ch[q][0] = _mm_unpacklo_epi64(t0, t2);
            ch[q][1] = _mm_unpackhi_epi64(t0, t2);
            ch[q][2] = _mm_unpacklo_epi64(t1, t3);
            ch[q][3] = _mm_unpackhi_epi64(t1, t3);

            const __m128i u0 = _mm_unpacklo_epi32(b0, b1);
            const __m128i u1 = _mm_unpackhi_epi32(b0, b1);
            const __m128i u2 = _mm_unpacklo_epi32(b2, b3);
            const __m128i u3 = _mm_unpackhi_epi32(b2, b3);
            ch[q][4] = _mm_unpacklo_epi64(u0, u2);
            ch[q][5] = _mm_unpackhi_epi64(u0, u2);
            ch[q][6] = _mm_unpacklo_epi64(u1, u3);
            ch[q][7] = _mm_unpackhi_epi64(u1, u3);
        }
        const int blk = blk0 + b;
        #pragma GCC unroll 8
        for (int d = 0; d < 8; ++d) {
            __m512i v = _mm512_castsi128_si512(ch[0][d]);
            v = _mm512_inserti32x4(v, ch[1][d], 1);
            v = _mm512_inserti32x4(v, ch[2][d], 2);
            v = _mm512_inserti32x4(v, ch[3][d], 3);
            _mm512_store_si512(panel_dst + size_t(blk * 8 + d) * P + c_base, v);
            acc = _mm512_dpbusd_epi32(acc, ones, v);
        }
    }
    _mm512_storeu_si512(sums, acc);
}

#undef VNNI_ASM_PREFETCH_W
#undef VNNI_ASM_STEP_6x64
#undef VNNI_ASM_STEP_4x64
#undef VNNI_ASM_REQ64
#undef VNNI_ASM_REQ32
#undef VNNI_TARGET

#else  // !VNNI_NATIVE (scalar emulation for non-x86 local KAT verification)

template <int K, int AStride, int YStride>
inline void tile_nx64_scalar(int mr, const uint8_t* a, const int8_t* w,
                             const uint32_t* bias, uint8_t* y) {
    for (int r = 0; r < mr; ++r) {
        const uint8_t* ar = a + r * AStride;
        uint8_t* yr = y + r * YStride;
        int32_t acc[64] = {};
        for (int g = 0; g < K / 4; ++g) {
            const uint8_t a0 = ar[4 * g + 0], a1 = ar[4 * g + 1];
            const uint8_t a2 = ar[4 * g + 2], a3 = ar[4 * g + 3];
            const int8_t* wg = w + size_t(g) * 256u;
            for (int c = 0; c < 64; ++c) {
                acc[c] += int32_t(a0) * int32_t(wg[4 * c + 0]) +
                          int32_t(a1) * int32_t(wg[4 * c + 1]) +
                          int32_t(a2) * int32_t(wg[4 * c + 2]) +
                          int32_t(a3) * int32_t(wg[4 * c + 3]);
            }
        }
        for (int c = 0; c < 64; ++c) {
            uint32_t v = uint32_t(acc[c]) * tpow::Q_MUL + bias[c];
            yr[c] = uint8_t(v >> 24);
        }
    }
}

template <int K, int AStride, int YStride>
inline void tile_6x64(const uint8_t* a, const int8_t* w, const uint32_t* bias, uint8_t* y) {
    tile_nx64_scalar<K, AStride, YStride>(6, a, w, bias, y);
}

template <int K, int AStride, int YStride>
inline void tile_4x64(const uint8_t* a, const int8_t* w, const uint32_t* bias, uint8_t* y) {
    tile_nx64_scalar<K, AStride, YStride>(4, a, w, bias, y);
}

template <int AStride>
inline void tile_8x32(const uint8_t* a, const int8_t* w, const uint32_t* bias, uint8_t* y) {
    for (int r = 0; r < 8; ++r) {
        const uint8_t* ar = a + r * AStride;
        uint8_t* yr = y + r * 32;
        int32_t acc[32] = {};
        for (int g = 0; g < 4096 / 4; ++g) {
            const uint8_t a0 = ar[4 * g + 0], a1 = ar[4 * g + 1];
            const uint8_t a2 = ar[4 * g + 2], a3 = ar[4 * g + 3];
            const int8_t* wg = w + size_t(g) * 128u;
            for (int c = 0; c < 32; ++c) {
                acc[c] += int32_t(a0) * int32_t(wg[4 * c + 0]) +
                          int32_t(a1) * int32_t(wg[4 * c + 1]) +
                          int32_t(a2) * int32_t(wg[4 * c + 2]) +
                          int32_t(a3) * int32_t(wg[4 * c + 3]);
            }
        }
        for (int c = 0; c < 32; ++c) {
            uint32_t v = uint32_t(acc[c]) * tpow::Q_MUL + bias[c];
            yr[c] = uint8_t(v >> 24);
        }
    }
}

inline void scatter_and_sum_chunk(const uint8_t (*tmp)[16][32], int n_blks,
                                  uint32_t* panel_dst, int P, int c_base, int blk0,
                                  int32_t sums[16]) {
    for (int b = 0; b < n_blks; ++b) {
        const int blk = blk0 + b;
        for (int r = 0; r < 16; ++r) {
            int32_t s = 0;
            for (int k = 0; k < 32; ++k) s += int32_t(static_cast<int8_t>(tmp[b][r][k]));
            sums[r] += s;
            for (int d = 0; d < 8; ++d) {
                uint32_t w;
                __builtin_memcpy(&w, tmp[b][r] + 4 * d, 4);
                panel_dst[size_t(blk * 8 + d) * P + c_base + r] = w;
            }
        }
    }
}

#endif  // VNNI_NATIVE

// Execute one 64-col panel over `rows` rows (any multiple of 16 >= 16).
// Every multiple of 16 decomposes strictly into 6s and 4s:
//   rows % 6 == 0 -> all 6x64
//   rows % 6 == 4 -> (rows - 4)/6 x 6x64 + 1 x 4x64
//   rows % 6 == 2 -> (rows - 8)/6 x 6x64 + 2 x 4x64  (valid for all rows >= 32)
template <int K, int AStride, int YStride>
inline void run_panel_64(int rows, const uint8_t* a, const int8_t* w_panel,
                         const uint32_t* bias_panel, uint8_t* y_col) {
    int r = 0;
    const int rem = rows % 6;
    const int n4 = (rem == 0) ? 0 : (rem == 4 ? 1 : 2);
    const int n6_rows = rows - n4 * 4;
    for (; r < n6_rows; r += 6) {
        tile_6x64<K, AStride, YStride>(a + size_t(r) * AStride, w_panel, bias_panel,
                                       y_col + size_t(r) * YStride);
    }
    for (int t = 0; t < n4; ++t, r += 4) {
        tile_4x64<K, AStride, YStride>(a + size_t(r) * AStride, w_panel, bias_panel,
                                       y_col + size_t(r) * YStride);
    }
}

}  // namespace amx_vnni
