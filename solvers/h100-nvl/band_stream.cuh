#pragma once
// Included next to the ordinary hidden kernel, using the same two
// K256 buffers, accumulator order, and three WGMMA warpgroups.
namespace band_device {
using namespace bands;

__device__ __forceinline__ void add(unsigned* ptr) {
    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(ptr) : "memory");
}
__device__ __forceinline__ void wait16(const unsigned* ptr) {
    unsigned count;
    do {
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(count) : "l"(ptr) : "memory");
        if (count < 16u) __nanosleep(64);
    } while (count < 16u);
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

template<bool consume>
__device__ __forceinline__ void run_band(const int8_t* __restrict__ input0, int8_t* __restrict__ ring,
         int8_t* __restrict__ output, const int8_t* __restrict__ w1,
         const uint32_t* __restrict__ b1, const int8_t* __restrict__ w2,
         const uint32_t* __restrict__ b2, unsigned* __restrict__ signal) {
    const unsigned bid = blockIdx.x;
    const int8_t* x = consume ? ring : input0;
    int8_t* y = consume ? output : ring;
    const int8_t* w = consume ? w2 : w1;
    const uint32_t* bias = consume ? b2 : b1;
    const unsigned peers = x_mask(bid) | w_mask(bid);
    static_assert(TPOW_K32_STAGGER && TPOW_HOIST_MAPA);
    constexpr unsigned steps = iterations;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    const unsigned consumers = bands::half(bid) ? 5u : 9u;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned local = map_peer(empty, tid & 15u);

    // Hoist L2 TMA cache-policy handles & CTA-constant multicast offsets outside the persistent iter loop.
    uint64_t pol_ef = 0, pol_el = 0;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;"  : "=l"(pol_el));
    const unsigned r_c = bid & 1;
    const unsigned x_src_off_c = x_half(bid) * kActStride + x_offset(bid);
    const unsigned x_dst_off_c = x_half(bid) * kPanelBytes + x_offset(bid);
    const unsigned x_len = x_bytes(bid);
    const uint16_t x_mcast_c = uint16_t(x_mask(bid));
    const uint16_t w_mcast_c = uint16_t(w_mask(bid));
    const unsigned w_dst_off_c = r_c * kPanelBytes + kXBytes;

    auto issue_tile = [&](Band work, unsigned it, unsigned t) {
        const auto tile = work.input(consume);
        const auto tx = transfer<false>(tile, it, t);
        // Wait at the elected transfer issuer only. A producer checks
        // before arming the final stage. No store can precede its wait.
        if (t == 0 && consume) {
            wait16(signal + work.publish());
            asm volatile("fence.proxy.async.global;" ::: "memory");
        }
        if (t == 15 && !consume && work.wrapped()) wait16(signal + work.prior());
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                            "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if (tx.x) {
            const uint64_t activation = consume ? pol_el : pol_ef;
            const int8_t* input = x + size_t(act_offset_tile(tx.panel, tile.row));
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(dst + x_dst_off_c),
                            "l"(input + x_src_off_c), "r"(bar),
                            "h"(x_mcast_c), "l"(activation), "r"(x_len) : "memory");
        }
        if (tx.w) {
            const int8_t* src = w + ((tx.panel + r_c) * 4096u + col) * 128u;
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], 32768, [%2], %3, %4;"
                         :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar),
                            "h"(w_mcast_c), "l"(pol_el) : "memory");
        }
    };
    if (tid < 32u && elected) issue_tile(band(bid, 0), 0, 0);

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    // Stagger K32 issue order within each K128 commit (WG0: 0123, WG1: 0321, WG2: 3120)
    // and precompute uniform-register descriptor bases to cut loop arithmetic & SMEM W subbank collisions.
    uint32_t axq[4], bwq[4];
    #pragma unroll
    for (unsigned q = 0; q < 4; ++q) {
        unsigned k = q;
        if (wg == 1 && (q & 1u)) k = 4u - q;
        if (wg == 2 && (q == 0u || q == 3u)) k = 3u - q;
        const unsigned a = ax + (k / 2u) * 256u + (k % 2u) * 2u;
        const unsigned b = bw + wire::mma_step<TPOW_W_SWIZZLE>(k);
        axq[q] = __shfl_sync(0xffffffffu, a, 0);
        bwq[q] = __shfl_sync(0xffffffffu, b, 0);
    }
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const Band work = band(bid, iter);
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached;
        uint2 first_bias[1];
        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const unsigned s = t % kStages;
            if (tid < 32u && elected) {
                if (t < 15u) issue_tile(work, iter, t + 1u);
                else {
                    if (consume) {
                        // This CTA has received every global slice. The
                        // remaining WGMMA operations use shared data.
                        wait_stage(ready + 8, 1);
                        asm volatile("fence.proxy.async.global;" ::: "memory");
                        add(signal + work.retire());
                    }
                    if (iter + 1u < steps) issue_tile(band(bid, iter + 1u), iter + 1u, 0u);
                }
            }
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const uint32_t a = axq[j], b = bwq[j];
                    mma(xhigh | uint64_t(a + slab), high | uint64_t(b + slab),
                        c, true, std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release(peers, local, 0);
            }
            if (t == 15) {
                unsigned src = __cvta_generic_to_shared(tile_bias + (tid & 3) * 2);
                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                             : "=r"(first_bias[0].x), "=r"(first_bias[0].y) : "r"(src) : "memory");
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            release(peers, local, s);
        }
        const unsigned dst = consume ? work.row : work.slot();
        epilogue<true, true>(c, dst, 256u * work.column, tile_bias, y, first_bias, next, !consume);
        if (!consume) {
            __syncthreads();
            if (tid == 0) add(signal + work.publish());
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
together(const int8_t* __restrict__ input0, int8_t* __restrict__ ring,
         int8_t* __restrict__ output, const int8_t* __restrict__ w1,
         const uint32_t* __restrict__ b1, const int8_t* __restrict__ w2,
         const uint32_t* __restrict__ b2, unsigned* __restrict__ signal) {
    if (!reads(blockIdx.x)) {
        run_band<false>(input0, ring, output, w1, b1, w2, b2, signal);
    } else {
        run_band<true>(input0, ring, output, w1, b1, w2, b2, signal);
    }
}
} // namespace band_device
