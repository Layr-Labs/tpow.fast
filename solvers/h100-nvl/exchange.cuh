#pragma once

// A row's raw 64 bytes suffice to regenerate all 4,096 byte activations.
// Eight CTAs per cluster row generate two 256-column groups each. Keep
// those four K128 panels in shared memory and rotate destinations.
struct ExpandedRows {
    static constexpr unsigned input_b = kPanelBytes;
    static constexpr unsigned input_bias = kRawA;
    static constexpr unsigned pin_w = Strip::projection;
    static constexpr unsigned steps = kTilesPerBlock;
    Strip p;
    __host__ __device__ static constexpr ExpandedRows make(unsigned b) { return {Strip::make(b)}; }
    __host__ __device__ constexpr unsigned row(unsigned it) const { return p.row(it * 2); }
    __host__ __device__ constexpr unsigned col(unsigned it) const { return p.col(it ^ ((it >> 1) & 1u)); }
    __host__ __device__ constexpr unsigned tick(unsigned it, unsigned t) const { return t ^ (it & 1 ? 30u : 0u); }
    __host__ __device__ constexpr unsigned panel(unsigned it, unsigned t) const { return p.panel(2, tick(it, t)); }
    __host__ __device__ constexpr unsigned a_offset(unsigned it, unsigned t) const {
        return p.operand_x(2, tick(it, t));
    }
    __host__ __device__ constexpr unsigned w_offset(unsigned it, unsigned t) const {
        return (panel(it, t) * 4096 + col(it) * 256) * 128 + p.r * (kWBytes / 2);
    }
    __host__ __device__ constexpr bool load_w(unsigned it, unsigned t) const {
        return !it || (it & 1u) || t >= 2;
    }
    __host__ __device__ constexpr bool load_x(unsigned it, unsigned t) const {
        return !p.local(2, tick(it, t)) && (!(it & 1u) || t >= 2);
    }
    __host__ __device__ constexpr unsigned bytes(unsigned it, unsigned t) const {
        return (load_x(it, t) ? kXBytes : 0u) + (load_w(it, t) ? kWBytes : 0u) +
               (t == 2 ? kBiasBytes : 0u);
    }
    __host__ __device__ constexpr bool refill(unsigned it, unsigned t) const {
        return (it & 1u) && t == 31 && it + 1 < steps;
    }
};
static_assert(ExpandedRows::pin_w + kRawB == kStages * kStageBytes);
static_assert(ExpandedRows::input_bias + 2 * kBiasBytes <= kXBytes && kRawB <= kXBytes);

__device__ __forceinline__ void expand_prefetch(ExpandedRows a, unsigned it, unsigned base,
                                                const NextGrid& f, uint64_t keep) {
    constexpr unsigned raw_bytes = kRawA / 8;
    const unsigned bar = base + kHeadBarOffset;
    const unsigned bytes = kRawA + kRawB + 2 * kBiasBytes + (it == 0 ? kRawB : 0u);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(bytes) : "memory");
    const auto src = f.input + a.row(it) * kRawA + a.p.c * raw_bytes;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                 "[%0], [%1], %3, [%2], %4;"
                 :: "r"(base + a.p.c * raw_bytes), "l"(src), "r"(bar), "n"(raw_bytes),
                    "h"(uint16_t(0x5555u << a.p.r)) : "memory");
    #pragma unroll
    for (unsigned j = 0; j < 2; ++j) {
        const auto col = a.p.col(j);
        if (j || !it) {
            const unsigned off = (j ? a.input_b : a.pin_w) + a.p.r * (kRawB / 2);
            const auto* w = f.weights + col * kRawB + a.p.r * (kRawB / 2);
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], 8192, [%2], %3, %4;"
                         :: "r"(base + off), "l"(w), "r"(bar), "h"(uint16_t(3u << 2 * a.p.c)),
                            "l"(keep) : "memory");
        }
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 1024, [%2];"
                     :: "r"(base + a.input_bias + j * 1024), "l"(f.bias + col * 256), "r"(bar) : "memory");
    }
}

__device__ __forceinline__ void expand_stage(ExpandedRows a, unsigned it, unsigned t, unsigned base,
        unsigned bar, const int8_t* w, const uint32_t* bias, uint64_t high) {
    const unsigned dst = base + (t & 1u) * kPanelBytes;
    const unsigned bytes = a.bytes(it, t);
    if (!bytes) {
        // At a row turn both early W slabs survive, and both X operands
        // live in the new local depot. This slot still advances its phase.
        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(bar) : "memory");
        return;
    }
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(bytes) : "memory");
    if (t == 2) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 1024, [%2];"
                     :: "r"(base + kBiasOffset + (it & 1u) * kBiasBytes),
                        "l"(bias + a.col(it) * 256), "r"(bar) : "memory");
    }
    if (a.load_x(it, t)) {
        const auto step = a.tick(it, t), rank = a.p.target(step);
        const auto d = map_peer(dst, rank), remote_bar = map_peer(bar, rank);
        asm volatile("cp.async.bulk.shared::cluster.shared::cta.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 24576, [%2];"
                     :: "r"(d), "r"(base + a.p.local_panel(step)), "r"(remote_bar) : "memory");
    }
    if (a.load_w(it, t)) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], 16384, [%2], %3, %4;"
                     :: "r"(dst + kXBytes + a.p.r * 16384), "l"(w + a.w_offset(it, t)),
                        "r"(bar), "h"(uint16_t(3u << 2 * a.p.c)), "l"(high) : "memory");
    }
}

__device__ __forceinline__ void expand_pair(unsigned base, unsigned char* storage, unsigned it, int wg) {
    const unsigned tid = threadIdx.x;
    wait_stage(base + kHeadBarOffset, (it >> 1) & 1);
    const uint64_t da = tpow_embed_v4::detail::desc_sw64(base + wg * 4096);
    #pragma unroll 1
    for (unsigned j = 0; j < 2; ++j) {
        const unsigned off = j ? ExpandedRows::input_b : ExpandedRows::pin_w;
        const uint64_t db = tpow_embed_v4::detail::desc_sw64(base + off);
        uint32_t c[128]{};
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        mma(da, db, c, false, std::make_index_sequence<128>{});
        mma(da + 2, db + 2, c, true, std::make_index_sequence<128>{});
        cute::warpgroup_commit_batch();
        const auto* b = reinterpret_cast<const uint32_t*>(storage + ExpandedRows::input_bias + 1024 * j);
        uint2 fb[4];
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            unsigned src = __cvta_generic_to_shared(b + i * 16 + (tid & 3) * 4);
            asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(fb[2*i].x), "=r"(fb[2*i].y), "=r"(fb[2*i+1].x), "=r"(fb[2*i+1].y)
                         : "r"(src) : "memory");
        }
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        auto* slot = reinterpret_cast<int8_t*>(storage + Strip::buffer + j * 2 * kXBytes);
        epilogue<true, false, false, false, false, true>(c, 0, 0, b, slot, fb, nullptr);
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    __syncthreads();
}

__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
expand_rows(const int8_t*, const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* y, const uint2*, uint32_t*, unsigned, NextGrid feed) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 16;
    const auto a = ExpandedRows::make(blockIdx.x);
    const auto p = a.p;
    const unsigned tid = threadIdx.x;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    if (!tid) {
        #pragma unroll
        for (int j = 0; j < 2; ++j) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + (j + 2) * 8));
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 8;" :: "r"(base + kReadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    const auto release = map_peer(empty, tid & 15u);
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const bool owner = tid < 32 && elected;
    uint64_t hot;
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(hot));
    auto issue = [&](unsigned it, unsigned t) {
        if (owner && it < ExpandedRows::steps) {
            const unsigned s = t & 1u;
            if (it || t >= 2) wait_release<2>(empty, t);
            if (a.refill(it, t)) expand_prefetch(a, it + 1, base, feed, hot);
            expand_stage(a, it, t, base, ready + s * 8, w, bias, hot);
        }
    };
    if (owner) expand_prefetch(a, 0, base, feed, hot);
    issue(0, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * 512u;
    constexpr uint64_t xh = wire::descriptor_high<TPOW_X_SWIZZLE>();
    constexpr uint64_t wh = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned it = 0; it < ExpandedRows::steps; ++it) {
        const auto* b = reinterpret_cast<const uint32_t*>(storage + kBiasOffset + (it & 1) * kBiasBytes);
        if (!(it & 1u)) expand_pair(base, storage, it, wg);
        const unsigned row = a.row(it);
        const unsigned col = a.col(it) * 256;
        uint32_t acc[128];
        #pragma unroll
        for (auto& v : acc) v = kOffset;
        uint2 fb[4]{};
        #pragma unroll 2
        for (unsigned t = 0; t < 32; ++t) {
            unsigned s = t & 1u;
            issue(it + ((t + 1) >> 5), (t + 1) & 31u);
            wait_stage(ready + s * 8, (t >> 1) & 1);
            if (t == 31 && (it & 1u) && tid < 8) {
                unsigned peer = map_peer(base + kReadBarOffset, 2 * tid + p.r);
                asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                             :: "r"(peer) : "memory");
            }
            if (t == 31 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            const auto ax0 = ax + a.a_offset(it, t) / 16;
            const auto bw0 = low + p.operand_w(t) / 16;
            #pragma unroll
            for (auto& v : acc) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                mma(xh | (ax0 + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                    wh | (bw0 + wire::mma_step<TPOW_W_SWIZZLE>(j)), acc, true,
                    std::make_index_sequence<128>{});
            }
            cute::warpgroup_commit_batch();
            if (t == 31 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!s) continue;
                cute::warpgroup_wait<1>();
                release_stage<2, 8>(release, t - 1);
            }
            if (t == 31) {
                #pragma unroll
                for (int j = 0; j < 2; ++j) {
                    unsigned src = __cvta_generic_to_shared(b + j * 16 + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(fb[2*j].x), "=r"(fb[2*j].y), "=r"(fb[2*j+1].x), "=r"(fb[2*j+1].y)
                                 : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : acc) cute::warpgroup_fence_operand(v);
            release_stage<2, 8>(release, t);
        }
        if ((it & 1) && tid == 0) {
            asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 "
                         "p, [%0], %1; @!p bra again; }"
                         :: "r"(base + kReadBarOffset), "r"((it >> 1) & 1u) : "memory");
        }
        if (it & 1) __syncthreads();
        epilogue<true, false, false>(acc, row, col, b, y, fb, nullptr);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        __syncthreads();
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// A pair of 4096-wide products. A CTA keeps the four X panels it creates.
// Rotate recipients independently within each cluster row. At each step
// every sender has only one remote consumer or uses its own panel directly.
static_assert(Strip::total <= kStages * kStageBytes);
static_assert(Strip::projection % 1024 == 0);
static_assert(kTilesPerBlock % 2 == 0);

__device__ __forceinline__ void strip_issue(Strip p, unsigned it, unsigned t, unsigned base,
        unsigned bar, int8_t* pool, const int8_t* w, const uint32_t* bias, uint64_t cold, uint64_t hot) {
    const unsigned dst = base + (t & 1u) * kPanelBytes;
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(p.expected(it, t)) : "memory");
    if (t == 2) {
        const auto* src = bias + unsigned(p.second(it)) * 4096 + p.col(it) * 256;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 1024, [%2];"
                     :: "r"(base + kBiasOffset + (it & 1u) * kBiasBytes), "l"(src), "r"(bar) : "memory");
    }
    if (!p.second(it)) {
        const auto* src = pool + p.global_x(it, t);
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], 3072, [%2], %3, %4;"
                     :: "r"(dst + p.c * 3072), "l"(src), "r"(bar), "h"(uint16_t(0x5555u << p.r)),
                        "l"(cold) : "memory");
    } else if (!p.local(it, t)) {
        const auto rank = p.target(t);
        const auto d = map_peer(dst, rank), a = map_peer(bar, rank);
        asm volatile("cp.async.bulk.shared::cluster.shared::cta.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 24576, [%2];"
                     :: "r"(d), "r"(base + p.local_panel(t)), "r"(a) : "memory");
    }
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1], 16384, [%2], %3, %4;"
                 :: "r"(dst + kXBytes + p.r * 16384), "l"(w + p.global_w(it, t)),
                    "r"(bar), "h"(uint16_t(3u << 2 * p.c)), "l"(hot) : "memory");
}

template<bool Head>
__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
strip_pair(const int8_t*, const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* y, const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned, NextGrid) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 16;
    const auto p = Strip::make(blockIdx.x);
    const unsigned tid = threadIdx.x;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    if (!tid) {
        #pragma unroll
        for (int j = 0; j < 2; ++j) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + (j + 2) * 8));
        }
        if constexpr (Head) asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 8;" :: "r"(base + kReadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    const auto release = map_peer(empty, tid & 15u);
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const bool owner = tid < 32 && elected;
    uint64_t cold, hot;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(cold));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(hot));
    auto issue = [&](unsigned it, unsigned t) {
        if (owner && it < Strip::length) {
            const unsigned s = t & 1u;
            if (it || t >= 2) wait_release<2>(empty, t);
            strip_issue(p, it, t, base, ready + s * 8, y, w, bias, cold, hot);
        }
    };
    issue(0, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * 512u;
    constexpr uint64_t xh = wire::descriptor_high<TPOW_X_SWIZZLE>();
    constexpr uint64_t wh = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned it = 0; it < Strip::length; ++it) {
        const auto* b = reinterpret_cast<const uint32_t*>(storage + kBiasOffset + (it & 1) * kBiasBytes);
        const unsigned row = p.row(it);
        const unsigned col = p.col(it) * 256;
        const bool project = Head && p.second(it);
        uint32_t acc[128];
        #pragma unroll
        for (auto& v : acc) v = kOffset;
        uint2 fb[4]{};
        #pragma unroll 2
        for (unsigned t = 0; t < 32; ++t) {
            unsigned s = t & 1u;
            issue(it + ((t + 1) >> 5), (t + 1) & 31u);
            wait_stage(ready + s * 8, (t >> 1) & 1);
            if (t == 31 && (it & 1u) && tid < 8) {
                unsigned peer = map_peer(base + kReadBarOffset, 2 * tid + p.r);
                asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                             :: "r"(peer) : "memory");
            }
            if (project && t == 24 && owner) {
                const auto* v = reinterpret_cast<const uint8_t*>(w5p) + p.col(it) * 8192;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;"
                             :: "r"(base + kHeadBarOffset) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 8192, [%2];"
                             :: "r"(base + Strip::projection), "l"(v), "r"(base + kHeadBarOffset) : "memory");
            }
            if (t == 31 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            const auto ax0 = ax + p.operand_x(it, t) / 16;
            const auto bw0 = low + p.operand_w(t) / 16;
            #pragma unroll
            for (auto& v : acc) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                mma(xh | (ax0 + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                    wh | (bw0 + wire::mma_step<TPOW_W_SWIZZLE>(j)), acc, true,
                    std::make_index_sequence<128>{});
            }
            cute::warpgroup_commit_batch();
            if (t == 31 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!s) continue;
                cute::warpgroup_wait<1>();
                release_stage<2, 8>(release, t - 1);
            }
            if (!project && t == 31) {
                #pragma unroll
                for (int j = 0; j < 2; ++j) {
                    unsigned src = __cvta_generic_to_shared(b + j * 16 + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(fb[2*j].x), "=r"(fb[2*j].y), "=r"(fb[2*j+1].x), "=r"(fb[2*j+1].y)
                                 : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : acc) cute::warpgroup_fence_operand(v);
            if (!project || t != 31) release_stage<2, 8>(release, t);
        }
        if ((it & 1) && tid == 0) {
            asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 "
                         "p, [%0], %1; @!p bra again; }"
                         :: "r"(base + kReadBarOffset), "r"((it >> 1) & 1u) : "memory");
        }
        if (it & 1) __syncthreads();
        if (!p.second(it)) {
            auto* slot = reinterpret_cast<int8_t*>(storage + p.local_base(it));
            epilogue<true, false, false, false, false, true>(acc, 0, 0, b, slot, fb, nullptr);
        } else if constexpr (Head) {
            head_epilogue_wg<false, false, Strip::projection - kPanelBytes>(
                acc, row * 192, col, b, part, base + kPanelBytes,
                base + kHeadBarOffset, it & 1, wg);
            release_stage<2, 8>(release, 31);
        } else {
            epilogue<true, false, false>(acc, row, col, b, y, fb, nullptr);
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        __syncthreads();
    }
    if constexpr (Head) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
