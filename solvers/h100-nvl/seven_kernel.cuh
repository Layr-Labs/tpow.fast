#pragma once

// Only a single cooperative grid accesses these flags. Each
// address describes one output row of tiles for a single visit.
namespace seven_device {
using namespace seven;

__device__ __forceinline__ void notify(unsigned* p) {
    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(p) : "memory");
}
__device__ __forceinline__ void receive(const unsigned* p) {
    unsigned value;
    do {
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(value) : "l"(p) : "memory");
    } while (value < 16u);
}

__device__ __forceinline__ void release(unsigned mask, unsigned empty, unsigned slot) {
    const unsigned lane = threadIdx.x & 127u;
    if (lane >= 32u) return;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(6u + slot) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(6u + slot) : "memory");
    if (mask & (1u << lane))
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                     :: "r"(empty + 8u * slot) : "memory");
}

__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
together(const int8_t* __restrict__ input, int8_t* __restrict__ ring,
         int8_t* __restrict__ output, const int8_t* __restrict__ w1,
         const uint32_t* __restrict__ b1, const int8_t* __restrict__ w2,
         const uint32_t* __restrict__ b2, unsigned* __restrict__ signal) {
    static_assert(TPOW_HOIST_MAPA && kStages == 2);
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    const auto* cached = reinterpret_cast<const uint32_t*>(storage + kBiasOffset);
    const auto plan = routes[blockIdx.x];
    const unsigned peers = plan.xm | plan.wm;
    const unsigned local = plan.local;
    const unsigned col = plan.col;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(__popc(peers)));
        }
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned peer_empty = map_peer(empty, tid & 15u);
    uint64_t pol_ef, pol_el;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));

    // Each set of eight adjacent tile rows uses two 768-row strips.
    const unsigned origin = act_offset_tile(0u, local) + plan.xsrc;
    const unsigned block = col * 65536u + plan.woff;
    const int8_t* const first_x = input + origin;
    const int8_t* const second_x = ring + origin;
    const int8_t* const first_w = w1 + block;
    const int8_t* const second_w = w2 + block;
    auto issue = [&](unsigned g) {
        const unsigned it = g >> 4u, slot = g & 1u;
        const unsigned p = panel(g);
        const auto z = task(local, it);
        const unsigned dst = base + slot * kStageBytes;
        const unsigned bar = ready + 8u * slot;
        // Visit i consumes the result of visit i-2 or needs all
        // readers of that earlier slot to have finished their loads.
        if (g >= 32u && (g & 15u) == 0u) {
            receive(signal + (z.token - 14u * spacing));
            asm volatile("fence.proxy.async.global;" ::: "memory");
        }
        if (g >= 2u) wait_empty(empty + slot * 8u, 1u ^ ((g >> 1u) & 1u));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(bytes(g)) : "memory");
        if (g == 0u) {
            #pragma unroll
            for (int j = 0; j < 2; ++j) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + j * kBiasBytes),
                                "l"((j ? b2 : b1) + col * 256u), "r"(bar), "n"(kBiasBytes) : "memory");
            }
        }
        const unsigned band = (it & 1u) + (z.layer ? 0u : (it >> 2u) * 2u);
        const int8_t* x = (z.layer ? second_x : first_x) + (p + 64u * band) * kActStride;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + plan.xdst), "l"(x), "r"(bar), "h"(uint16_t(plan.xm)),
                        "l"(z.layer ? pol_el : pol_ef), "r"(plan.xlen) : "memory");
        if (copy_w(g)) {
            const int8_t* w = (z.layer ? second_w : first_w) + p * (4096u * 128u);
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(dst + kXBytes + plan.woff), "l"(w), "r"(bar), "h"(uint16_t(plan.wm)),
                            "l"(pol_el), "r"(plan.wlen) : "memory");
        }
    };
    if (tid < 32u && elected) issue(0u);

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    // Input and weight descriptors are constant across turns.
    uint32_t axq[8], bwq[8];
    #pragma unroll
    for (unsigned h = 0; h < 8; ++h) {
        unsigned k = h & 3u;
        const unsigned p = h / 4u;
        const unsigned aa = ax + p * (kXStep / 16) + (k / 2u) * 256u + (k % 2u) * 2u;
        const unsigned bb = bw + p * (kWStep / 16) + wire::mma_step<TPOW_W_SWIZZLE>(k);
        {
            axq[h] = __shfl_sync(0xffffffffu, aa, 0);
            bwq[h] = __shfl_sync(0xffffffffu, bb, 0);
        }
    }

    #pragma unroll 1
    for (unsigned iter = 0; iter < turns; ++iter) {
        const auto z = task(local, iter);
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const unsigned s = t & 1u;
            if (tid < 32u && elected) {
                const unsigned g = iter * 16u + t + 1u;
                if (g < turns * 16u) issue(g);
            }
            wait_stage(ready + 8 * s, (t / 2u) & 1u);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (unsigned h = 0; h < 8; ++h) {
                mma(xhigh | uint64_t(axq[h] + s * (kStageBytes / 16)),
                    high | uint64_t(bwq[h] + s * (kStageBytes / 16)),
                    c, true, std::make_index_sequence<128>{});
            }
            cute::warpgroup_commit_batch();
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!s) continue;
                cute::warpgroup_wait<1>();
                release(peers, peer_empty, 0u);
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            release(peers, peer_empty, s);
        }
        epilogue<true, true>(c, z.dst(), col * 256u, cached + z.layer * 256u,
                             z.layer ? output : ring, next, z.layer ? pol_ef : pol_el);
        // All stores precede the publication of a new row. When
        // retiring a read, all three warpgroups have consumed the
        // last input stage and none can read this slot again.
        __syncthreads();
        if (tid == 0) notify(signal + z.token);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
} // namespace seven_device
