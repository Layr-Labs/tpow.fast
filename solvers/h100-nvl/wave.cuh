#pragma once

// Main 2 x 8 clusters keep L2 and L3 outputs entirely in the cluster.
// Each step broadcasts W to its pair of rows. The first product multicasts
// X from global memory and the other products send one local slab per rank.
template<unsigned D>
__device__ __forceinline__ void wave_issue(Strip p, unsigned it, unsigned t, unsigned base,
        unsigned bar, const int8_t* pool, const int8_t* w, const uint32_t* bias, uint64_t cold, uint64_t hot) {
    using Style = Wave<D>;
    const unsigned dst = base + Style::slot(it, t) * Panel64::stage;
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(Style::bytes(it,t)) : "memory");
    if (t == 4) {
        const auto* src = bias + Style::layer(it) * 4096 + p.col(it) * 256;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 1024, [%2];"
                     :: "r"(base + Style::bias + (it & 1u) * kBiasBytes), "l"(src), "r"(bar) : "memory");
    }
    if (Style::layer(it) == 0) {
        const auto* src = pool + Style::ext_x(p, it, t);
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + Panel64::partial(p.c)), "l"(src), "r"(bar), "h"(uint16_t(0x5555u << p.r)),
                        "l"(cold), "r"(Panel64::extent(p.c)) : "memory");
    } else if (!Style::local(it, t)) {
        const auto rank = p.target(t / 2);
        const auto d = map_peer(dst, rank), a = map_peer(bar, rank);
        asm volatile("cp.async.bulk.shared::cluster.shared::cta.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 12288, [%2];"
                     :: "r"(d), "r"(base + Style::cached(it,t)), "r"(a) : "memory");
    }
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1], 8192, [%2], %3, %4;"
                 :: "r"(dst + Panel64::x + p.r * 8192), "l"(w + Style::ext_w(p,it,t)),
                    "r"(bar), "h"(uint16_t(3u << 2 * p.c)), "l"(hot) : "memory");
}

template<unsigned D, bool Head>
__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
wave_main(const int8_t* __restrict__ input, const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* y, const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned, NextGrid) {
    using Style = Wave<D>;
    static_assert(Style::finished + 8 <= kSmem);
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + Style::projection + 8192, empty = ready + 24;
    const auto p = Strip::make(blockIdx.x);
    const unsigned tid = threadIdx.x;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    if (!tid) {
        #pragma unroll
        for (int j = 0; j < 3; ++j) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + (j + 3) * 8));
        }
        if constexpr (Head) asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + Style::head));
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 8;" :: "r"(base + Style::finished));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    const auto release = TPOW_HOIST_MAPA ? map_peer(empty, tid & 15u) : empty;
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const bool owner = tid < 32 && elected;
    uint64_t cold, hot;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(cold));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(hot));
    auto issue = [&](unsigned it, unsigned t) {
        if (owner && it < Style::length) {
            const unsigned s = Style::slot(it, t);
            if (it || t >= 3) wait_release<3>(empty, it * 64 + t);
            wave_issue<D>(p, it, t, base, ready + s * 8, input, w, bias, cold, hot);
        }
    };
    issue(0, 0);
    issue(0, 1);
    uint4 held[2]{};
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * 256u;
    constexpr uint64_t xh = wire::descriptor_high<TPOW_X_SWIZZLE>();
    constexpr uint64_t wh = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned it = 0; it < Style::length; ++it) {
        const auto* b = reinterpret_cast<const uint32_t*>(storage + Style::bias + (it & 1) * kBiasBytes);
        const unsigned row = Style::row(p, it);
        const unsigned col = p.col(it) * 256;
        const bool project = Head && Style::last(it);
        uint32_t acc[128];
        #pragma unroll
        for (auto& v : acc) v = kOffset;
        uint2 fb[4]{};
        #pragma unroll 2
        for (unsigned t = 0; t < 64; ++t) {
            unsigned s = Style::slot(it, t);
            wait_stage(ready + s * 8, Style::phase(it, t));
            if (t == 63 && (it & 1u) && tid < 8) {
                unsigned peer = map_peer(base + Style::finished, 2 * tid + p.r);
                asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                             :: "r"(peer) : "memory");
            }
            if (project && t == 48 && owner) {
                const auto* v = reinterpret_cast<const uint8_t*>(w5p) + p.col(it) * 8192;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;"
                             :: "r"(base + Style::head) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 8192, [%2];"
                             :: "r"(base + Style::projection), "l"(v), "r"(base + Style::head) : "memory");
            }
            if (t == 63 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            const auto ax0 = ax + Style::aaddr(it, t) / 16;
            const auto bw0 = low + (s * Panel64::stage + Panel64::x) / 16;
            #pragma unroll
            for (auto& v : acc) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int j = 0; j < 2; ++j) {
                mma(xh | (ax0 + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                    wh | (bw0 + wire::mma_step<TPOW_W_SWIZZLE>(j)), acc, true,
                    std::make_index_sequence<128>{});
            }
            cute::warpgroup_commit_batch();
            // The producer can wait for t+2 while the hardware consumes t.
            // At a layer transition both early X panels are local or reused.
            issue(it + ((t + 2) >> 6), (t + 2) & 63u);
            if (t == 63 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<1>();
                release_stage<2, 8, 3, 3>(release, it * 64 + t - 1);
            }
            if (!project && t == 63) {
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
            if (!project || t != 63) release_stage<2, 8, 3, 3>(release, it * 64 + t);
        }
        if ((it & 1) && tid == 0) {
            asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 "
                         "p, [%0], %1; @!p bra again; }"
                         :: "r"(base + Style::finished), "r"((it >> 1) & 1u) : "memory");
        }
        // The last 24 KiB reduction spans both operands of the 28 KiB
        // slot. All three groups must retire even on a projected even tile.
        if ((it & 1) || project) __syncthreads();
        if (!Style::last(it)) {
            // Save g=0 locally while the old panel is still live.
            if (!(it & 1)) {
                auto* slot = reinterpret_cast<int8_t*>(storage + Style::first(it));
                epilogue<true, false, false, false, false, true, true, true>(
                    acc, 0, 0, b, slot, fb, nullptr, 0, held);
            } else {
                const unsigned u = (tid >> 7) * 4096 + wire::xvec<64>(
                    (tid % 128) / 32 * 16 + (tid % 32) / 4, tid % 4);
                #pragma unroll
                for (unsigned j = 0; j<2; j++) {
                    const auto h = held[j];
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                      :: "r"(base+Style::anchor+u+512*j), "r"(h.x), "r"(h.y),
                         "r"(h.z), "r"(h.w) : "memory");
                }
                auto* slot = reinterpret_cast<int8_t*>(storage + Style::upper);
                epilogue<true, false, false, false, false, true, true>(
                    acc, 0, 0, b, slot, fb, nullptr);
            }
        } else if constexpr (Head) {
            unsigned last = Style::slot(it, 63);
            head_epilogue_wg<false, false, 0>(
                acc, row * 192, col, b, part, base + last * Panel64::stage,
                base + Style::head, it & 1, wg, base + Style::projection);
            release_stage<2, 8, 3, 3>(release, it * 64 + 63);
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
