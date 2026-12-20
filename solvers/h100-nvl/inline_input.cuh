#pragma once
// Generate the embedding panel directly into the next shared A slot.
// Two groups of eight cover 384 rows by 2048 columns. Each produces
// 16 columns of every K128 input and one 256-column output tile.
// At step g, overlap a 64 by 16 projection with the 64 by 256 product
// using step g-2. Three slots separate the two writers and the reader.
namespace fused_input {
constexpr unsigned nstages = 3;
constexpr unsigned w0 = kPanelBytes * nstages;
constexpr unsigned x0 = w0 + 512 * 64;
constexpr unsigned b0 = x0 + 192 * 64;
constexpr unsigned b1 = b0 + 512 * 4;
constexpr unsigned ready = b1 + 512 * 4;
constexpr unsigned empty = ready + 8 * nstages;
constexpr unsigned inputs = empty + 8 * nstages;
constexpr unsigned bytes = inputs + 8;
static_assert(bytes <= 231488 && (w0%1024)==0 && (x0%1024)==0);

__device__ __forceinline__ void expect(unsigned bar, unsigned n) {
    asm volatile("mbarrier.arrive.expect_tx.release.cta.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(n) : "memory");
}
__device__ __forceinline__ void wait_peer(unsigned bar, unsigned phase) {
    asm volatile("{ .reg .pred p;\n"
                 "spin: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1, 10000000;\n"
                 "@!p bra spin; }" :: "r"(bar), "r"(phase) : "memory");
}
__device__ __forceinline__ void preload(unsigned base, const int8_t* src, unsigned row, unsigned page) {
    const unsigned dst = base + x0 + page * 12288;
    const unsigned bar = base + inputs + page * 8;
    expect(bar, 12288);
    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes "
                 "[%0], [%1], 12288, [%2];"
                 :: "r"(dst), "l"(src + size_t(row) * 12288u), "r"(bar) : "memory");
}

__device__ __forceinline__ void multiply16(uint64_t a, uint64_t b, uint32_t* c) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    using Op = MMA_64x16x32_S32S8S8_SS_TN;
    Op::fma(a, b, c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], ScaleOut::Zero);
    Op::fma(a + 2u, b + 2u, c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], ScaleOut::One);
#endif
}
__device__ __forceinline__ uint32_t pairs(uint32_t* d, uint2 adj, unsigned tid) {
    // Each lane owns two columns in two rows. Neighboring
    // lanes form words, retaining one row per lane.
    uint32_t p = pack_top(d[0] * tpow::Q_MUL + adj.y, d[1] * tpow::Q_MUL + adj.x,
                          d[2] * tpow::Q_MUL + adj.y, d[3] * tpow::Q_MUL + adj.x);
    uint32_t q = __shfl_xor_sync(0xffffffffu, p, 1);
    return __byte_perm(p, q, (tid & 1u) ? 0x3276u : 0x5410u);
}
__device__ __forceinline__ void send(unsigned a, unsigned b, uint32_t v, uint32_t w, uint32_t x, uint32_t y) {
    asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%2,%3,%4,%5}, [%1];"
                 :: "r"(a), "r"(b), "r"(v), "r"(w), "r"(x), "r"(y) : "memory");
}

__device__ __forceinline__ void give_back(unsigned slot0, unsigned s) {
    const unsigned tid = threadIdx.x;
    unsigned remote = slot0 + 8u * s;
    asm volatile("barrier.sync %0, 128;" :: "r"(1u + (tid >> 7)) : "memory");
    if ((tid & 127u) < 9u) {
#if (__CUDACC_VER_MAJOR__ > 12) || (__CUDACC_VER_MAJOR__ == 12 && __CUDACC_VER_MINOR__ >= 8)
        asm volatile("fence.release.sync_restrict::shared::cta.cluster;\n"
                     "mbarrier.arrive.relaxed.cluster.shared::cluster.b64 _, [%0];"
                     :: "r"(remote) : "memory");
#else
        asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                     :: "r"(remote) : "memory");
#endif
    }
}

__global__ void __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
opening16(const int8_t* __restrict__ in0,
          const int8_t* __restrict__ weights0, const uint32_t* __restrict__ bias0,
          const int8_t* __restrict__ weights1, const uint32_t* __restrict__ bias1,
          int8_t* __restrict__ out) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned tid = threadIdx.x, rank = blockIdx.x & 15u, stripe = blockIdx.x >> 4;
    static_assert(kTilesPerBlock == 128);
    const unsigned part = rank & 7u, color = rank >> 3u;
    // Visit two disjoint 64-row bands in parallel. Change the
    // output half after 64 visits, then repeat those same rows.
    auto row_for = [&](unsigned t) { return stripe * 128u + color * 64u + (t & 63u); };
    auto col_for = [&](unsigned t) { return part + 8u * (((t >> 6) ^ stripe) & 1u); };
    #pragma unroll
    for (unsigned j = tid; j < 2048; j += 384) {
        const unsigned k = (j >> 6) * 128u + part * 16u + ((j >> 2) & 15u);
        const unsigned label = wire::logical(k);
        const unsigned vec = label * 4 + (j & 3);
        const unsigned sw = j ^ ((j >> 3) & 3u);
        reinterpret_cast<uint4*>(storage + w0)[sw] = reinterpret_cast<const uint4*>(weights0)[vec];
    }
    #pragma unroll
    for (unsigned j = tid; j < 512u; j += 384u) {
        const unsigned k = (j >> 4) * 128u + part * 16u + (j & 15u);
        reinterpret_cast<uint32_t*>(storage + b0)[j ^ 1u] = bias0[wire::logical(k)];
        reinterpret_cast<uint32_t*>(storage + b1)[j] = bias1[col_for((j >> 8u) * 64u) * 256u + (j & 255u)];
    }
    if (!tid) {
        #pragma unroll
        for (unsigned s = 0; s < nstages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 3;" :: "r"(base + ready + s * 8) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 27;" :: "r"(base + empty + s * 8) : "memory");
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + inputs) : "memory");
        asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    const unsigned lane = tid & 127u, wg = tid >> 7;
    const unsigned r = (lane >> 5) * 16u + ((lane >> 2) & 7u) + ((lane & 1u) << 3);
    const unsigned k = part * 16u + ((lane & 2u) << 1);
    const unsigned raw = (k >> 6) * 4096 + r * 64 + (k & 63);
    const unsigned at = wg * 8192u + (raw ^ ((raw >> 3) & 48u));
    // Credit the eight X publishers including this CTA and the other half of W1.
    const unsigned peer = map_peer(base + empty, rank ^ (lane & 15u));
    const uint16_t recipients = uint16_t(__shfl_sync(0xffffffffu, 0x101u << part, 0));
    uint64_t hint;
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(hint));

    // Rotating by three keeps each of the last three W1 panels
    // in the correct slot for the beginning of the next row.
    auto choose = [&](unsigned step) { return (step - 3u * (step >> 5)) & 31u; };
    auto receive = [&](unsigned step, uint32_t* c) {
        const unsigned s = step % nstages;
        wait_peer(base + ready + s * 8, (step / nstages) & 1u);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        const unsigned stage = base + s * kPanelBytes;
        const uint64_t a = tpow_embed_v4::detail::desc_sw64(stage + wg * 8192u);
        const uint64_t b = wire::descriptor_high<32>() | (1u << 16) | ((stage + kXBytes) >> 4);
        #pragma unroll
        for (int j = 0; j < 128; ++j) cute::warpgroup_fence_operand(c[j]);
        cute::warpgroup_arrive();
        #pragma unroll
        for (unsigned j = 0; j < 4; ++j)
            mma(a + wire::mma_step<64,64>(j), b + wire::mma_step<32>(j), c, true, std::make_index_sequence<128>{});
        cute::warpgroup_commit_batch();
    };
    // All three slots need a fresh W1 at either 64-turn boundary.
    auto refill = [](unsigned step) { return (step & 2047u) < nstages || (step & 31u) >= nstages; };
    // Always collect the previous release, including retained W1.
    // Every thread must see the credit before the shared slot is reused.
    auto copy = [&](unsigned step) {
        const unsigned s = step % nstages;
        const unsigned bar = base + ready + s * 8, buf = base + s * kPanelBytes;
        if (step >= nstages) wait_peer(base + empty + s * 8, ((step / nstages) ^ 1u) & 1u);
        if (!tid && refill(step)) {
            const unsigned off = color * 16384u;
            const int8_t* src = weights1 + choose(step) * (4096u * 128u) + col_for(step >> 5) * 32768u + off;
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], 16384, [%2], %3, %4;"
                         :: "r"(buf + kXBytes + off), "l"(src), "r"(bar), "h"(recipients), "l"(hint) : "memory");
        }
    };
    // Eight ranks form each panel. Each contributes 1,024 bytes per group.
    auto publish = [&](unsigned step, uint32_t v, uint32_t w) {
        const unsigned s = step % nstages;
        const unsigned bar = base + ready + s * 8, buf = base + s * kPanelBytes;
        {
            // Adjacent eight-channel halves use the same pair of lanes.
            // One lane sends each of the 16-byte messages to an even
            // relative rank and the other to an odd one.
            unsigned local = buf + at;
            asm volatile("st.shared.u32 [%0], %1; st.shared.u32 [%0+8], %2;" :: "r"(local), "r"(v), "r"(w) : "memory");
            const uint32_t x = __shfl_xor_sync(0xffffffffu, v, 2);
            const uint32_t y = __shfl_xor_sync(0xffffffffu, w, 2);
            const uint32_t a0 = (lane & 2) ? x : v;
            const uint32_t a1 = (lane & 2) ? v : x;
            const uint32_t a2 = (lane & 2) ? y : w;
            const uint32_t a3 = (lane & 2) ? w : y;
            const unsigned route = (lane >> 1u) & 1u;
            #pragma unroll 2
            for (unsigned j = 0; j < 4; ++j) {
                const unsigned distance = ((j << 1) + route);
                if (distance) {
                    const unsigned dst = rank ^ distance;
                    send(map_peer(local & ~4u, dst), map_peer(bar, dst), a0, a1, a2, a3);
                }
            }
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync %0, 128;" :: "r"(1u + wg) : "memory");
        }
        if (!lane) expect(bar, ((!wg && refill(step)) ? 32768u : 0u) + 7168u);
    };
    if (!tid) preload(base, in0, row_for(0u), 0);
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    {
        wait_stage(base + inputs, 0u);
        const uint64_t a = tpow_embed_v4::detail::desc_sw64(base + x0 + wg * 4096);
        #pragma unroll 1
        for (unsigned p = 0; p < 2; ++p) {
            const unsigned step = p;
            const uint64_t b = tpow_embed_v4::detail::desc_sw64(base + w0 + choose(step) * 1024u);
            uint32_t fragment[8]{};
            cute::warpgroup_arrive();
            multiply16(a, b, fragment);
            cute::warpgroup_commit_batch();
            const unsigned off = choose(step) * 8u + (lane & 3u);
            const uint2 adj0 = reinterpret_cast<const uint2*>(storage + b0)[off];
            const uint2 adj1 = reinterpret_cast<const uint2*>(storage + b0)[off + 4];
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& f : fragment) cute::warpgroup_fence_operand(f);
            const uint32_t v = pairs(fragment, adj0, tid);
            const uint32_t w = pairs(fragment + 4, adj1, tid);
            copy(step);
            publish(step, v, w);
        }
    }
    #pragma unroll 1
    for (unsigned it = 0; it < kTilesPerBlock; ++it) {
        const uint64_t a = tpow_embed_v4::detail::desc_sw64(base + x0 + wg * 4096);
        uint32_t c[128];
        #pragma unroll
        for (int j = 0; j < 128; ++j) c[j] = next[j];
        #pragma unroll 1
        for (unsigned p = 2; p < 32; ++p) {
            const unsigned step = 32 * it + p;
            const uint64_t b = tpow_embed_v4::detail::desc_sw64(base + w0 + choose(step) * 1024u);
            uint32_t fragment[8]{};
            cute::warpgroup_arrive();
            multiply16(a, b, fragment);
            cute::warpgroup_commit_batch();
            const unsigned off = choose(step) * 8u + (lane & 3u);
            const uint2 adj0 = reinterpret_cast<const uint2*>(storage + b0)[off];
            const uint2 adj1 = reinterpret_cast<const uint2*>(storage + b0)[off + 4];
            receive(step - 2u, c);
            cute::warpgroup_wait<1>();
            #pragma unroll
            for (auto& f : fragment) cute::warpgroup_fence_operand(f);
            // The final multiply16 reading X0 has retired in every
            // group by the end of this rendezvous. Refill X0 while
            // the large product still uses its separate A buffer.
            if (p == 31u && it + 1u < kTilesPerBlock) {
                __syncthreads();
                if (!tid) preload(base, in0, row_for(it + 1u), 0);
            }
            const uint32_t v = pairs(fragment, adj0, tid);
            const uint32_t w = pairs(fragment + 4, adj1, tid);
            copy(step);
            publish(step, v, w);
            cute::warpgroup_wait<0>();
            give_back(peer, (step - 2u) % nstages);
        }
        // The last two receives in this tile are paired with
        // the first two input projections of the following tile.
        if (it + 1u < kTilesPerBlock) {
            wait_stage(base + inputs, (it + 1u) & 1u);
            const uint64_t a = tpow_embed_v4::detail::desc_sw64(base + x0 + wg * 4096);
            #pragma unroll 1
            for (unsigned p = 0; p < 2; ++p) {
                const unsigned step = 32 * (it + 1u) + p;
                const uint64_t b = tpow_embed_v4::detail::desc_sw64(base + w0 + choose(step) * 1024u);
                uint32_t fragment[8]{};
                cute::warpgroup_arrive();
                multiply16(a, b, fragment);
                cute::warpgroup_commit_batch();
                const unsigned off = choose(step) * 8u + (lane & 3u);
                const uint2 adj0 = reinterpret_cast<const uint2*>(storage + b0)[off];
                const uint2 adj1 = reinterpret_cast<const uint2*>(storage + b0)[off + 4];
                receive(step - 2u, c);
                cute::warpgroup_wait<1>();
                #pragma unroll
                for (auto& f : fragment) cute::warpgroup_fence_operand(f);
                const uint32_t v = pairs(fragment, adj0, tid);
                const uint32_t w = pairs(fragment + 4, adj1, tid);
                copy(step);
                publish(step, v, w);
                cute::warpgroup_wait<0>();
                give_back(peer, (step - 2u) % nstages);
            }
        } else {
            const unsigned last = it * 32 + 31;
            receive(last - 1u, c);
            receive(last, c);
            cute::warpgroup_wait<0>();
            give_back(peer, (last - 1u) % nstages);
            give_back(peer, last % nstages);
        }
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        const unsigned col = col_for(it) * 256u;
        epilogue<true>(c, row_for(it), col, reinterpret_cast<const uint32_t*>(storage + b1) + (it >> 6) * 256u, out, next);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
} // namespace fused_input
