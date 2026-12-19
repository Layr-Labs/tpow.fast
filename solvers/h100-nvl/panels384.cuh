#pragma once
#include "panels384.h"
namespace panels384 {
static_assert(bytes <= kSmem && tpow_schedule::kTilesPerBlock == 128);
__device__ __forceinline__ void send(u dst, const int8_t* src, u bar, u len, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::"
                 "cache_hint [%0],[%1],%5,[%2],%3,%4;" ::"r"(dst),
                 "l"(src), "r"(bar), "h"(mask), "l"(policy), "r"(len)
                 : "memory");
}
template <u Slots, bool Head, u N>
__device__ __forceinline__ void issue(u base, u b, u i, u t, const int8_t* x, const int8_t* w,
                                      const uint32_t* bias, uint64_t hot, uint64_t cold, const uint8_t* w5p,
                                      u steps) {
    const Place f = place<Slots, Head, N>(b, i, steps);
    const Tile<Slots, Head, N> g(f, i, t);
    const u bar = base + barriers + g.a * 8;
    if (i || t >= Slots) wait_empty(base + retired + g.a * 8, 1 ^ g.parity);
    const u fifth_bytes = Head && g.loadB ? 4096 : 0;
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
    using Send = Group<N>;
    if (Send::supplies_x(b)) {
        const u off = Send::segment(b) * Send::fragment;
        send(base + g.destX() + off, x + xaddr(f, g.p, 0) + off, bar, g.loadX ? Send::fragment : 16,
             Send::recipients(b), cold);
    } else {
        send(base + g.destW(), w + waddr(f, g.p), bar, g.loadW ? wsize : 16, Send::recipients(b), hot);
    }
    if constexpr (N == 2) {
        if (g.loadW)
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                         "[%0],[%1],16384,[%2],%3;" ::"r"(base + g.destW()),
                         "l"(w + waddr(f, g.p)), "r"(bar), "l"(hot)
                         : "memory");
    }
}
template <u N> __device__ __forceinline__ void retire(u peer, u slot) {
    const u tid = threadIdx.x;
    if ((tid & 127) >= 32) return;
    const u gate = 6 + slot;
    if (tid >= 128) {
        asm volatile("barrier.arrive %0,96;" ::"r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0,96;" ::"r"(gate) : "memory");
    if (tid < Group<N>::releases)
        asm volatile("mbarrier.arrive.shared::cluster.b64 _,[%0];" ::"r"(peer + 8 * slot) : "memory");
}
__device__ __forceinline__ void finish(uint32_t* c, uint32_t* next, int8_t* out, const uint32_t* bias,
                                       u lane) {
    const u tid = lane & 127, r = (tid / 32) * 16 + (tid % 32) / 4;
#pragma unroll
    for (int g = 0; g < 4; g++) {
        uint32_t v[2][16];
#pragma unroll
        for (int p = 0; p < 4; p++) {
            const uint4 q = reinterpret_cast<const uint4*>(bias)[g % 2 * 16 + p * 4 + tid % 4];
#pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int k = g * 32 + p * 8 + i * 2;
                v[i][p * 4] = c[k] * tpow::Q_MUL + q.x;
                v[i][p * 4 + 1] = c[k + 1] * tpow::Q_MUL + q.y;
                v[i][p * 4 + 2] = c[k + 4] * tpow::Q_MUL + q.z;
                v[i][p * 4 + 3] = c[k + 5] * tpow::Q_MUL + q.w;
                asm volatile("mov.b32 %0,%4; mov.b32 %1,%4; mov.b32 %2,%4; mov.b32 %3,%4;"
                             : "=r"(next[k]), "=r"(next[k + 1]), "=r"(next[k + 4]), "=r"(next[k + 5])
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
            const uint4 q = reinterpret_cast<const uint4*>(bias)[k * 8 + (jj / 2) * 4 + t];
            const uint2 b = (jj & 1) ? make_uint2(q.z, q.w) : make_uint2(q.x, q.y);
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
        MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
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
__device__ __forceinline__ void project(Place f, u* c, u* part, const u* bias, u wg, u w5, u stage) {
    const u lane = threadIdx.x & 127;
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
}

template <u Slots, bool Head, u N>
__global__ void __launch_bounds__(384) __cluster_dims__((N == 2 ? 2 : N * 2), 1, 1)
    hidden(const int8_t* __restrict__ x, const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* __restrict__ y, const uint2* __restrict__ packed5, uint32_t* __restrict__ part,
           unsigned iterations, NextGrid) {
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
                         "r"(Group<N>::population(b)));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::
                     : "memory");
    auto* cached = reinterpret_cast<const uint32_t*>(storage + store);
    u leader;
    asm volatile("{ .reg .pred p; elect.sync _|p,0xffffffff; selp.b32 %0,1,0,p; }" : "=r"(leader));
    const bool owner = tid < 32 && leader;
    const u peer = map_peer(base + retired, Group<N>::distributor(b, tid));
    uint64_t cold, hot;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0,1.0;" : "=l"(cold));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0,1.0;" : "=l"(hot));
    if (owner) {
#pragma unroll
        for (u t = 0; t < Slots - 1; t++)
            issue<Slots, Head, N>(base, b, 0, t, x, w, bias, hot, cold, w5p, iterations);
    }

    u next[128];
#pragma unroll
    for (auto& d : next)
        d = kOffset;
#pragma unroll 1
    for (u i = 0; i < iterations; i++) {
        const Place f = place<Slots, Head, N>(b, i, iterations);
        u acc[128];
#pragma unroll
        for (int j = 0; j < 128; j++)
            acc[j] = Head ? kOffset : next[j];
#pragma unroll 2
        for (u t = 0; t < 32; t++) {
            const Tile<Slots, Head, N> g(f, i, t);
            const u later = i * 32 + t + Slots - 1;
            if (owner && later < 32 * iterations)
                issue<Slots, Head, N>(base, b, later / 32, later % 32, x, w, bias, hot, cold, w5p,
                                      iterations);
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
                retire<N>(peer, (g.a + Slots - 1) % Slots);
            }
            cute::warpgroup_wait<0>();
            if (!Head || t != 31) retire<N>(peer, g.a);
        }
#pragma unroll
        for (auto& a : acc)
            cute::warpgroup_fence_operand(a);
        if constexpr (Head) {
            // The last X slot becomes six 8 KiB reduction fragments.
            // Refill it at the next X reuse turn before any reader.
            const u last = ((i + 1) * 32 - 1) % Slots;
            project(f, acc, part, cached + f.bank * 128, wg, base + w5off(f.bank), base + last * xsize);
            retire<N>(peer, last);
        } else {
            finish(acc, next, y + ((f.strip * 32 + f.column) * 6 + wg) * 8192, cached + f.bank * 128, tid);
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
} // namespace panels384
