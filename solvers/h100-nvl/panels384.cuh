#pragma once
#include "panels384.h"
#ifndef TPOW_PANELS384_OPT
#define TPOW_PANELS384_OPT 1
#endif
namespace panels384 {
static_assert(bytes <= kSmem && (tpow_schedule::kTilesPerBlock % 2 == 0));
constexpr size_t plane = 4096ull * 4096ull;

// One 4 KiB page per CTA across all 4 hidden layers (w1..w4 -> contiguous 64 MiB out).
__global__ void __launch_bounds__(256)
pack(const int8_t* __restrict__ w1, const int8_t* __restrict__ w2,
     const int8_t* __restrict__ w3, const int8_t* __restrict__ w4,
     int8_t* __restrict__ out) {
    const u layer = blockIdx.y;
    const int8_t* in = (layer == 0u) ? w1 : ((layer == 1u) ? w2 : ((layer == 2u) ? w3 : w4));
    const u a = blockIdx.x * 4096u + threadIdx.x * 16u;
    *reinterpret_cast<uint4*>(out + size_t(layer) * plane + a) =
        *reinterpret_cast<const uint4*>(in + packed_source(a));
}

__device__ __forceinline__ void send(u dst, const int8_t* src, u bar, u len, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::"
                 "cache_hint [%0],[%1],%5,[%2],%3,%4;" ::"r"(dst),
                 "l"(src), "r"(bar), "h"(mask), "l"(policy), "r"(len)
                 : "memory");
}
template <u Slots, bool Head>
__device__ __forceinline__ void issue_tile(u base, u b, const Place& f, u i, u t, const int8_t* x, const int8_t* w,
                                           const uint32_t* bias, uint64_t hot, uint64_t cold, const uint8_t* w5p) {
    const Tile<Slots, Head> g(f, i, t);
    const u bar = base + barriers + g.a * 8;
    if (i || t >= Slots) wait_empty(base + retired + g.a * 8, 1 ^ g.parity);
    const u fifth_bytes = Head && need5(b, i, t) ? 4096 : 0;
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" ::"r"(bar),
                 "r"(g.count + fifth_bytes)
                 : "memory");
    if (fifth_bytes)
        asm volatile(
            "cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0],[%1],4096,[%2];" ::"r"(
                base + w5off(f.bank)),
            "l"(w5p + 4096 * f.column), "r"(bar)
            : "memory");
    if (g.loadB) {
        asm volatile(
            "cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0],[%1],512,[%2];" ::"r"(
                base + store + f.bank * 512),
            "l"(bias + 128 * f.column), "r"(bar)
            : "memory");
    }
    if (supplies_x(b)) {
        send(base + g.destX() + segment(b) * 12288, x + xaddr(f, g.p, segment(b) * 2), bar,
             g.loadX ? 12288 : 16, recipients(b), cold);
    } else
        send(base + g.destW(), w + waddr(f, g.p), bar, g.loadW ? 16384 : 16, recipients(b), hot);
}
template <u Slots, bool Head>
__device__ __forceinline__ void issue(u base, u b, u i, u t, const int8_t* x, const int8_t* w,
                                      const uint32_t* bias, uint64_t hot, uint64_t cold, const uint8_t* w5p) {
    const Place f = place<Slots, Head>(b, i);
    issue_tile<Slots, Head>(base, b, f, i, t, x, w, bias, hot, cold, w5p);
}
__device__ __forceinline__ void retire(u peer, u slot) {
    const u tid = threadIdx.x;
    if ((tid & 127) >= 32) return;
    const u gate = 6 + slot;
    if (tid >= 128) {
        asm volatile("barrier.arrive %0,96;" ::"r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0,96;" ::"r"(gate) : "memory");
    if (tid < 5)
        asm volatile("mbarrier.arrive.shared::cluster.b64 _,[%0];" ::"r"(peer + 8 * slot) : "memory");
}
__device__ __forceinline__ void finish(uint32_t* c, uint32_t* next, int8_t* out, const uint32_t* bias,
                                       u lane) {
    const u tid = lane & 127, r = (tid / 32) * 16 + (tid % 32) / 4;
#if TPOW_PANELS384_OPT
    int8_t* dst0 = out + wire::xvec<64>(r, tid & 3u);
#pragma unroll
    for (int half_col = 0; half_col < 2; ++half_col) {
        uint2 bp[8];
#pragma unroll
        for (int j = 0; j < 8; ++j) {
            bp[j] = *reinterpret_cast<const uint2*>(bias + half_col * 64 + j * 8 + (tid & 3) * 2);
        }
#pragma unroll
        for (int row_half = 0; row_half < 2; ++row_half) {
            const int g = row_half * 2 + half_col;
            int8_t* dst_g = dst0 + row_half * 24576u + half_col * 4096u;
#pragma unroll
            for (int i = 0; i < 2; ++i) {
                uint32_t pv[16];
#pragma unroll
                for (int j = 0; j < 8; ++j) {
                    const int k = g * 32 + j * 4 + i * 2;
                    pv[j * 2] = c[k] * tpow::Q_MUL + bp[j].x;
                    pv[j * 2 + 1] = c[k + 1] * tpow::Q_MUL + bp[j].y;
                    asm volatile("mov.b32 %0,%2; mov.b32 %1,%2;"
                                 : "=r"(next[k]), "=r"(next[k + 1])
                                 : "n"(kOffset));
                }
                uint4 h = make_uint4(pack_top(pv[0], pv[1], pv[2], pv[3]),
                                     pack_top(pv[4], pv[5], pv[6], pv[7]),
                                     pack_top(pv[8], pv[9], pv[10], pv[11]),
                                     pack_top(pv[12], pv[13], pv[14], pv[15]));
                asm volatile("st.global.cs.v4.u32 [%0],{%1,%2,%3,%4};"
                             :: "l"(dst_g + i * 512), "r"(h.x), "r"(h.y), "r"(h.z), "r"(h.w)
                             : "memory");
            }
        }
    }
#else
#pragma unroll
    for (int g = 0; g < 4; g++) {
        uint32_t v[2][16];
#pragma unroll
        for (int j = 0; j < 8; j++) {
            const uint2 q = *reinterpret_cast<const uint2*>(bias + (g % 2) * 64 + j * 8 + (tid & 3) * 2);
#pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int k = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[k] * tpow::Q_MUL + q.x;
                v[i][j * 2 + 1] = c[k + 1] * tpow::Q_MUL + q.y;
                asm volatile("mov.b32 %0,%2; mov.b32 %1,%2;"
                             : "=r"(next[k]), "=r"(next[k + 1])
                             : "n"(kOffset));
            }
        }
#pragma unroll
        for (int i = 0; i < 2; i++) {
            const u* z = v[i];
            uint4 h = make_uint4(pack_top(z[0], z[1], z[2], z[3]), pack_top(z[4], z[5], z[6], z[7]),
                                 pack_top(z[8], z[9], z[10], z[11]), pack_top(z[12], z[13], z[14], z[15]));
            const u offset = (g / 2) * 24576 + wire::xvec<64>(r, g % 2 * 4 + tid % 4) + i * 512;
            asm volatile("st.global.cs.v4.u32 [%0],{%1,%2,%3,%4};" ::"l"(out + offset), "r"(h.x), "r"(h.y),
                         "r"(h.z), "r"(h.w)
                         : "memory");
        }
    }
#endif
}
struct HeadRow {
    uint32_t a[4][4];
};
__device__ __forceinline__ void q128(uint32_t* c, const uint32_t* bias, HeadRow& out, u t) {
#pragma unroll
    for (int k = 0; k < 4; k++) {
        uint32_t v[2][8];
#pragma unroll
        for (int jj = 0; jj < 4; jj++) {
            const uint2 b = *reinterpret_cast<const uint2*>(bias + k * 32 + jj * 8 + t * 2);
#pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[k * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[k * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
            }
        }
        out.a[k][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        out.a[k][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        out.a[k][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        out.a[k][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }
}
__device__ __forceinline__ void mac5(const HeadRow& x, u addr, u* h) {
#pragma unroll
    for (int j = 0; j < 16; j++)
        cute::warpgroup_fence_operand(h[j]);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
#pragma unroll
    for (int k = 0; k < 4; k++) {
        using namespace cute::SM90::GMMA;
        auto w = wire::descriptor_high<128>() | (1u << 16) | (addr >> 4) | (k * 2);
#if TPOW_USE_SAT
        MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            x.a[k][0], x.a[k][1], x.a[k][2], x.a[k][3], w, h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15], k ? ScaleOut::One : ScaleOut::Zero);
    }
#endif
    cute::warpgroup_commit_batch();
}
__device__ __forceinline__ void stash5(u* h, u lane, u shared) {
#pragma unroll
    for (int i = 0; i < 16; ++i)
        cute::warpgroup_fence_operand(h[i]);
#pragma unroll
    for (int i = 0; i < 4; i++) {
        const u id = out_vector(lane, i);
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};" ::"r"(shared + id * 16), "r"(h[4 * i]),
                     "r"(h[4 * i + 1]), "r"(h[4 * i + 2]), "r"(h[4 * i + 3])
                     : "memory");
    }
}
__device__ __forceinline__ void project(Place f, u* c, u* part, const u* bias, u wg, u w5, u stage, u* next) {
    const u lane = threadIdx.x & 127;
#if TPOW_PANELS384_OPT
    HeadRow a0, a1;
    u v0[16], v1[16];
#ifdef __CUDA_ARCH__
#pragma unroll
    for (int j = 0; j < 16; ++j) asm volatile("" : "=r"(v0[j]));
#else
    for (int j = 0; j < 16; ++j) v0[j] = 0;
#endif
    q128(c, bias, a0, lane & 3u);
    mac5(a0, w5, v0);
#ifdef __CUDA_ARCH__
#pragma unroll
    for (int j = 0; j < 16; ++j) asm volatile("" : "=r"(v1[j]));
#else
    for (int j = 0; j < 16; ++j) v1[j] = 0;
#endif
    q128(c + 64, bias, a1, lane & 3u);
    mac5(a1, w5, v1);

    cute::warpgroup_wait<1>();
    const u low = stage + wg * 8192;
    stash5(v0, lane, low);
#pragma unroll
    for (int k = 64; k < 128; ++k) {
        asm volatile("mov.b32 %0, %1;" : "=r"(next[k]) : "n"(kOffset));
    }

    cute::warpgroup_wait<0>();
    stash5(v1, lane, low + 24576);
    asm volatile("fence.proxy.async.shared::cta; barrier.sync %0,128;" ::"r"(wg + 1) : "memory");
    if (!lane) {
        auto* dst = part + part_index(f.strip, wg, 0);
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0],[%1],8192;\n"
                     "cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%2],[%3],8192;\n"
                     "cp.async.bulk.commit_group;"
                     ::"l"(dst), "r"(low), "l"(dst + 6144), "r"(low + 24576) : "memory");
    }
#pragma unroll
    for (int k = 0; k < 64; ++k) {
        asm volatile("mov.b32 %0, %1;" : "=r"(next[k]) : "n"(kOffset));
    }
    if (!lane) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
    __syncwarp();
#else
    (void)next;
    HeadRow a[2];
    u values[2][16]{};
    q128(c, bias, a[0], lane % 4);
    mac5(a[0], w5, values[0]);
    q128(c + 64, bias, a[1], lane % 4);
    mac5(a[1], w5, values[1]);
    cute::warpgroup_wait<0>();
    const u low = stage + wg * 8192;
    stash5(values[0], lane, low);
    stash5(values[1], lane, low + 24576);
    asm volatile("fence.proxy.async.shared::cta; barrier.sync %0,128;" ::"r"(wg + 1) : "memory");
    if (!lane) {
        auto* dst = part + part_index(f.strip, wg, 0);
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0],[%1],8192;"
                     "cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%2],[%3],8192;"
                     "cp.async.bulk.commit_group; cp.async.bulk.wait_group.read 0;" ::"l"(dst),
                     "r"(low), "l"(dst + 6144), "r"(low + 24576)
                     : "memory");
    }
    asm volatile("barrier.sync %0,128;" ::"r"(wg + 1) : "memory");
#endif
}

template <u Slots, bool Head>
__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
    hidden(const int8_t* __restrict__ x, const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* __restrict__ y, const uint2* __restrict__ packed5, uint32_t* __restrict__ part, unsigned) {
    const auto* w5p = reinterpret_cast<const uint8_t*>(packed5);
    static_assert(TPOW_X_SWIZZLE == 64 && TPOW_W_SWIZZLE == 32 && tpow_schedule::kActRows == 384);
    extern __shared__ __align__(1024) unsigned char storage[];
    const u base = __cvta_generic_to_shared(storage);
    const u b = blockIdx.x, tid = threadIdx.x, wg = __shfl_sync(0xffffffff, tid / 128, 0);
    if (!tid) {
#pragma unroll
        for (u s = 0; s < Slots; s++) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0],1;" ::"r"(base + barriers + 8 * s));
            asm volatile("mbarrier.init.shared::cta.b64 [%0],%1;" ::"r"(base + retired + 8 * s),
                         "r"(population(b)));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::
                     : "memory");
    auto* cached = reinterpret_cast<const uint32_t*>(storage + store);
    u leader;
    asm volatile("{ .reg .pred p; elect.sync _|p,0xffffffff; selp.b32 %0,1,0,p; }" : "=r"(leader));
    const bool owner = tid < 32 && leader;
    const u peer = map_peer(base + retired, distributor(b, tid));
    uint64_t cold, hot;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0,1.0;" : "=l"(cold));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0,1.0;" : "=l"(hot));
    constexpr u iterations = tpow_schedule::kTilesPerBlock;
    if (owner) {
#pragma unroll
        for (u t = 0; t < Slots - 1; t++)
            issue<Slots, Head>(base, b, 0, t, x, w, bias, hot, cold, w5p);
    }

    u next[128];
#pragma unroll
    for (auto& d : next)
        d = kOffset;
#pragma unroll 1
    for (u i = 0; i < iterations; i++) {
        const Place f = place<Slots, Head>(b, i);
        u acc[128];
#pragma unroll
        for (int j = 0; j < 128; j++)
            acc[j] = (Head && !TPOW_PANELS384_OPT) ? kOffset : next[j];
#pragma unroll 2
        for (u t = 0; t < 32; t++) {
            const Tile<Slots, Head> g(f, i, t);
            if constexpr (Slots == 2 && TPOW_PANELS384_OPT) {
                if (owner) {
                    if (t < 31) issue_tile<Slots, Head>(base, b, f, i, t + 1, x, w, bias, hot, cold, w5p);
                    else if (i + 1 < iterations) issue<Slots, Head>(base, b, i + 1, 0, x, w, bias, hot, cold, w5p);
                }
            } else {
                const u later = i * 32 + t + Slots - 1;
                if (owner && later < 32 * iterations)
                    issue<Slots, Head>(base, b, later / 32, later % 32, x, w, bias, hot, cold, w5p);
            }
            tpow_schedule::wait_stage(base + barriers + g.a * 8, g.parity);
            const u ax = ((base + g.destX() + wg * 8192) >> 4) + (1u << 16),
                    bw = ((base + g.destW()) >> 4) + (1u << 16);
#pragma unroll
            for (auto& a : acc)
                cute::warpgroup_fence_operand(a);
            cute::warpgroup_arrive();
#pragma unroll
            for (u j = 0; j < 4; j++) {
                uint64_t av = wire::descriptor_high<64>() | (ax + wire::mma_step<64, 64>(j));
                uint64_t bv = wire::descriptor_high<32>() | (bw + wire::mma_step<32, 128>(j));
                mma_half(av, bv, acc, std::make_index_sequence<64>{});
                mma_half(av + 1536, bv, acc + 64, std::make_index_sequence<64>{});
                if (j & 1) cute::warpgroup_commit_batch();
            }
            // The third warpgroup keeps one step in flight. Its
            // delayed acknowledgement goes to the preceding slot.
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                retire(peer, (g.a + Slots - 1) % Slots);
            }
            cute::warpgroup_wait<0>();
            if (!Head || t != 31) retire(peer, g.a);
        }
#pragma unroll
        for (auto& a : acc)
            cute::warpgroup_fence_operand(a);
        if constexpr (Head) {
            // The last X slot becomes six 8 KiB reduction fragments.
            // Refill it at the next X reuse turn before any reader.
            const u last = ((i + 1) * 32 - 1) % Slots;
            project(f, acc, part, cached + f.bank * 128, wg, base + w5off(f.bank), base + last * xsize, next);
            retire(peer, last);
        } else {
            finish(acc, next, y + size_t((f.strip * 32u + f.column) * 6u + wg) * 8192u, cached + f.bank * 128, tid);
        }
    }
    if constexpr (Head) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
} // namespace panels384
