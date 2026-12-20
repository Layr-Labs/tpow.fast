#pragma once
#include "half_input.cuh"

namespace half_device {
using namespace half_input;
using tpow_embed_v4::EmbedInput;
using tpow_embed_v4::kInputStages;

__device__ __forceinline__ void put(unsigned* p) {
    [[maybe_unused]] unsigned used;
    asm volatile("atom.acq_rel.gpu.global.add.u32 %0,[%1],1;" : "=r"(used) : "l"(p) : "memory");
}
template<unsigned Expected>
__device__ __forceinline__ void get(const unsigned* p) {
    unsigned seen;
    do {
        asm volatile("ld.acquire.gpu.global.u32 %0,[%1];" : "=r"(seen) : "l"(p) : "memory");
    } while (seen < Expected);
}

// Ranks 12 and 13 generate the first 384 rows of a band.
// Ranks 14 and 15 generate the rest. The two readers in a
// rank publish independently after their last output store.
constexpr unsigned BM = 128u, BN = 256u, CN = 2u, NC = 16u / CN;
constexpr unsigned A = BM * 64u, B = BN * 64u;
constexpr unsigned BAR = kInputStages * A + NC * B, BIAS_OFF = BAR + 256u;
static_assert(BIAS_OFF + NC * 1024 == tpow_embed_v4::embed_panel_v4_smem_bytes<CN>());
static_assert(BIAS_OFF + NC * 1024 <= kSmem && kInputStages == 4u);
constexpr uint32_t ACC_OFFSET = 0u;

__device__ __forceinline__ void initialize(unsigned char* smem, unsigned base,
        const int8_t* w0, const uint32_t* b0_adj) {
    using namespace tpow_embed_v4::detail;
    const unsigned col = blockIdx.x & 1u;
    const uint32_t full = base + BAR;
    const uint32_t empty = full + kInputStages * 8;
    constexpr unsigned publishers = 1u, readers = 4u;
    const unsigned tid = threadIdx.x;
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
    }
    // K is contiguous in the packed 64-term matrix. Each
    // producer owns one column in each pair of 256 columns.
    // The local SW64 image is identical to the layout used
    // by the independent input product.
    static_assert(B == 16384u && NC == 8u && CN == 2u);

    #pragma unroll 1
    for (unsigned group = 0; group < 3u; ++group) {
        #pragma unroll 8
        for (unsigned i = 0; i < 8u; ++i) {
            const unsigned v = tid + (group * 8u + i) * 384u;
            if (v < NC * B / 16u) {
                const unsigned panel = v / 1024u, j = v % 1024u;
                const unsigned read_v = (panel * CN + col) * 1024u + j;
                const unsigned write_v = kInputStages * (A / 16u) + (v ^ ((v >> 3u) & 3u));
                asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                             :: "r"(base + write_v * 16u), "l"(w0 + read_v * 16u) : "memory");
            }
        }
        asm volatile("cp.async.commit_group;" ::: "memory");
    }
    asm volatile("cp.async.wait_group 0;" ::: "memory");
    __syncthreads();
    // Publish data to the asynchronous proxy before the
    // shared cluster barrier at the end of initialization.
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
}

__device__ __forceinline__ void generate(unsigned char* smem, unsigned base,
        const EmbedInput* input, unsigned x0_row_base, int8_t* y_panel, unsigned* signal) {
    using namespace tpow_embed_v4::detail;
    using tpow_embed_v4::kQMul;
    const unsigned pair = (blockIdx.x >> 1u) & 1u, col = blockIdx.x & 1u;
    const uint32_t full = base + BAR;
    const uint32_t empty = full + kInputStages * 8;
    const int tid = threadIdx.x, wg = tid / 128, warp_in_wg = tid / 32 % 4;
    const int gid = tid % 32 / 4, t = tid % 4;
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
    if (wg == 2) {
        const tpow::PrgMidstate x_mid = input->mid;
        const uint64_t x_first = input->first;
        const uint32_t x_blocks = input->blocks;
        for (unsigned step = 0; step < 3u * turns; ++step) {
            const unsigned slot = step % kInputStages;
            const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
            const unsigned local = source_row(x0_row_base, pair, step) * 2u + q;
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
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(base + dst), "r"(12u + 2u * pair + (col ^ 1u)));
            // The partner observes exactly 128 lanes * 32 bytes per slot.
            uint32_t remote_full;
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote_full)
                         : "r"(full + slot * 8u), "r"(12u + 2u * pair + (col ^ 1u)));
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
        for (unsigned step = 0; step < 3u * turns; ++step) {
            const unsigned slot = step % kInputStages;
            wait_pair(full + slot * 8u, (step / kInputStages) & 1u);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            uint64_t da = desc_sw64(base + slot * A + wg * 4096);
            const unsigned turn = step / 3u;
            if (turn >= bands && step % 3u == 0u) {
                if ((tid & 127) == 0) get<64>(signal + retire + turn - bands);
                asm volatile("barrier.sync %0, 128;" :: "r"(2 + wg) : "memory");
            }
            const int r0 = int(ring_row(pair, step)) + wg * 64 + warp_in_wg * 16 + gid;
            const unsigned xvec0 = wire::xvec<64>(r0 & 63, t);
            // In the banded format across a pair of CTAs, one p
            // increment spans four 128-channel planes.
            static_assert(tpow_schedule::kActRows % 64 == 0 && CN == 2);
            int8_t* dst_first = y_panel + tpow_schedule::act_offset(unsigned(col * 2), unsigned(r0 & ~63)) + xvec0;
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
                        uint32_t r00 = c[a0 + 0] * kQMul + bz.y;
                        uint32_t r01 = c[a0 + 1] * kQMul + bz.x;
                        uint32_t r10 = c[a0 + 2] * kQMul + bz.y;
                        uint32_t r11 = c[a0 + 3] * kQMul + bz.x;
                        uint32_t r02 = c[a0 + 4] * kQMul + bz.w;
                        uint32_t r03 = c[a0 + 5] * kQMul + bz.z;
                        uint32_t r12 = c[a0 + 6] * kQMul + bz.w;
                        uint32_t r13 = c[a0 + 7] * kQMul + bz.z;
                        z0[q] = tpow_embed_v4::detail::pack_top(r00, r01, r02, r03);
                        z1[q] = tpow_embed_v4::detail::pack_top(r10, r11, r12, r13);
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
            if (step % 3u == 2u && (tid & 127) == 0) put(signal + turn);
            if ((tid & 127) < 2) release_slot(empty + slot * 8u, 12u + 2u * pair + unsigned(tid & 1));
        }
    }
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

template<int Size>
__device__ __forceinline__ void read_bands(const int8_t* x, const int8_t* w,
        const uint32_t* bias, int8_t* y, unsigned* signal, Plan p,
        unsigned char* storage, unsigned base) {
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8u * kStages;
    const unsigned tid = threadIdx.x;
    const auto* cached = reinterpret_cast<const uint32_t*>(storage + kBiasOffset);
    const unsigned peers = p.xm | p.wm;
    const unsigned col = p.column;
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned peer_empty = map_peer(empty, tid & (Size - 1u));
    uint64_t pol_ef, pol_el;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));

    constexpr unsigned slice = Size == 16 ? 12288u : 24576u;
    const unsigned plane = Size == 16 ? (col >> 1u) & 1u : col & 1u;
    const unsigned within = Size == 16 ? (col & 1u) * slice : 0u;
    const unsigned xdst = plane * kXStep + within;
    const int8_t* row_base = x + act_offset_tile(plane, p.local) + within;
    const int8_t* column_base = w + col * 65536u + p.offset;
    const uint16_t xm = uint16_t(__shfl_sync(0xffffffffu, p.xm, 0));
    const uint16_t wm = uint16_t(__shfl_sync(0xffffffffu, p.wm, 0));
    const unsigned portion = __shfl_sync(0xffffffffu, p.length, 0);
    auto issue = [&](unsigned g) {
        const unsigned it = g >> 4u, slot = g & 1u;
        const auto tx = linear_request(0u, g);
        const unsigned dst = base + slot * kStageBytes;
        const unsigned bar = ready + 8u * slot;
        if constexpr (Size == 16) {
            if (p.rolling && (g & 15u) == 0u) {
                get<8>(signal + it);
                asm volatile("fence.proxy.async.global;" ::: "memory");
            }
        }
        if (g >= 2u) wait_empty(empty + slot * 8u, 1u ^ ((g >> 1u) & 1u));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
        if (g == 0u) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset), "l"(bias + col * 256u),
                            "r"(bar), "n"(kBiasBytes) : "memory");
        }
        const unsigned panel = tx.w / (4096u * 128u);
        const unsigned offset = (32u * input_turn(p, it) + panel) * kActStride;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + xdst), "l"(row_base + offset), "r"(bar), "h"(xm),
                        "l"(pol_ef), "n"(slice) : "memory");
        if (tx.weights) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(dst + kXBytes + p.offset), "l"(column_base + tx.w), "r"(bar),
                            "h"(wm), "l"(pol_el), "r"(portion) : "memory");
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
    const unsigned ax0 = __shfl_sync(0xffffffffu, ax, 0);
    const unsigned bw0 = __shfl_sync(0xffffffffu, bw, 0);

    #pragma unroll 1
    for (unsigned iter = 0; iter < turns; ++iter) {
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
            // The TMA read is complete before storage is
            // returned. Other groups read only shared memory.
            if constexpr (Size == 16) {
                if (p.rolling && t == 15u && tid == 0) {
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    put(signal + retire + iter);
                }
            }
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (unsigned h = 0; h < 8; ++h) {
                const unsigned k = h & 3u;
                const unsigned aa = ax0 + (h >> 2u) * (kXStep / 16) + (k / 2u) * 256u + (k % 2u) * 2u;
                const unsigned bb = bw0 + (h >> 2u) * (kWStep / 16) + wire::mma_step<TPOW_W_SWIZZLE>(k);
                mma(xhigh | uint64_t(aa + s * (kStageBytes / 16)),
                    high | uint64_t(bb + s * (kStageBytes / 16)),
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
        epilogue<true>(c, int(output_tile(p, iter)), col * 256u, cached, y, next);
    }
}

template<int Size>
__global__ void __launch_bounds__(384) __cluster_dims__(Size, 1, 1)
together(const int8_t* __restrict__ prefix, int8_t* __restrict__ ring,
         const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
         int8_t* __restrict__ y, unsigned* __restrict__ signal,
         const EmbedInput* __restrict__ input, unsigned x0_row_base,
         const int8_t* __restrict__ w0, const uint32_t* __restrict__ b0) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const Plan p = plan<Size>(blockIdx.x, layer_order);
    if (p.produced) {
        initialize(storage, base, w0, b0);
    } else if (threadIdx.x == 0) {
        const unsigned ready = base + kStages * kStageBytes, empty = ready + 8u * kStages;
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(__popc(p.xm | p.wm)));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    if (p.produced) generate(storage, base, input, x0_row_base, ring, signal);
    else read_bands<Size>(p.rolling ? ring : prefix, w, bias, y, signal, p, storage, base);
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
} // namespace half_device
