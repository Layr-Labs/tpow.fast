#pragma once

// On each row turn, slot zero in logical order reads its activation
// directly from the new local depot. This makes its 12 KiB X area safe
// for the 192 x 64 raw input after the regular empty wait has passed.
__device__ __forceinline__ void stem_raw(Stem a, unsigned it, unsigned base,
                                        const NextGrid& f, uint64_t keep) {
    constexpr unsigned raw_bytes = kRawA / 8;
    const unsigned bar = base + Stem::Pipe::head;
    const unsigned bytes = kRawA + (it == 0 ? 2 * kRawB + 2 * kBiasBytes : 0u);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(bytes) : "memory");
    const auto src = f.input + a.row(it) * kRawA + a.p.c * raw_bytes;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                 "[%0], [%1], %3, [%2], %4;"
                 :: "r"(base + Stem::raw(it) + a.p.c * raw_bytes), "l"(src), "r"(bar), "n"(raw_bytes),
                    "h"(uint16_t(0x5555u << a.p.r)) : "memory");
    // All subsequent epochs reuse the exact same two W0 matrices and biases.
    if (!it) {
        #pragma unroll
        for (unsigned j = 0; j < 2; ++j) {
            const auto col = a.p.col(j);
            const auto* w = f.weights + col * kRawB + a.p.r * (kRawB / 2);
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], 8192, [%2], %3, %4;"
                         :: "r"(base + Stem::weights + kRawB*j + a.p.r*8192), "l"(w), "r"(bar),
                            "h"(uint16_t(3u << 2*a.p.c)), "l"(keep) : "memory");
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], 1024, [%2];"
                         :: "r"(base + Stem::biases + j*1024), "l"(f.bias + col*256), "r"(bar) : "memory");
        }
    }
}
__device__ __forceinline__ void stem_stage(Stem a, unsigned it, unsigned t, unsigned base,
        unsigned bar, const int8_t* w, const uint32_t* bias, uint64_t hot) {
    const unsigned dst = base + Stem::Pipe::slot(it, t) * Panel64::stage;
    const unsigned bytes = Stem::bytes(it, t);
    // A row turn can reuse W while taking X directly from the depot.
    // The ready barrier advances even when there is no transfer.
    if (!bytes) {
        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(bar) : "memory");
        return;
    }
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(bytes) : "memory");
    if (t == 4) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 1024, [%2];" ::
                     "r"(base+Stem::Pipe::bias+(it&1u)*kBiasBytes),
                     "l"(bias+a.col(it)*256), "r"(bar) : "memory");
    }
    if (Stem::load_x(it, t)) {
        const auto rank = a.p.target(Stem::tick(it, t) / 2);
        asm volatile("cp.async.bulk.shared::cluster.shared::cta.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 12288, [%2];"
                     :: "r"(map_peer(dst,rank)), "r"(base+Stem::cached(it,t)), "r"(map_peer(bar,rank)) : "memory");
    }
    if (Stem::load_w(it, t)) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], 8192, [%2], %3, %4;"
                     :: "r"(dst+Panel64::x+a.p.r*8192), "l"(w+a.waddr(it,t)), "r"(bar),
                        "h"(uint16_t(3u<<2*a.p.c)), "l"(hot) : "memory");
    }
}

__device__ __forceinline__ void expand_narrow(unsigned base, unsigned char* storage, unsigned it, int wg) {
    const unsigned tid = threadIdx.x;
    wait_stage(base + Stem::Pipe::head, (it >> 1) & 1);
    const uint64_t da = tpow_embed_v4::detail::desc_sw64(base + Stem::raw(it) + 4096 * wg);
    #pragma unroll 1
    for (unsigned j = 0; j < 2; ++j) {
        const unsigned off = Stem::weights + j * kRawB;
        const uint64_t db = tpow_embed_v4::detail::desc_sw64(base + off);
        uint32_t c[128]{};
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        mma(da, db, c, false, std::make_index_sequence<128>{});
        mma(da + 2, db + 2, c, true, std::make_index_sequence<128>{});
        cute::warpgroup_commit_batch();
        const auto* b = reinterpret_cast<const uint32_t*>(storage + Stem::biases + 1024 * j);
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
        auto* slot = reinterpret_cast<int8_t*>(storage + Stem::primary + j * 2 * kXBytes);
        epilogue<true, false, false, false, false, true, true>(c, 0, 0, b, slot, fb, nullptr);
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    __syncthreads();
}


__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
stem_main(const int8_t*, const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* y, const uint2*, uint32_t*, unsigned, NextGrid feed) {
    using Style = Stem::Pipe;
    static_assert(Style::finished + 8 <= kSmem);
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + Style::projection + 8192, empty = ready + 24;
    const auto a = Stem::make(blockIdx.x);
    const auto p = a.p;
    const unsigned tid = threadIdx.x;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    if (!tid) {
        #pragma unroll
        for (int j = 0; j < 3; ++j) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + j * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;" :: "r"(empty + (j + 3) * 8));
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + Style::head));
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 8;" :: "r"(base + Style::finished));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    const auto release = TPOW_HOIST_MAPA ? map_peer(empty, tid & 15u) : empty;
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const bool owner = tid < 32 && elected;
    uint64_t hot;
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(hot));
    auto issue = [&](unsigned it, unsigned t) {
        if (owner && it < Stem::steps) {
            const unsigned s = Style::slot(it, t);
            if (it || t >= 3) wait_release<3>(empty, it * 64 + t);
            if (!(it & 1) && t == 0) stem_raw(a, it, base, feed, hot);
            stem_stage(a, it, t, base, ready + s * 8, w, bias, hot);
        }
    };
    issue(0, 0);
    issue(0, 1);

    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * 256u;
    constexpr uint64_t xh = wire::descriptor_high<TPOW_X_SWIZZLE>();
    constexpr uint64_t wh = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned it = 0; it < Stem::steps; ++it) {
        const auto* b = reinterpret_cast<const uint32_t*>(storage + Style::bias + (it & 1) * kBiasBytes);
        if (!(it & 1)) expand_narrow(base, storage, it, wg);
        const unsigned row = a.row(it);
        const unsigned col = a.col(it) * 256;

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
            if (t == 63 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            const auto ax0 = ax + Stem::aaddr(it, t) / 16;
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
            if (t == 63) {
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
            release_stage<2, 8, 3, 3>(release, it * 64 + t);
        }
        if ((it & 1) && tid == 0) {
            asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 "
                         "p, [%0], %1; @!p bra again; }"
                         :: "r"(base + Style::finished), "r"((it >> 1) & 1u) : "memory");
        }
        if (it & 1) __syncthreads();
        epilogue<true, false, false>(acc, row, col, b, y, fb, nullptr);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        __syncthreads();
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
