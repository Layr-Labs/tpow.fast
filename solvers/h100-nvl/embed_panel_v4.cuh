// Two 64-row consumers per CTA. A third warpgroup expands X during the previous tile.
// Double-buffer the K=64 input rows. The output uses the same permutation
// and SW128 vector addresses as the hidden layers. ACC_OFFSET must match
// the input-layer bias adjustment in the solver (currently zero).
#pragma once

#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdint>
#include <cstdio>
#include <utility>
#include "schedule.cuh"
#ifndef TPOW_EMB_RING
#define TPOW_EMB_RING 4 // 4: 4-slot Hopper st.async.shared::cluster async X0 ring (zero per-step barrier.cluster, REG:159 STACK:0); 0: legacy 2-slot barrier.cluster
#endif
#ifndef TPOW_EMB_DIET
#define TPOW_EMB_DIET 1 // 1: single dst0 + drop dead mbars + warp-uniform desc + non-peeled p-loop + streaming bias RF swap (R163, -280 insns)
#endif
#ifndef TPOW_EMB_FASTPRG
#define TPOW_EMB_FASTPRG 1 // 1: hoist EmbedInput + SHA-256 schedule terms into WG2 regs + short-form empty_bar wait
#endif
#ifndef TPOW_EMB_NA
#define TPOW_EMB_NA 2 // 2: local per-store createpolicy L2::evict_first + STG.E.NA.128 (R2UR=6, matches hidden<>); 0: st.global.cs
#endif
#ifndef TPOW_EMB_U8S8
#define TPOW_EMB_U8S8 1 // 1: unsigned X0 (x^0x80) + U8xS8 IGMMA on K=64 L0 (-2.1 W embed power; -128*rowsum(W0)*Q_MUL folded in w0_apply_perm_kernel)
#endif
#ifndef TPOW_EMB_CONS_NS
#define TPOW_EMB_CONS_NS 512u // >0: retry-only nanosleep.u32 on L0 consumed wait (saves spin power while L0 waits on L1)
#endif
#ifndef TPOW_EMB_WG2_SLEEP
#define TPOW_EMB_WG2_SLEEP 1 // 1: hardware-suspended wait_parity on L0 WG2 empty_bar wait; 0: tight wait_parity_short spin
#endif
#ifndef TPOW_FRONT_PFENCE
#define TPOW_FRONT_PFENCE 2 // 2: producer-side fence.proxy.async.global on 4 slack L0 SMs (zero consumer fences on 64 L1 SMs); 0: legacy consumer fence
#endif
#ifndef TPOW_WG2_DIG_MODE
#define TPOW_WG2_DIG_MODE 1 // 1: 16x-MLP overlapped wg2_digest_chunk<48,16> in L0 WG2; 0: standalone head_digest
#endif
#ifndef TPOW_WG2_DIG_U
#define TPOW_WG2_DIG_U 48
#endif
#ifndef TPOW_WG2_DIG_MLP
#define TPOW_WG2_DIG_MLP 16
#endif

namespace tpow_embed_v4 {
// A fixed input descriptor keeps captured launch arguments valid for every batch.
struct EmbedInput {
    tpow::PrgMidstate mid;
    uint64_t first;
    uint32_t blocks;
};
__global__ void init_input(EmbedInput* out, tpow::PrgMidstate mid, uint64_t first, uint32_t blocks) {
    *out = {mid, first, blocks};
}

constexpr uint32_t kQMul             = 0x9E3779B1u;
constexpr uint32_t kDefaultAccOffset = 0x00555555u;

namespace detail {

inline int make_tmap_sw64(CUtensorMap* out_tmap, const void* ptr,
                          uint64_t dim0_k, uint64_t dim1_rows,
                          uint32_t box0, uint32_t box1,
                          CUtensorMapL2promotion l2p = CU_TENSOR_MAP_L2_PROMOTION_L2_128B) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    cudaError_t err = cudaGetDriverEntryPointByVersion(
        "cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status);
    if (err != cudaSuccess || !fn || status != cudaDriverEntryPointSuccess) {
        std::fprintf(stderr, "embed_panel_v4: cuTensorMapEncodeTiled v12000 unavailable (%s)\n",
                     cudaGetErrorString(err));
        return -1;
    }
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t gdim[2] = {dim0_k, dim1_rows};
    cuuint64_t gstr[1] = {dim0_k};
    cuuint32_t bdim[2] = {box0, box1};
    cuuint32_t estr[2] = {1, 1};
    CUresult r = encode(
        out_tmap, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, const_cast<void*>(ptr),
        gdim, gstr, bdim, estr,
        CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_64B,
        l2p, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "embed_panel_v4: cuTensorMapEncodeTiled failed (%d)\n", int(r));
        return -1;
    }
    return 0;
}

__device__ __forceinline__ void wait_parity(uint32_t bar, uint32_t parity) {
    tpow_schedule::wait_stage(bar, parity);
}
__device__ __forceinline__ void wait_parity_short(uint32_t bar, uint32_t parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}
#if TPOW_EMB_FASTPRG
__device__ __forceinline__ uint32_t emb_sha_s0(uint32_t x) { return tpow::rotr(x, 7) ^ tpow::rotr(x, 18) ^ (x >> 3); }
__device__ __forceinline__ uint32_t emb_sha_s1(uint32_t x) { return tpow::rotr(x, 17) ^ tpow::rotr(x, 19) ^ (x >> 10); }
struct FastPrgRegs {
    uint32_t act[8], w10, w16, w17, c18, c19, c20, c21, c22, c23, c24, c25, c31, c32;
    uint64_t first;
    uint32_t blocks;
};
__device__ __forceinline__ FastPrgRegs make_fast_prg(const EmbedInput& in) {
    FastPrgRegs f;
    const auto& m = in.mid;
    #pragma unroll
    for (int i = 0; i < 8; ++i) f.act[i] = m.act[i];
    f.w10 = m.w[10]; f.w16 = m.w16; f.w17 = m.w17;
    f.c18 = m.w[2] + emb_sha_s0(m.w[3]) + emb_sha_s1(m.w16);
    f.c19 = m.w[3] + emb_sha_s0(m.w[4]) + emb_sha_s1(m.w17);
    f.c20 = m.w[4] + emb_sha_s0(m.w[5]) + 0x80000000u;
    f.c21 = m.w[5] + emb_sha_s0(m.w[6]);
    f.c22 = m.w[6] + emb_sha_s0(m.w[7]) + 416u;
    f.c23 = m.w[7] + emb_sha_s0(m.w[8]) + m.w16;
    f.c24 = m.w[8] + emb_sha_s0(m.w[9]) + m.w17;
    f.c25 = m.w[9] + emb_sha_s0(m.w[10]);
    f.c31 = 416u + emb_sha_s0(m.w16);
    f.c32 = m.w16 + emb_sha_s0(m.w17);
    f.first = in.first;
    f.blocks = in.blocks;
    return f;
}
__device__ __forceinline__ void fast_prg_block(const FastPrgRegs& f, uint64_t ctr, uint32_t out[8]) {
    constexpr uint32_t K[64] = TPOW_SHA256_K;
    uint32_t w[16];
    w[11] = __byte_perm(static_cast<uint32_t>(ctr), 0u, 0x0123u);
    w[12] = __byte_perm(static_cast<uint32_t>(ctr >> 32), 0u, 0x0123u);
    w[0] = f.w16; w[1] = f.w17;
    uint32_t a = f.act[0], b = f.act[1], c = f.act[2], d = f.act[3];
    uint32_t e = f.act[4], ff = f.act[5], g = f.act[6], h = f.act[7];
    auto rnd = [&](uint32_t kw) {
        uint32_t S1 = tpow::rotr(e, 6) ^ tpow::rotr(e, 11) ^ tpow::rotr(e, 25);
        uint32_t ch = (e & ff) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + kw;
        uint32_t S0 = tpow::rotr(a, 2) ^ tpow::rotr(a, 13) ^ tpow::rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        h = g; g = ff; ff = e; e = d + t1; d = c; c = b; b = a; a = t1 + S0 + mj;
    };
    rnd(K[11] + w[11]); rnd(K[12] + w[12]); rnd(K[13] + 0x80000000u); rnd(K[14]);
    rnd(K[15] + 416u); rnd(K[16] + f.w16); rnd(K[17] + f.w17);
    w[2] = f.c18 + w[11]; rnd(K[18] + w[2]);
    w[3] = f.c19 + w[12]; rnd(K[19] + w[3]);
    w[4] = f.c20 + emb_sha_s1(w[2]); rnd(K[20] + w[4]);
    w[5] = f.c21 + emb_sha_s1(w[3]); rnd(K[21] + w[5]);
    w[6] = f.c22 + emb_sha_s1(w[4]); rnd(K[22] + w[6]);
    w[7] = f.c23 + emb_sha_s1(w[5]); rnd(K[23] + w[7]);
    w[8] = f.c24 + emb_sha_s1(w[6]); rnd(K[24] + w[8]);
    w[9] = f.c25 + w[2] + emb_sha_s1(w[7]); rnd(K[25] + w[9]);
    w[10] = f.w10 + emb_sha_s0(w[11]) + w[3] + emb_sha_s1(w[8]); rnd(K[26] + w[10]);
    w[11] = w[11] + emb_sha_s0(w[12]) + w[4] + emb_sha_s1(w[9]); rnd(K[27] + w[11]);
    constexpr uint32_t kS0_80 = (0x80000000u >> 7) ^ (0x80000000u >> 18) ^ (0x80000000u >> 3);
    w[12] = w[12] + kS0_80 + w[5] + emb_sha_s1(w[10]); rnd(K[28] + w[12]);
    w[13] = 0x80000000u + w[6] + emb_sha_s1(w[11]); rnd(K[29] + w[13]);
    constexpr uint32_t kS0_416 = ((416u >> 7) | (416u << 25)) ^ ((416u >> 18) | (416u << 14)) ^ (416u >> 3);
    w[14] = kS0_416 + w[7] + emb_sha_s1(w[12]); rnd(K[30] + w[14]);
    w[15] = f.c31 + w[8] + emb_sha_s1(w[13]); rnd(K[31] + w[15]);
    w[0] = f.c32 + w[9] + emb_sha_s1(w[14]); rnd(K[32] + w[0]);
    #pragma unroll
    for (int i = 33; i < 64; ++i) {
        uint32_t wi = w[i & 15] + emb_sha_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + emb_sha_s1(w[(i - 2) & 15]);
        w[i & 15] = wi;
        rnd(K[i] + wi);
    }
    out[0] = __byte_perm(0x6a09e667u + a, 0u, 0x0123u);
    out[1] = __byte_perm(0xbb67ae85u + b, 0u, 0x0123u);
    out[2] = __byte_perm(0x3c6ef372u + c, 0u, 0x0123u);
    out[3] = __byte_perm(0xa54ff53au + d, 0u, 0x0123u);
    out[4] = __byte_perm(0x510e527fu + e, 0u, 0x0123u);
    out[5] = __byte_perm(0x9b05688cu + ff, 0u, 0x0123u);
    out[6] = __byte_perm(0x1f83d9abu + g, 0u, 0x0123u);
    out[7] = __byte_perm(0x5be0cd19u + h, 0u, 0x0123u);
}
#endif
__device__ __forceinline__ void tma_load_cta(
    uint32_t dst, const CUtensorMap* map, int32_t c0, int32_t c1, uint32_t bar, uint64_t hint) {
    asm volatile(
        "cp.async.bulk.tensor.2d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
        "[%0], [%1, {%2, %3}], [%4], %5;"
        :: "r"(dst), "l"(map), "r"(c0), "r"(c1), "r"(bar), "l"(hint) : "memory");
}
__device__ __forceinline__ uint64_t desc_sw64(uint32_t smem_addr) {
    return (2ull << 62) | (32ull << 32) | (1ull << 16) | (uint64_t(smem_addr) >> 4);
}

template <size_t... I>
__device__ __forceinline__ void mma_64x256x32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_EMB_U8S8
#if TPOW_USE_SAT
    MMA_64x256x32_S32U8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32U8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

} // namespace detail

struct DigestInput {
    tpow::DigestMidstate mid;
    uint64_t first;
    uint32_t valid_b;
    uint32_t padded_b;
};

struct DeferredDigest {
    const DigestInput* input;
    uint32_t* partials;
    const uint32_t* bias;
    uint8_t* result;
};

constexpr int kRunUnits = 32;
constexpr int kRunPeriod = kRunUnits / 4;

__device__ __noinline__ void single_digest(const DigestInput* input, unsigned offset,
                                           const uint32_t* row, uint8_t* result) {
    alignas(16) uint8_t dig[16];
    tpow::unit_digest_512_mid(input->mid, input->first + offset, row, dig);
    reinterpret_cast<uint4*>(result)[offset] = *reinterpret_cast<const uint4*>(dig);
}

__device__ __forceinline__ void reduce_digest(const DeferredDigest& prev, unsigned run, unsigned phase,
                                             uint32_t (*sy)[132], unsigned lane) {
    constexpr unsigned readers = 128;
    const unsigned begin = run * kRunUnits;
    constexpr unsigned chunk = 4;
    const unsigned start = phase * chunk;
    uint4* src = reinterpret_cast<uint4*>(prev.partials) + (begin + start) * 128u;
    uint64_t policy;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    if (lane < readers) {
        uint4 readback[4];
        #pragma unroll 4
        for (unsigned word = 0; word < 4u; ++word) {
            const unsigned i = lane + word * readers;
            uint4& v = readback[word];
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src+i), "l"(policy) : "memory");
        }
        #pragma unroll 4
        for (unsigned word = 0; word < 4u; ++word) {
            const unsigned i = lane + word * readers;
            uint4 v = readback[word];
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                         :: "l"(src+i), "r"(0u), "l"(policy) : "memory");
            const uint32_t u = start + word, f = lane;
            const uint32_t slice = f >> 3, g = f & 7u;
            const uint32_t n = slice >> 2, e = slice & 3u;
            const uint32_t c0 = n * 8u + (e & 1u);
            const uint32_t q = detail::pack_top(
                v.x * kQMul + prev.bias[c0 + 0], v.y * kQMul + prev.bias[c0 + 2],
                v.z * kQMul + prev.bias[c0 + 4], v.w * kQMul + prev.bias[c0 + 6]);
            const uint32_t q_peer = __shfl_xor_sync(0xffffffffu, q, 8);
            if ((e & 1u) == 0u) {
                const uint32_t w0 = __byte_perm(q, q_peer, 0x5140);
                const uint32_t w1 = __byte_perm(q, q_peer, 0x7362);
                const uint32_t row_u = g + ((e >> 1) << 3);
                reinterpret_cast<uint2*>(&sy[u][0])[row_u * 4u + n] = make_uint2(w0, w1);
            }
        }
    }
    if (start + chunk != kRunUnits) return;
    asm volatile("barrier.sync 8, 128;" ::: "memory");
    if (lane < kRunUnits) {
        single_digest(prev.input, begin + lane, &sy[lane][0], prev.result);
    }
    // The following PRG strip's 128-thread barrier completes all reads
    // of sy before the next digest invocation. Last strip joins the cluster.
}

// Fused bundle b-1 head_digest + S.part zeroing executed exclusively by L0's idle WG2 (128T/CTA x 4 CTAs).
// Kept __noinline__ so WG0/WG1 keep zero register/spill impact (hidden_pipe_front_side R168/S0, wg2_fn S0).
// Phase 1 batches MLP units of coalesced LDG.E.NA.EF.128 -> quantize -> sy[U][132] in free SMEM.
// Phase 2 overlaps SHA-256 (ltid < U) with 100%-coalesced S.part zeroing on the remaining full warps.
template <int U, int MLP>
__device__ __noinline__ void wg2_digest_chunk(
    const DigestInput* __restrict__ din,
    uint32_t* __restrict__ part,
    const uint32_t* __restrict__ b5,
    uint8_t* __restrict__ out,
    uint32_t (*sy)[132],
    uint32_t u0,
    uint32_t ltid)
{
    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
    const uint32_t slice = ltid >> 3, g = ltid & 7u;
    const uint32_t n = slice >> 2, e = slice & 3u;
    const uint32_t c0 = n * 8u + (e & 1u);
    const uint32_t b0 = b5[c0 + 0u], b2 = b5[c0 + 2u], b4 = b5[c0 + 4u], b6 = b5[c0 + 6u];
    const uint32_t row_u = g + ((e >> 1) << 3);
    const uint32_t sy_idx = row_u * 4u + n;
    uint4* src_base = reinterpret_cast<uint4*>(part) + size_t(u0) * 128ull;
    uint4* src = src_base + ltid;
    static_assert(U % MLP == 0);
    #pragma unroll 1
    for (uint32_t u = 0; u < uint32_t(U); u += uint32_t(MLP)) {
        uint4 v[MLP];
        #pragma unroll
        for (int k = 0; k < MLP; ++k) {
            const uint4* p = src + size_t(u + k) * 128ull;
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                         : "=r"(v[k].x), "=r"(v[k].y), "=r"(v[k].z), "=r"(v[k].w) : "l"(p), "l"(ef_pol) : "memory");
        }
        #pragma unroll
        for (int k = 0; k < MLP; ++k) {
            const uint32_t q = detail::pack_top(
                v[k].x * kQMul + b0, v[k].y * kQMul + b2,
                v[k].z * kQMul + b4, v[k].w * kQMul + b6);
            const uint32_t q_peer = __shfl_xor_sync(0xffffffffu, q, 8);
            if ((e & 1u) == 0u) {
                const uint32_t w0 = __byte_perm(q, q_peer, 0x5140);
                const uint32_t w1 = __byte_perm(q, q_peer, 0x7362);
                reinterpret_cast<uint2*>(&sy[u + k][0])[sy_idx] = make_uint2(w0, w1);
            }
        }
    }
    asm volatile("barrier.sync 3, 128;" ::: "memory");
    constexpr uint32_t kZeroStart = (uint32_t(U) + 31u) & ~31u;
    constexpr uint32_t kZeroThreads = 128u - kZeroStart;
    if (ltid < uint32_t(U)) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(din->mid, din->first + u0 + ltid, &sy[ltid][0], dig);
        const uint4 d4 = *reinterpret_cast<const uint4*>(dig);
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(reinterpret_cast<uint4*>(out) + u0 + ltid),
                        "r"(d4.x), "r"(d4.y), "r"(d4.z), "r"(d4.w), "l"(ef_pol) : "memory");
    } else if (ltid >= kZeroStart) {
        const uint32_t ztid = ltid - kZeroStart;
        const uint32_t z0 = 0u;
        #pragma unroll 4
        for (uint32_t i = ztid; i < uint32_t(U) * 128u; i += kZeroThreads) {
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(src_base + i), "r"(z0), "r"(z0), "r"(z0), "r"(z0), "l"(ef_pol) : "memory");
        }
    }
    asm volatile("barrier.sync 3, 128;" ::: "memory");
}

template <int CN = 2>
constexpr int embed_panel_v4_smem_bytes() {
    constexpr int kXSlots = (TPOW_EMB_RING > 0) ? TPOW_EMB_RING : 2;
    return kXSlots * 128 * 64 + (16 / CN) * 256 * 64 + 256 + (16 / CN) * 1024;
}

// Keep eight W0 panels in each CTA. Stage X0 in two 8192-byte slots.
template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset, int Pages = 0>
__device__ __forceinline__ void
embed_panel_v4_body(
    const EmbedInput* __restrict__ input,
    const CUtensorMap* tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ y_panel,
    int M_rows,
    int M_tiles,
    int x0_row_base,
    uint32_t* produced, uint32_t* consumed, int feed_pair, DeferredDigest prev = {})
{
    using namespace detail;
    static_assert(CN == 2 && (Pages == 0 || Pages >= 2));
#if TPOW_EMB_RING > 0
    static_assert(TPOW_EMB_RING == 2 || TPOW_EMB_RING == 4);
    constexpr int kXSlots = TPOW_EMB_RING;
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t W_OFF = kXSlots * A;
    constexpr uint32_t BAR = W_OFF + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const int first = Pages ? feed_pair : blockIdx.x / CN, col = blockIdx.x % CN;
    const int stride = Pages ? 2 : gridDim.x / CN;
    if (first >= M_tiles) return;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full_bar = base + BAR, empty_bar = full_bar + 64, weights = empty_bar + 64;
    const int tid = threadIdx.x, wg = tid / 128, warp_in_wg = (tid / 32) & 3;
    const int gid = (tid & 31) >> 2, t = tid & 3;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        const uint32_t bv = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
        cached[j ^ 1] = bv;
    }
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kXSlots; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full_bar + s * 8) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;" :: "r"(empty_bar + s * 8) : "memory");
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + W_OFF + p * B, tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    uint32_t rem_full_base, rem_empty_base;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_full_base)  : "r"(full_bar),  "r"(col ^ 1));
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_empty_base) : "r"(empty_bar), "r"(col ^ 1));
    const int n_steps = (M_tiles - first + stride - 1) / stride;
    if (wg == 2) {
        const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
        const unsigned off = q * 32u;
        const unsigned sw_off = off ^ ((off >> 3) & 48u);
        uint32_t rem_smem_base;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_smem_base) : "r"(base + sw_off), "r"(col ^ 1));
#if TPOW_EMB_FASTPRG
        const FastPrgRegs fpr = make_fast_prg(*input);
#endif
        for (int step = 0; step < n_steps; ++step) {
            const int mt = Pages ? ((step / 3) * 6 + first * 3 + step % 3) : (first + step * stride);
            const unsigned slot = unsigned(step) & unsigned(kXSlots - 1);
            const unsigned phase = (unsigned(step) >> (kXSlots == 4 ? 2 : 1)) & 1u;
#if TPOW_EMB_FASTPRG
            if (step >= kXSlots) {
                if constexpr (Pages > 0 && TPOW_EMB_WG2_SLEEP != 0)
                    wait_parity(empty_bar + slot * 8, phase ^ 1u);
                else
                    wait_parity_short(empty_bar + slot * 8, phase ^ 1u);
            }
            const unsigned local = unsigned(x0_row_base + mt * BM) * 2u + q;
            uint32_t w[8]{};
            if (local < fpr.blocks) fast_prg_block(fpr, fpr.first + local, w);
#else
            if (step >= kXSlots) wait_parity(empty_bar + slot * 8, phase ^ 1u);
            const unsigned local = unsigned(x0_row_base + mt * BM) * 2u + q;
            uint32_t w[8]{};
            if (local < input->blocks) {
                tpow::prg_block_mid(input->mid, input->first + local, w);
                #pragma unroll
                for (auto& word : w) word = tpow::bswap32(word);
            }
#endif
#if TPOW_EMB_U8S8
            #pragma unroll
            for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
#endif
            const unsigned dst = slot * A + sw_off;
            *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
            *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
            const uint32_t remote = rem_smem_base + slot * A;
            const uint32_t rbar = rem_full_base + slot * 8;
            asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(rbar) : "memory");
            asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "r"(rbar) : "memory");
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync 3, 128;" ::: "memory");
            if (tid == 256) {
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 4096;"
                             :: "r"(full_bar + slot * 8) : "memory");
            }
            if constexpr (Pages) {
                if (prev.input && prev.input->valid_b != 0u) {
                    const unsigned run = (step / kRunPeriod) * 4u + 2u * first + col;
                    auto* sy = reinterpret_cast<uint32_t (*)[132]>(smem + BIAS_OFF + NC * 1024);
                    reduce_digest(prev, run, unsigned(step % kRunPeriod), sy, unsigned(tid - 256));
                }
            }
        }
    } else {
        wait_parity(weights, 0);
        constexpr uint64_t kDescHi = (2ull << 62) | (32ull << 32);
        for (int step = 0; step < n_steps; ++step) {
            const int mt = Pages ? ((step / 3) * 6 + first * 3 + step % 3) : (first + step * stride);
            const unsigned slot = unsigned(step) & unsigned(kXSlots - 1);
            const unsigned phase = (unsigned(step) >> (kXSlots == 4 ? 2 : 1)) & 1u;
            wait_parity(full_bar + slot * 8, phase);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

            // Each pair writes 384 rows in three steps. Step 1 straddles the
            // 192-row boundary. Wait for old rows before steps 0 and 1, then
            // publish newly completed rows after steps 1 and 2.
            if constexpr (Pages) {
                if (step >= 3 * Pages && step % 3 != 2) {
                    if (tid == 0) {
                        // Retry delay as in dadon fa7fc20d. Keep the first read immediate.
                        const uint32_t* credit = consumed + 4 * (step / 3 - Pages) + first * 2 + step % 3;
                        uint32_t done;
                        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                     : "=r"(done) : "l"(credit) : "memory");
                        while (done != 16u) {
                            asm volatile("nanosleep.u32 %0;" :: "n"(512u) : "memory");
                            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                         : "=r"(done) : "l"(credit) : "memory");
                        }
                    }
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                }
            }
            const int tile_out = Pages ? mt % (6 * (Pages ? Pages : 1)) : mt;
            const int r0 = tile_out * BM + wg * 64 + warp_in_wg * 16 + gid;
            int8_t* dst0 = y_panel
                + tpow_schedule::act_offset_64(unsigned(col * 2), unsigned(r0 & ~63))
                + wire::xvec<64>(unsigned(r0 & 63), unsigned(t));
            const uint32_t da_lo = __shfl_sync(0xffffffffu, ((base + slot * A + unsigned(wg) * 4096u) >> 4) | (1u << 16), 0);
            uint32_t db_lo = __shfl_sync(0xffffffffu, ((base + W_OFF) >> 4) | (1u << 16), 0);
            const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF);
            int p_lim = NC;
            asm("" : "+r"(p_lim));
            #pragma unroll 1
            for (int p = 0; p < p_lim; ++p) {
                const uint64_t da0 = kDescHi | uint64_t(da_lo);
                const uint64_t da2 = kDescHi | uint64_t(da_lo + 2u);
                const uint64_t db0 = kDescHi | uint64_t(db_lo);
                const uint64_t db2 = kDescHi | uint64_t(db_lo + 2u);
                db_lo += B >> 4;
                uint32_t c[128]{};
                if constexpr (ACC_OFFSET != 0u) {
                    #pragma unroll
                    for (auto& v : c) v = ACC_OFFSET;
                }
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                cute::warpgroup_arrive();
                mma_64x256x32(da0, db0, c, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
                mma_64x256x32(da2, db2, c, true,             std::make_index_sequence<128>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                #pragma unroll
                for (int g = 0; g < 4; ++g) {
                    int8_t* base_r0 = dst0 + (g >= 2 ? tpow_schedule::kActStride : 0u) + ((g & 1) ? 4096u : 0u);
                    uint32_t o0[4], o1[4];
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        uint4 z = reinterpret_cast<const uint4*>(b_tile + g * 64)[j * 4 + t];
                        const uint32_t b0 = z.y, b1 = z.x, b2 = z.w, b3 = z.z;
                        const int a = g * 32 + j * 8;
                        o0[j] = pack_top(c[a + 0] * kQMul + b0, c[a + 1] * kQMul + b1,
                                         c[a + 4] * kQMul + b2, c[a + 5] * kQMul + b3);
                        o1[j] = pack_top(c[a + 2] * kQMul + b0, c[a + 3] * kQMul + b1,
                                         c[a + 6] * kQMul + b2, c[a + 7] * kQMul + b3);
                    }
#if TPOW_EMB_NA == 2
                    uint64_t ypol0, ypol1;
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol0));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(ypol0) : "memory");
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol1));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(ypol1) : "memory");
#else
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]) : "memory");
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]) : "memory");
#endif
                }
                b_tile += 256;
                dst0 += 4u * tpow_schedule::kActStride;
            }
            if constexpr (Pages > 0 && TPOW_FRONT_PFENCE >= 1)
                asm volatile("fence.proxy.async.global;" ::: "memory");
            asm volatile("barrier.sync 4, 256;" ::: "memory");
            if (tid == 0) {
                if constexpr (Pages) {
                    if (step % 3 != 0)
                        asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                     :: "l"(produced + 4 * (step / 3) + first * 2 + step % 3 - 1) : "memory");
                }
                asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(empty_bar + slot * 8) : "memory");
                asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(rem_empty_base + slot * 8) : "memory");
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    return;
#else
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const int first = Pages ? feed_pair : blockIdx.x / CN, col = blockIdx.x % CN;
    const int stride = Pages ? 2 : gridDim.x / CN;
    if (first >= M_tiles) return;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + 16;
    const int tid = threadIdx.x, wg = tid / 128, warp_in_wg = tid / 32 % 4;
    const int gid = tid % 32 / 4, t = tid % 4;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        const uint32_t bv = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
#if TPOW_EMB_DIET
        cached[j ^ 1] = bv;
#else
        cached[j] = bv;
#endif
    }
    if (tid == 0) {
#if TPOW_EMB_DIET
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
#else
        #pragma unroll
        for (int j = 0; j < 3; ++j)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
#endif
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + 2 * A + p * B, tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }
    // Both remote shared arrays must exist before either warpgroup writes.
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    // Step -1 generates the first slot while the weight panels arrive.
    for (int mt = first - stride, step = -1; mt < M_tiles; mt += stride, ++step) {
        const unsigned slot = unsigned(step) & 1u;
        if (wg == 2) {
            if (mt + stride < M_tiles) {
                // Each of the two CTAs produces one half and delivers it
                // to both consumers. The leader is independent of the current WGMMA.
                const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
                const unsigned local = unsigned(x0_row_base + (mt + stride) * BM) * 2u + q;
                uint32_t w[8]{};
                if (local < input->blocks) {
                    tpow::prg_block_mid(input->mid, input->first + local, w);
                    #pragma unroll
                    for (auto& word : w) word = tpow::bswap32(word);
                }
#if TPOW_EMB_U8S8
                #pragma unroll
                for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
#endif
                const unsigned off = q * 32u;
                const unsigned dst = (slot ^ 1u) * A + (off ^ ((off >> 3) & 48u));
                *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
                *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
                uint32_t remote;
                asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(base + dst), "r"(col ^ 1));
                asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]) : "memory");
                asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]) : "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            }
        } else if (step < 0) {
            wait_parity(weights, 0);
        } else {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
#if TPOW_EMB_DIET
            const int r0 = mt * BM + wg * 64 + warp_in_wg * 16 + gid;
            // 64-bit byte offset supports contiguous multi-grid layer-batched buffers (> 4 GiB).
            int8_t* dst0 = y_panel
                + tpow_schedule::act_offset_64(unsigned(col * 2), unsigned(r0 & ~63))
                + wire::xvec<64>(unsigned(r0 & 63), unsigned(t));
            const uint32_t da_lo = __shfl_sync(0xffffffffu, ((base + slot * A + unsigned(wg) * 4096u) >> 4) | (1u << 16), 0);
            uint32_t db_lo = __shfl_sync(0xffffffffu, ((base + 2u * A) >> 4) | (1u << 16), 0);
            constexpr uint64_t kDescHi = (2ull << 62) | (32ull << 32);
            const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF);
            int p_lim = NC;
            asm("" : "+r"(p_lim));
            #pragma unroll 1
            for (int p = 0; p < p_lim; ++p) {
                const uint64_t da0 = kDescHi | uint64_t(da_lo);
                const uint64_t da2 = kDescHi | uint64_t(da_lo + 2u);
                const uint64_t db0 = kDescHi | uint64_t(db_lo);
                const uint64_t db2 = kDescHi | uint64_t(db_lo + 2u);
                db_lo += B >> 4;
                uint32_t c[128]{};
                if constexpr (ACC_OFFSET != 0u) {
                    #pragma unroll
                    for (auto& v : c) v = ACC_OFFSET;
                }
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                cute::warpgroup_arrive();
                mma_64x256x32(da0, db0, c, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
                mma_64x256x32(da2, db2, c, true,             std::make_index_sequence<128>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                #pragma unroll
                for (int g = 0; g < 4; ++g) {
                    int8_t* base_r0 = dst0 + (g >= 2 ? tpow_schedule::kActStride : 0u) + ((g & 1) ? 4096u : 0u);
                    uint32_t o0[4], o1[4];
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        uint4 z = reinterpret_cast<const uint4*>(b_tile + g * 64)[j * 4 + t];
                        const uint32_t b0 = z.y, b1 = z.x, b2 = z.w, b3 = z.z;
                        const int a = g * 32 + j * 8;
                        o0[j] = pack_top(c[a + 0] * kQMul + b0, c[a + 1] * kQMul + b1,
                                         c[a + 4] * kQMul + b2, c[a + 5] * kQMul + b3);
                        o1[j] = pack_top(c[a + 2] * kQMul + b0, c[a + 3] * kQMul + b1,
                                         c[a + 6] * kQMul + b2, c[a + 7] * kQMul + b3);
                    }
#if TPOW_EMB_NA == 2
                    uint64_t ypol0, ypol1;
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol0));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(ypol0) : "memory");
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol1));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(ypol1) : "memory");
#else
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]) : "memory");
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]) : "memory");
#endif
                }
                b_tile += 256;
                dst0 += 4u * tpow_schedule::kActStride;
            }
#else
        uint64_t da = desc_sw64(base + slot * A + wg * 4096);
        #pragma unroll 1
        for (int p = 0; p < NC; ++p) {
            uint64_t db = desc_sw64(base + 2 * A + p * B);
            int nt = p * CN + col;
            uint32_t c[128]{};
            if constexpr (ACC_OFFSET != 0u) {
                #pragma unroll
                for (auto& v : c) v = ACC_OFFSET;
            }
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            mma_64x256x32(da + 0, db + 0, c, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
            mma_64x256x32(da + 2, db + 2, c, true,             std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);

            const int r0 = mt * BM + wg * 64 + warp_in_wg * 16 + gid;
            const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF) + (nt / CN) * 256;

            // Keep the public parent's adjacent 128-channel panels within each strip.
            // 64-bit byte offset supports contiguous multi-grid layer-batched buffers (> 4 GiB).
            int8_t* p0_r0 = y_panel + tpow_schedule::act_offset_64(unsigned(nt * 2), unsigned(r0 & ~63));
            int8_t* p1_r0 = p0_r0 + tpow_schedule::kActStride;

            #pragma unroll
            for (int g = 0; g < 4; ++g) {
                uint2 bp[8];
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    uint4 z = reinterpret_cast<const uint4*>(b_tile + g * 64)[j * 4 + t];
                    bp[2*j] = make_uint2(z.x, z.y);
                    bp[2*j+1] = make_uint2(z.z, z.w);
                }
                int8_t* base_r0 = (g < 2 ? p0_r0 : p1_r0) + wire::xvec<64>(r0&63,(g%2)*4+t);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    uint32_t p[16];
                    #pragma unroll
                    for (int j = 0; j < 8; ++j) {
                        int a = g * 32 + j * 4 + i * 2;
                        p[j * 2]     = c[a]     * kQMul + bp[j].x;
                        p[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
                    }
                    uint32_t o0 = pack_top(p[0],  p[1],  p[2],  p[3]);
                    uint32_t o1 = pack_top(p[4],  p[5],  p[6],  p[7]);
                    uint32_t o2 = pack_top(p[8],  p[9],  p[10], p[11]);
                    uint32_t o3 = pack_top(p[12], p[13], p[14], p[15]);
                    {
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(base_r0 + i * 512), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                    }
                }
            }
        }
#endif
        }
        // Consumers finish the old slot and the producer publishes the other.
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
#endif
}

template <int CN = 2>
constexpr int embed_panel_v4_kchunk_smem_bytes() {
    // 6 X0 tile slots (2 double-buffered 3-tile strips = 48 KiB) + 8 W0 panels (128 KiB) + mbar/bias.
    return 6 * 128 * 64 + (16 / CN) * 256 * 64 + 256 + (16 / CN) * 1024;
}

// K-chunked online L0 feeder for Front=true L0 -> X1_ring -> L1.
// Produces each 384-row strip (3 x 128-row X0 tiles) in KChunks channel chunks aligned
// with L1's KREUSE order (even strip ascending, odd strip descending), shrinking X1_ring
// from 6.0 MiB to KSlots * (768 * 4096 / KChunks) (2.25 MiB at KChunks=4, KSlots=3).
template <int CN = 2, uint32_t ACC_OFFSET = 0u, int KChunks = 4, int KSlots = 3>
__device__ __forceinline__ void
embed_panel_v4_body_kchunk(
    const EmbedInput* __restrict__ input,
    const CUtensorMap* tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ y_panel,
    int /*M_rows*/,
    int n_strips,
    int x0_row_base,
    uint32_t* produced, uint32_t* consumed, int feed_pair,
    DeferredDigest prev = {})
{
    using namespace detail;
    static_assert(CN == 2 && (KChunks == 2 || KChunks == 4) && KSlots >= 2 && KSlots <= 4);
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr int kXSlots = 6;
    constexpr unsigned kPPerChunk = unsigned(NC) / unsigned(KChunks);
    constexpr unsigned kChunkPanels = 32u / unsigned(KChunks);
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t W_OFF = kXSlots * A;
    constexpr uint32_t BAR = W_OFF + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_kchunk_smem_bytes<CN>());

    const int first = feed_pair, col = blockIdx.x % CN;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full_bar = base + BAR, empty_bar = full_bar + 64, weights = empty_bar + 64;
    const int tid = threadIdx.x, wg = tid / 128, warp_in_wg = (tid / 32) & 3;
    const int gid = (tid & 31) >> 2, t = tid & 3;

    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        const uint32_t bv = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
        cached[j ^ 1] = bv;
    }
    if (tid == 0) {
        #pragma unroll
        for (int sb = 0; sb < 2; ++sb) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full_bar + sb * 8) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;" :: "r"(empty_bar + sb * 8) : "memory");
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + W_OFF + p * B, tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    uint32_t rem_full_base, rem_empty_base;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_full_base)  : "r"(full_bar),  "r"(col ^ 1));
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_empty_base) : "r"(empty_bar), "r"(col ^ 1));

    if (wg == 2) {
#if TPOW_WG2_DIG_MODE > 0
        const bool do_dig = (prev.input != nullptr) && (prev.input->valid_b != 0u);
        auto* dig_sy = reinterpret_cast<uint32_t(*)[132]>(smem + ((embed_panel_v4_kchunk_smem_bytes<CN>() + 127) & ~127));
        const uint32_t ltid = uint32_t(tid - 256);
#if TPOW_WG2_DIG_MODE == 1
        const uint32_t dig_cta_base = uint32_t((first << 1) | col) * 25344u;
#endif
#endif
        const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
        const unsigned off = q * 32u;
        const unsigned sw_off = off ^ ((off >> 3) & 48u);
        uint32_t rem_smem_base;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_smem_base) : "r"(base + sw_off), "r"(col ^ 1));
        const FastPrgRegs fpr = make_fast_prg(*input);
        for (int s = 0; s < n_strips; ++s) {
            const unsigned sb = unsigned(s) & 1u;
            const unsigned ph = (unsigned(s) >> 1) & 1u;
            if (s >= 2) {
                if constexpr (TPOW_EMB_WG2_SLEEP != 0)
                    wait_parity(empty_bar + sb * 8, ph ^ 1u);
                else
                    wait_parity_short(empty_bar + sb * 8, ph ^ 1u);
            }
            const uint32_t rbar = rem_full_base + sb * 8;
            #pragma unroll 1
            for (int m = 0; m < 3; ++m) {
                const int mt = s * 6 + first * 3 + m;
                const unsigned slot = sb * 3u + unsigned(m);
                const unsigned local = unsigned(x0_row_base + mt * BM) * 2u + q;
                uint32_t w[8]{};
                if (local < fpr.blocks) fast_prg_block(fpr, fpr.first + local, w);
#if TPOW_EMB_U8S8
                #pragma unroll
                for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
#endif
                const unsigned dst = slot * A + sw_off;
                *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
                *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
                const uint32_t remote = rem_smem_base + slot * A;
                asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                             :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(rbar) : "memory");
                asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                             :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "r"(rbar) : "memory");
            }
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync 3, 128;" ::: "memory");
            if (tid == 256) {
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 12288;"
                             :: "r"(full_bar + sb * 8) : "memory");
            }
#if TPOW_WG2_DIG_MODE == 1
            if (do_dig) {
                constexpr int kU = TPOW_WG2_DIG_U;
                static_assert(kU == 12 || kU == 24 || kU == 32 || kU == 48 || kU == 64);
                if constexpr (kU == 12) {
                    wg2_digest_chunk<12, TPOW_WG2_DIG_MLP>(
                        prev.input, prev.partials, prev.bias, prev.result, dig_sy, dig_cta_base + uint32_t(s) * 12u, ltid);
                } else if constexpr (kU == 24) {
                    if ((s & 1) == 1) {
                        wg2_digest_chunk<24, TPOW_WG2_DIG_MLP>(
                            prev.input, prev.partials, prev.bias, prev.result, dig_sy, dig_cta_base + uint32_t(s >> 1) * 24u, ltid);
                    }
                } else if constexpr (kU == 32) {
                    const int r8 = s & 7;
                    if (r8 == 2 || r8 == 5 || r8 == 7) {
                        const uint32_t ci = uint32_t(s >> 3) * 3u + (r8 == 2 ? 0u : (r8 == 5 ? 1u : 2u));
                        wg2_digest_chunk<32, TPOW_WG2_DIG_MLP>(
                            prev.input, prev.partials, prev.bias, prev.result, dig_sy, dig_cta_base + ci * 32u, ltid);
                    }
                } else if constexpr (kU == 48) {
                    if ((s & 3) == 3) {
                        const uint32_t ci = uint32_t(s >> 2);
                        wg2_digest_chunk<48, TPOW_WG2_DIG_MLP>(
                            prev.input, prev.partials, prev.bias, prev.result, dig_sy, dig_cta_base + ci * 48u, ltid);
                    }
                } else if constexpr (kU == 64) {
                    const int r16 = s & 15;
                    if (r16 == 5 || r16 == 10 || r16 == 15) {
                        const uint32_t ci = uint32_t(s >> 4) * 3u + (r16 == 5 ? 0u : (r16 == 10 ? 1u : 2u));
                        wg2_digest_chunk<64, TPOW_WG2_DIG_MLP>(
                            prev.input, prev.partials, prev.bias, prev.result, dig_sy, dig_cta_base + ci * 64u, ltid);
                    }
                }
            }
#endif
        }
    } else {
        wait_parity(weights, 0);
        constexpr uint64_t kDescHi = (2ull << 62) | (32ull << 32);
        constexpr uint32_t kSlotBytes32 = 2u * uint32_t(kChunkPanels) * uint32_t(tpow_schedule::kActStride);
        const uint32_t r_wg_off = unsigned(wg * 64 + warp_in_wg * 16 + gid);
        const uint32_t base_off32 = (uint32_t(first) * uint32_t(kChunkPanels) + uint32_t(col * 2)) * uint32_t(tpow_schedule::kActStride)
                                  + (r_wg_off & ~63u) * 128u + uint32_t(wire::xvec<64>(r_wg_off & 63u, unsigned(t)));

        for (int s = 0; s < n_strips; ++s) {
            const unsigned sb = unsigned(s) & 1u;
            const unsigned ph = (unsigned(s) >> 1) & 1u;
            wait_parity(full_bar + sb * 8, ph);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

            #pragma unroll 1
            for (unsigned c = 0u; c < unsigned(KChunks); ++c) {
                const unsigned gc = unsigned(s) * unsigned(KChunks) + c;
                if (gc >= unsigned(KSlots)) {
                    if (tid == 0) {
                        const uint32_t* cp = consumed + 2u * (gc - unsigned(KSlots)) + unsigned(first);
                        uint32_t done;
                        if constexpr (TPOW_EMB_CONS_NS > 0u) {
                            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(done) : "l"(cp) : "memory");
                            while (done != 32u) {
                                asm volatile("nanosleep.u32 %0;" :: "n"(TPOW_EMB_CONS_NS) : "memory");
                                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(done) : "l"(cp) : "memory");
                            }
                        } else {
                            do {
                                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(done) : "l"(cp) : "memory");
                            } while (done != 32u);
                        }
                    }
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                }
                const unsigned rslot = (KSlots == 2) ? (gc & 1u) : ((KSlots == 4) ? (gc & 3u) : (gc % unsigned(KSlots)));
                const unsigned p_base = (s & 1) ? (unsigned(NC) - (c + 1u) * kPPerChunk) : (c * kPPerChunk);
                int8_t* slot_base = y_panel + (rslot * kSlotBytes32 + base_off32);

                int m_lim = 3;
                asm("" : "+r"(m_lim));
                #pragma unroll 1
                for (int m = 0; m < m_lim; ++m) {
                    const uint32_t da_lo = __shfl_sync(0xffffffffu, ((base + (sb * 3u + unsigned(m)) * A + unsigned(wg) * 4096u) >> 4) | (1u << 16), 0);
                    uint32_t db_lo = __shfl_sync(0xffffffffu, ((base + W_OFF + p_base * B) >> 4) | (1u << 16), 0);
                    const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF) + p_base * 256u;
                    int8_t* dst0 = slot_base + size_t(m * 128) * 128ull;

                    int lp_lim = int(kPPerChunk);
                    asm("" : "+r"(lp_lim));
                    #pragma unroll 1
                    for (int lp = 0; lp < lp_lim; ++lp) {
                        const uint64_t da0 = kDescHi | uint64_t(da_lo);
                        const uint64_t da2 = kDescHi | uint64_t(da_lo + 2u);
                        const uint64_t db0 = kDescHi | uint64_t(db_lo);
                        const uint64_t db2 = kDescHi | uint64_t(db_lo + 2u);
                        db_lo += B >> 4;
                        uint32_t acc[128]{};
                        if constexpr (ACC_OFFSET != 0u) {
                            #pragma unroll
                            for (auto& v : acc) v = ACC_OFFSET;
                        }
                        #pragma unroll
                        for (auto& v : acc) cute::warpgroup_fence_operand(v);
                        cute::warpgroup_arrive();
                        mma_64x256x32(da0, db0, acc, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
                        mma_64x256x32(da2, db2, acc, true,             std::make_index_sequence<128>{});
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<0>();
                        #pragma unroll
                        for (auto& v : acc) cute::warpgroup_fence_operand(v);

                        #pragma unroll
                        for (int g = 0; g < 4; ++g) {
                            int8_t* base_r0 = dst0 + (g >= 2 ? tpow_schedule::kActStride : 0u) + ((g & 1) ? 4096u : 0u);
                            uint32_t o0[4], o1[4];
                            #pragma unroll
                            for (int j = 0; j < 4; ++j) {
                                uint4 z = reinterpret_cast<const uint4*>(b_tile + g * 64)[j * 4 + t];
                                const uint32_t b0 = z.y, b1 = z.x, b2 = z.w, b3 = z.z;
                                const int a = g * 32 + j * 8;
                                o0[j] = pack_top(acc[a + 0] * kQMul + b0, acc[a + 1] * kQMul + b1,
                                                 acc[a + 4] * kQMul + b2, acc[a + 5] * kQMul + b3);
                                o1[j] = pack_top(acc[a + 2] * kQMul + b0, acc[a + 3] * kQMul + b1,
                                                 acc[a + 6] * kQMul + b2, acc[a + 7] * kQMul + b3);
                            }
                            uint64_t ypol0, ypol1;
                            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol0));
                            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                         :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(ypol0) : "memory");
                            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol1));
                            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                         :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(ypol1) : "memory");
                        }
                        b_tile += 256;
                        dst0 += 4u * tpow_schedule::kActStride;
                    }
                }
                if constexpr (TPOW_FRONT_PFENCE >= 1) asm volatile("fence.proxy.async.global;" ::: "memory");
                asm volatile("barrier.sync 4, 256;" ::: "memory");
                if (tid == 0) {
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                 :: "l"(produced + 2u * gc + unsigned(first)) : "memory");
                }
            }
            if (tid == 0) {
                asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(empty_bar + sb * 8) : "memory");
                asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(rem_empty_base + sb * 8) : "memory");
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset, int Pages = 0>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
embed_panel_v4_kernel(
    const EmbedInput* __restrict__ input,
    const __grid_constant__ CUtensorMap tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ y_panel,
    int M_rows,
    int M_tiles,
    int x0_row_base,
    uint32_t* produced, uint32_t* consumed)
{
    embed_panel_v4_body<CN, ACC_OFFSET, Pages>(input, &tmap_w0, b0_adj, y_panel, M_rows, M_tiles,
                                                x0_row_base, produced, consumed, int(blockIdx.x / CN));
}

template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset>
struct CachedEmbedPanelV4Op {
    static constexpr int kSmemBytes = embed_panel_v4_smem_bytes<CN>();

    const EmbedInput* input = nullptr;
    CUtensorMap tmap_w0{};
    const uint32_t* b0_adj = nullptr;
    int8_t* y_panel = nullptr;
    int M_rows = 0;
    int n_pairs = 0;

    // The X0 descriptor covers all kBundle slices.
    int init(int M_rows_per_grid, int total_x0_rows,
             const int8_t* x0_ptr, const int8_t* w0_ptr,
             const uint32_t* b0_adj_ptr, int8_t* y_panel_ptr, int sm_count) {
        M_rows = M_rows_per_grid;
        b0_adj = b0_adj_ptr;
        y_panel = y_panel_ptr;
        input = reinterpret_cast<const EmbedInput*>(x0_ptr);
        if (detail::make_tmap_sw64(&tmap_w0, w0_ptr, 64, 4096,                    64, 256) != 0) return -1;

        auto kern = embed_panel_v4_kernel<CN, ACC_OFFSET>;
        if (cudaFuncSetAttribute(kern, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmemBytes) != cudaSuccess) {
            return -1;
        }
        n_pairs = sm_count / CN;
        return (n_pairs > 0) ? 0 : -1;
    }

    int run_pairs(cudaStream_t stream, int pairs, int x0_row_base = 0, int active_rows = -1) const {
        const int mr = (active_rows > 0) ? active_rows : M_rows;
        if (mr % 128 || pairs <= 0) return -1;
        const int mt = mr / 128;
        embed_panel_v4_kernel<CN, ACC_OFFSET>
            <<<dim3(unsigned(pairs * CN), 1u, 1u), 384, kSmemBytes, stream>>>(
                input, tmap_w0, b0_adj, y_panel, mr, mt, x0_row_base, nullptr, nullptr);
        return (cudaGetLastError() == cudaSuccess) ? 0 : -1;
    }

    int run(cudaStream_t stream, int x0_row_base = 0, int active_rows = -1) const {
        return run_pairs(stream, n_pairs, x0_row_base, active_rows);
    }
};

} // namespace tpow_embed_v4
