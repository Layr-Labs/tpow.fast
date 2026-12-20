#pragma once
// The same W0 tile, input producer, bias and output layout as
// embed_panel_v4_kernel. Four blocks feed the first hidden layer
// through complete 768-row bands in a separate part of the page bank.
namespace streaming {
using namespace tpow_embed_v4;

// Keep eight W0 panels in each CTA. Stage X0 in a ring of 8192-byte slots.
template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
feed_kernel(
    const EmbedInput* __restrict__ input,
    const __grid_constant__ CUtensorMap tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ y_panel,
    unsigned* posted,
    unsigned* consumed,
    unsigned* retry)
{
    using namespace tpow_embed_v4::detail;
    constexpr int M_tiles = int(feed::generated) * 6;
    constexpr int x0_row_base = int(feed::prefix) * 768;
    static_assert(CN == 2);
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = kInputStages * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const int first = blockIdx.x / CN, col = blockIdx.x % CN;
    // Two pairs of blocks write a 768-row band in three steps.
    constexpr int stride = 2;
    if (first >= M_tiles) return;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + kInputStages * 8;
    const uint32_t empty = weights + 8;
    constexpr unsigned publishers = 128 / 128;
    constexpr unsigned readers = 2 * 256 / 128;
    static_assert(16 * kInputStages + 8 <= 128);
    // A completed reader group releases both producers.
    auto release_slot = [](uint32_t bar, unsigned peer) {
        uint32_t addr;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(addr) : "r"(bar), "r"(peer));
#if (__CUDACC_VER_MAJOR__ > 12) || (__CUDACC_VER_MAJOR__ == 12 && __CUDACC_VER_MINOR__ >= 8)
        // The readers only dereference their own local shared slot, and only signal after wait_group 0.
        asm volatile("fence.release.sync_restrict::shared::cta.cluster;\n"
                     "mbarrier.arrive.relaxed.cluster.shared::cluster.b64 _, [%0];"
                     :: "r"(addr) : "memory");
#else
        asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                     :: "r"(addr) : "memory");
#endif
    };
    auto wait_pair = [](uint32_t bar, unsigned phase) {
        asm volatile("{ .reg .pred p;\n"
                     "spin: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1, 10000000;\n"
                     "@!p bra spin; }" :: "r"(bar), "r"(phase) : "memory");
    };
    const int tid = threadIdx.x, wg = tid / 128, warp_in_wg = tid / 32 % 4;
    const int gid = tid % 32 / 4, t = tid % 4;
    const uint32_t status = base + BAR + 128u + 4u * unsigned(wg);
    if ((tid == 0) || (tid == 128))
        asm volatile("st.shared.u32 [%0], 0;" :: "r"(status) : "memory");
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    // Reverse each bias pair at setup and reverse back at the IMAD.
    for (int j = tid; j < NC * BN; j += 384) {
        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | ((j & 1) ^ 1))];
    }
    if (tid == 0) {
        #pragma unroll
        for (unsigned j = 0; j < kInputStages; ++j) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(full + j * 8), "r"(publishers) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + j * 8), "r"(readers) : "memory");
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
        asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + kInputStages * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }

    // Both remote shared arrays must exist before either warpgroup writes.
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    // Split producer (wg == 2) and consumer (wg < 2) loops so ptxas allocates disjoint
    // register live ranges (eliminating 26 LDG/tile in wg == 2 with 0 spills in wg < 2).
    if (wg == 2) {
        const tpow::PrgMidstate x_mid = input->mid;
        const uint64_t x_first = input->first;
        const uint32_t x_blocks = input->blocks;
        unsigned step = 0;
        for (int mt = first; mt < M_tiles; mt += stride, ++step) {
            const unsigned slot = step % kInputStages;
            const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
            const unsigned local = unsigned(x0_row_base + mt * BM) * 2u + q;
            uint32_t w[8]{};
            if (local < x_blocks) {
                tpow::prg_block_mid(x_mid, x_first + local, w);
                #pragma unroll
                for (auto& word : w) word = tpow::bswap32(word);
            }
            if (step >= kInputStages) wait_pair(empty + slot * 8u, ((step / kInputStages) ^ 1u) & 1u);
            const unsigned off = q * 32u;
            const unsigned dst = slot * A + (off ^ ((off >> 3) & 48u));
            *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
            *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
            uint32_t remote;
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(base + dst), "r"(col ^ 1));
            // The partner observes exactly 128 lanes * 32 bytes per slot.
            uint32_t remote_full;
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote_full)
                         : "r"(full + slot * 8u), "r"(col ^ 1));
            asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(remote_full) : "memory");
            asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "r"(remote_full) : "memory");
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync 1, 128;" ::: "memory");
            // Publish local stores and add this group's share of its peer's byte count together.
            if ((tid & 127) == 0) {
                asm volatile("mbarrier.arrive.expect_tx.release.cta.shared::cta.b64 _, [%0], %1;"
                             :: "r"(full + slot * 8u), "r"(4096u) : "memory");
            }
        }
    } else {
        wait_parity(weights, 0);
        unsigned step = 0;
        for (int mt = first; mt < M_tiles; mt += stride, ++step) {
            const unsigned slot = step % kInputStages;
            wait_pair(full + slot * 8u, (step / kInputStages) & 1u);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            uint64_t da = desc_sw64(base + slot * A + wg * 4096);
            const unsigned band = step / 3u;
            if (!(step % 3u) && band >= feed::depth) {
                if (!(tid & 127) &&
                    !flow_await(consumed + band - feed::depth, 64u, retry)) {
                    // This group will never write a live slot again.
                    asm volatile("st.shared.u32 [%0], %1;"
                                 :: "r"(status), "n"(feed::depth) : "memory");
                }
                asm volatile("barrier.sync %0, 128;" :: "r"(2 + wg) : "memory");
            }
            const unsigned drain = flow_state(status);
            int8_t* const ring = y_panel +
                size_t((band % feed::depth) + drain) * feed::band_bytes;
            const int r0 = (mt % 6) * BM + wg * 64 + warp_in_wg * 16 + gid;
            const unsigned xvec0 = wire::xvec<64>(r0 & 63, t);
            // In the banded format across a pair of CTAs, one p
            // increment spans four 128-channel planes.
            static_assert(tpow_schedule::kActRows % 64 == 0 && CN == 2);
            int8_t* dst_first = ring + tpow_schedule::act_offset(unsigned(col * 2), unsigned(r0 & ~63)) + xvec0;
            // One 128-column half uses 64 accumulators. Every issue
            // commits exactly two K32 instructions in the same order.
            auto issue = [&](uint32_t (&c)[64], int p, int half) {
                const uint64_t db = desc_sw64(base + kInputStages * A + p * B + half * (B / 2));
                mma_64x128x32(da, db, c, ACC_OFFSET != 0u, std::make_index_sequence<64>{});
                mma_64x128x32(da + 2, db + 2, c, true, std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
            };
            auto store = [&](uint32_t (&c)[64], int p, int half) {
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF)
                                         + p * 256 + half * 128;
                int8_t* dst0 = dst_first + (4u * p + half) * tpow_schedule::kActStride;
                #pragma unroll
                for (int g = 0; g < 2; ++g) {
                    uint32_t z0[4], z1[4];
                    #pragma unroll
                    for (int q = 0; q < 4; ++q) {
                        uint4 bz = reinterpret_cast<const uint4*>(b_tile + g * 64)[q * 4 + t];
                        int a0 = g * 32 + q * 8;
                        uint32_t r00 = c[a0 + 0] * tpow_embed_v4::kQMul + bz.y;
                        uint32_t r01 = c[a0 + 1] * tpow_embed_v4::kQMul + bz.x;
                        uint32_t r10 = c[a0 + 2] * tpow_embed_v4::kQMul + bz.y;
                        uint32_t r11 = c[a0 + 3] * tpow_embed_v4::kQMul + bz.x;
                        uint32_t r02 = c[a0 + 4] * tpow_embed_v4::kQMul + bz.w;
                        uint32_t r03 = c[a0 + 5] * tpow_embed_v4::kQMul + bz.z;
                        uint32_t r12 = c[a0 + 6] * tpow_embed_v4::kQMul + bz.w;
                        uint32_t r13 = c[a0 + 7] * tpow_embed_v4::kQMul + bz.z;
                        z0[q] = pack_top(r00, r01, r02, r03);
                        z1[q] = pack_top(r10, r11, r12, r13);
                    }
                    int8_t* dst_g = dst0 + g * 4096;
                    uint64_t store_pol;
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(store_pol));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]), "l"(store_pol) : "memory");
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]), "l"(store_pol) : "memory");
                }
            };
            uint32_t lo[64]{}, hi[64]{};
            #pragma unroll 1
            for (int p = 0; p < NC; ++p) {
                #pragma unroll
                for (int i = 0; i < 64; ++i) {
                    lo[i] = hi[i] = ACC_OFFSET;
                    cute::warpgroup_fence_operand(lo[i]);
                    cute::warpgroup_fence_operand(hi[i]);
                }
                cute::warpgroup_arrive();
                issue(lo, p, 0);
                issue(hi, p, 1);
                cute::warpgroup_wait<1>();
                store(lo, p, 0);
                cute::warpgroup_wait<0>();
                store(hi, p, 1);
            }
            asm volatile("barrier.sync %0, 128;" :: "r"(2 + wg) : "memory");
            if (!(tid & 127) && step % 3u == 2u && !drain)
                flow_signal(posted + band);
            if ((tid & 127) < 2) release_slot(empty + slot * 8u, unsigned(tid & 1));
        }
    }
    // Both destinations stay live until all remote operations have ended.
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
} // namespace streaming
