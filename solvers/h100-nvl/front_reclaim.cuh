// Time-sliced 4-SM L0 (64x128 double-buffered pipelined) + 4-SM Sup L1/L2 (128x256) reclaim
// for Hopper sm_90a (CUDA 13+). Uses 2-bank uGPU_A-homed X1 ring, 1-page bijective steal arena
// (X1_steal in uGPU_A, Y1_steal in uGPU_B, reusing existing y1r[0] TMA map), 0-cycle overlapped
// W0 reload, and a causally ordered dynamic work-bound V = steps - P_actual.
#pragma once

#if TPOW_FRONT_RECLAIM

namespace tpow_front_reclaim {

constexpr unsigned kW0Off        = 0u;        // 131,072 B (8 x 16 KiB W0; overlapped with 3 x 48 KiB hidden stages)
constexpr unsigned kX0StealOff   = 131072u;   //   8,192 B (128 x 64 SW64 X0 for stolen 128-row group; disjoint from W0!)
constexpr unsigned kX0RingOff    = 147456u;   //  49,152 B (6 x 8,192 B X0 slots; never overwritten by hidden tiles)
constexpr unsigned kW0BiasOff    = 196608u;   //   8,192 B (8 x 1,024 B W0 bias; never overwritten)
constexpr unsigned kStealBiasOff = 204800u;   //   1,024 B (256 x 4 B Sup L1/L2 bias)
constexpr unsigned kBarOff       = 205824u;   //   1,024 B (mbarriers + control words + ReclaimState)
constexpr unsigned kDigestSyOff  = 206848u;   //  16,896 B (32 x 132 x 4 B DeferredDigest scratch; never overwritten)
constexpr unsigned kTotalSmem    = kDigestSyOff + tpow_embed_v4::kRunUnits * 132u * 4u;
static_assert(kX0RingOff == 3u * 49152u);
static_assert(kTotalSmem <= kSmem);

// Offsets inside kBarOff (all 8B aligned):
constexpr unsigned kFullBarOff       = kBarOff + 0u;    // 6 x 8 B = 48 B
constexpr unsigned kEmptyBarOff      = kBarOff + 48u;   // 6 x 8 B = 48 B
constexpr unsigned kW0BarOff         = kBarOff + 96u;   // 8 B
constexpr unsigned kPairBarOff       = kBarOff + 104u;  // 8 B (WG0+WG1-only 2-CTA cluster sync)
constexpr unsigned kStealReadyBarOff = kBarOff + 112u;  // 3 x 8 B = 24 B
constexpr unsigned kStealEmptyBarOff = kBarOff + 136u;  // 3 x 8 B = 24 B
constexpr unsigned kCmdBarOff        = kBarOff + 160u;  // 2 x 8 B = 16 B (st.async cmd delivery)
constexpr unsigned kVBoundOff        = kBarOff + 176u;  // 4 B (uint32_t, WG0 -> WG2 handoff)
constexpr unsigned kCmdOff           = kBarOff + 180u;  // 2 x 4 B = 8 B (double-buffered cmd)
constexpr unsigned kStateOff         = kBarOff + 192u;  // ReclaimState (92 B <= 832 B remaining)

struct ReclaimState {
    uint32_t turn;
    uint32_t V;
    uint32_t p_started;
    uint32_t g_cur;
    uint32_t tile_j;
    uint32_t mode;          // 0=PRE_REGULAR, 1=POST_REGULAR, 2=POST_STEAL_L0, 3=DRAIN
    uint32_t frozen;
    uint32_t need_l0;
    uint32_t w0_dirty;
    uint32_t w0_phase;
    uint32_t pair_phase;
    uint32_t cmd_slot;
    uint32_t cmd_phase;
    uint32_t sup_par;
    uint32_t cur_reload;
    uint32_t max_steal;
    uint32_t v_pub;
    uint32_t v_acq;
    uint32_t rem_empty_base;
    uint32_t rem_pair_bar;
    uint32_t rem_steal_empty_base;
    uint32_t rem_cmd_addr;
    uint32_t rem_cmd_bar;
};
static_assert(kStateOff + sizeof(ReclaimState) <= kDigestSyOff);

__device__ __forceinline__ unsigned fr_output_panel(unsigned p, unsigned col) {
    return (p >> 1u) * 4u + 2u * col + (p & 1u);
}

template <size_t... I>
__device__ __forceinline__ void mma_64x128x32_u8s8(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x128x32_S32U8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x128x32_S32U8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

template <size_t... I>
__device__ __forceinline__ void mma_64x256x32_s8s8(uint64_t a, uint64_t b, uint32_t* c, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., ScaleOut::One);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., ScaleOut::One);
#endif
#else
    (void)a; (void)b; (void)c;
#endif
}

__device__ __forceinline__ void wait_parity_cluster(unsigned bar, unsigned parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ void sync_pair_wg01(unsigned pair_bar, unsigned rem_pair_bar,
                                               unsigned& pair_phase, unsigned tid) {
    asm volatile("barrier.sync 6, 256;" ::: "memory");
    if (tid == 0u) {
        asm volatile("mbarrier.arrive.release.cta.shared::cta.b64 _, [%0];" :: "r"(pair_bar) : "memory");
        asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];" :: "r"(rem_pair_bar) : "memory");
    }
    wait_parity_cluster(pair_bar, pair_phase);
    pair_phase ^= 1u;
}

// Generate 128 x 64 SW64 U8-recentered X0 directly into smem_dst using WG0+WG1 (256 threads = 1 block/thread).
__device__ __forceinline__ void gen_x0_steal_128(const tpow_embed_v4::EmbedInput* __restrict__ input,
                                                 unsigned row_base, uint8_t* __restrict__ smem_dst, unsigned tid) {
    const unsigned q = tid;
    const unsigned local = row_base * 2u + q;
    uint32_t w[8]{};
    if (local < input->blocks) {
        tpow::prg_block_mid(input->mid, input->first + local, w);
        #pragma unroll
        for (int k = 0; k < 8; ++k) w[k] = tpow::bswap32(w[k]);
    }
    #pragma unroll
    for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
    const unsigned off = q * 32u;
    const unsigned sw_off = off ^ ((off >> 3u) & 48u);
    *reinterpret_cast<uint4*>(smem_dst + sw_off) = make_uint4(w[0], w[1], w[2], w[3]);
    *reinterpret_cast<uint4*>(smem_dst + (sw_off ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
}

// Store one 64x128 half-panel of L0 output (2 groups of 64 cols: g_loc = 0, 1).
template <bool StealDest>
__device__ __forceinline__ void store_l0_half(const uint32_t* __restrict__ c,
                                              const uint32_t* __restrict__ b_half,
                                              int8_t* __restrict__ dst_half,
                                              unsigned t, uint64_t pol) {
    #pragma unroll
    for (int g_loc = 0; g_loc < 2; ++g_loc) {
        int8_t* base_r0 = dst_half + (g_loc ? (StealDest ? 16384u : 12288u) : 0u);
        uint32_t o0[4], o1[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const uint4 z = reinterpret_cast<const uint4*>(b_half + g_loc * 64)[j * 4 + t];
            const uint32_t b0 = z.y, b1 = z.x, b2 = z.w, b3 = z.z;
            const int a = g_loc * 32 + j * 8;
            o0[j] = tpow_embed_v4::detail::pack_top(
                c[a + 0] * tpow_embed_v4::kQMul + b0, c[a + 1] * tpow_embed_v4::kQMul + b1,
                c[a + 4] * tpow_embed_v4::kQMul + b2, c[a + 5] * tpow_embed_v4::kQMul + b3);
            o1[j] = tpow_embed_v4::detail::pack_top(
                c[a + 2] * tpow_embed_v4::kQMul + b0, c[a + 3] * tpow_embed_v4::kQMul + b1,
                c[a + 6] * tpow_embed_v4::kQMul + b2, c[a + 7] * tpow_embed_v4::kQMul + b3);
        }
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(pol) : "memory");
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(pol) : "memory");
    }
}

// Run 1 regular L0 strip (4 chunks x 3 lanes x 4 halves = 48 half-panels of 64x128).
// Each lane runs a straight-line 4-half double-buffered pipeline (pending==0 at loop backedge -> 0 C7514!).
__device__ __forceinline__ void run_l0_regular_strip(unsigned base, uint8_t* __restrict__ smem,
                                                     unsigned turn, unsigned feed_pair, unsigned col,
                                                     unsigned rem_empty_base, unsigned tid) {
    using namespace tpow_embed_v4::detail;
    constexpr uint64_t kDescHi = (2ull << 62) | (32ull << 32);
    unsigned tid_l = tid;
    asm volatile("" : "+r"(tid_l));
    const unsigned wg = tid_l >> 7u;
    const unsigned warp_in_wg = (tid_l >> 5u) & 3u;
    const unsigned gid = (tid_l & 31u) >> 2u;
    const unsigned t = tid_l & 3u;
    const unsigned vec = wire::xvec<64>(warp_in_wg * 16u + gid, t);
    const unsigned slot_base = (turn & 1u) ? 3u : 0u;
    const unsigned x_phase = (turn >> 1u) & 1u;
    const unsigned full_bar = base + kFullBarOff;
    const unsigned empty_bar = base + kEmptyBarOff;

    // Wait for all 3 X0 slots of this strip (WG2 runs >= 1 strip ahead).
    wait_parity(full_bar + (slot_base + 0u) * 8u, x_phase);
    wait_parity(full_bar + (slot_base + 1u) * 8u, x_phase);
    wait_parity(full_bar + (slot_base + 2u) * 8u, x_phase);
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

    uint64_t pol_ef;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    const uint32_t* const bias_base = reinterpret_cast<const uint32_t*>(smem + kW0BiasOff);

    #pragma unroll 1
    for (unsigned chunk = 0u; chunk < 4u; ++chunk) {
        const unsigned wp_base = (chunk ^ ((turn & 1u) ? 3u : 0u)) * 2u;
        const unsigned db0 = __shfl_sync(0xffffffffu, ((base + kW0Off + wp_base * 16384u) >> 4u) | (1u << 16u), 0);

        #pragma unroll 1
        for (unsigned lane = 0u; lane < 3u; ++lane) {
            const unsigned da_lo = __shfl_sync(0xffffffffu, ((base + kX0RingOff + (slot_base + lane) * 8192u + wg * 4096u) >> 4u) | (1u << 16u), 0);
            const unsigned u = 2u * lane + wg;
            const unsigned rg = 2u * feed_pair + (u >= 3u ? 1u : 0u);
            const unsigned sub64 = u >= 3u ? (u - 3u) : u;
            const unsigned q0 = x1_base(rg, 4u * chunk + 2u * col + 0u, turn);
            const unsigned q1 = x1_base(rg, 4u * chunk + 2u * col + 1u, turn);
            int8_t* const dst_p0 = c_x1_origin + size_t(q0) * 4096u + sub64 * 24576u + vec;
            int8_t* const dst_p1 = c_x1_origin + size_t(q1) * 4096u + sub64 * 24576u + vec;
            const uint32_t* const b_p0 = bias_base + wp_base * 256u;

            uint32_t c0[64], c1[64];
            #pragma unroll
            for (auto& v : c0) asm volatile("" : "=r"(v));
            #pragma unroll
            for (auto& v : c1) asm volatile("" : "=r"(v));

            // Half 0 (p=0, h=0) -> c0
            cute::warpgroup_arrive();
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0),      c0, false, std::make_index_sequence<64>{});
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 2u), c0, true,  std::make_index_sequence<64>{});
            cute::warpgroup_commit_batch();

            // Overlap 2-bank credit wait behind first 64x128 WGMMA of chunk 0, lane 0.
            if (chunk == 0u && lane == 0u && turn >= 2u) {
                if (tid_l == 0u) {
                    const uint32_t* credit = c_pipe.sup_cons_done + 2u * (turn - 2u) + feed_pair;
                    unsigned count;
                    do {
                        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(count) : "l"(credit) : "memory");
                        if (count != 32u) asm volatile("nanosleep.u32 256;" ::: "memory");
                    } while (count != 32u);
                }
                asm volatile("barrier.sync 5, 256;" ::: "memory");
            }

            // Half 1 (p=0, h=1) -> c1; retire & store Half 0 from c0
            cute::warpgroup_arrive();
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0 + 512u), c1, false, std::make_index_sequence<64>{});
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 514u), c1, true,  std::make_index_sequence<64>{});
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<1>();
            #pragma unroll
            for (auto& v : c0) cute::warpgroup_fence_operand(v);
            store_l0_half<false>(c0, b_p0, dst_p0, t, pol_ef);

            // Half 2 (p=1, h=0) -> c0; retire & store Half 1 from c1
            #pragma unroll
            for (auto& v : c0) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0 + 1024u), c0, false, std::make_index_sequence<64>{});
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 1026u), c0, true,  std::make_index_sequence<64>{});
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<1>();
            #pragma unroll
            for (auto& v : c1) cute::warpgroup_fence_operand(v);
            store_l0_half<false>(c1, b_p0 + 128u, dst_p0 + 1048576u, t, pol_ef);

            // Half 3 (p=1, h=1) -> c1; retire & store Half 2 from c0
            #pragma unroll
            for (auto& v : c1) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0 + 1536u), c1, false, std::make_index_sequence<64>{});
            mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 1538u), c1, true,  std::make_index_sequence<64>{});
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<1>();
            #pragma unroll
            for (auto& v : c0) cute::warpgroup_fence_operand(v);
            store_l0_half<false>(c0, b_p0 + 256u, dst_p1, t, pol_ef);

            // Drain Half 3 from c1 (pending == 0 at loop backedge!)
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c1) cute::warpgroup_fence_operand(v);
            store_l0_half<false>(c1, b_p0 + 384u, dst_p1 + 1048576u, t, pol_ef);
        }

        // Publish quarter chunk and (on chunk==3) release all 3 X0 slots.
        asm volatile("barrier.sync 4, 256;" ::: "memory");
        if (tid_l == 0u) {
            const unsigned pub = 2u * (4u * turn + chunk) + (col ^ (turn & 1u));
            asm volatile("st.release.gpu.global.u32 [%0], %1;"
                         :: "l"(c_pipe.sup_prod_done + 2u * pub + feed_pair), "r"(1u) : "memory");
            if (chunk == 3u) {
                #pragma unroll
                for (unsigned l = 0u; l < 3u; ++l) {
                    const unsigned s = slot_base + l;
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(empty_bar + s * 8u) : "memory");
                    asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(rem_empty_base + s * 8u) : "memory");
                }
            }
        }
    }
}

// Run L0 for one stolen 128-row group (role 5 only, W0 already resident in SMEM [0..128 KiB)) -> X1_steal[0] (uGPU_A).
// 4 panel-pairs x 4 halves = 16 halves, straight-line double-buffered per pair (pending==0 at backedge -> 0 C7514!).
__device__ __forceinline__ void run_l0_steal_128(unsigned base, uint8_t* __restrict__ smem,
                                                 const tpow_embed_v4::EmbedInput* __restrict__ input,
                                                 unsigned strip, unsigned row128, unsigned col, unsigned tid) {
    constexpr uint64_t kDescHi = (2ull << 62) | (32ull << 32);
    gen_x0_steal_128(input, (strip * 6u + row128) * 128u, smem + kX0StealOff, tid);
    asm volatile("fence.proxy.async.shared::cta; barrier.sync 6, 256;" ::: "memory");

    unsigned tid_l = tid;
    asm volatile("" : "+r"(tid_l));
    const unsigned wg = tid_l >> 7u;
    const unsigned warp_in_wg = (tid_l >> 5u) & 3u;
    const unsigned gid = (tid_l & 31u) >> 2u;
    const unsigned t = tid_l & 3u;
    const unsigned vec = wire::xvec<64>(warp_in_wg * 16u + gid, t);
    const unsigned da_lo = __shfl_sync(0xffffffffu, ((base + kX0StealOff + wg * 4096u) >> 4u) | (1u << 16u), 0);
    const uint32_t* const bias_base = reinterpret_cast<const uint32_t*>(smem + kW0BiasOff);
    uint64_t pol_en;
    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));

    #pragma unroll 1
    for (unsigned pg = 0u; pg < 4u; ++pg) {
        const unsigned p0 = 2u * pg;
        const unsigned db0 = __shfl_sync(0xffffffffu, ((base + kW0Off + p0 * 16384u) >> 4u) | (1u << 16u), 0);
        const unsigned s0 = c_steal_sector[fr_output_panel(p0,      col)];
        const unsigned s1 = c_steal_sector[fr_output_panel(p0 + 1u, col)];
        int8_t* const dst_p0 = c_x1_origin + size_t(s0) * 4096u + wg * 65536u + vec;
        int8_t* const dst_p1 = c_x1_origin + size_t(s1) * 4096u + wg * 65536u + vec;
        const uint32_t* const b_p0 = bias_base + p0 * 256u;

        uint32_t c0[64], c1[64];
        #pragma unroll
        for (auto& v : c0) asm volatile("" : "=r"(v));
        #pragma unroll
        for (auto& v : c1) asm volatile("" : "=r"(v));

        // Half 0 (p0, h=0) -> c0
        cute::warpgroup_arrive();
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0),      c0, false, std::make_index_sequence<64>{});
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 2u), c0, true,  std::make_index_sequence<64>{});
        cute::warpgroup_commit_batch();

        // Half 1 (p0, h=1) -> c1; retire & store Half 0 from c0
        cute::warpgroup_arrive();
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0 + 512u), c1, false, std::make_index_sequence<64>{});
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 514u), c1, true,  std::make_index_sequence<64>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<1>();
        #pragma unroll
        for (auto& v : c0) cute::warpgroup_fence_operand(v);
        store_l0_half<true>(c0, b_p0, dst_p0, t, pol_en);

        // Half 2 (p0+1, h=0) -> c0; retire & store Half 1 from c1
        #pragma unroll
        for (auto& v : c0) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0 + 1024u), c0, false, std::make_index_sequence<64>{});
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 1026u), c0, true,  std::make_index_sequence<64>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<1>();
        #pragma unroll
        for (auto& v : c1) cute::warpgroup_fence_operand(v);
        store_l0_half<true>(c1, b_p0 + 128u, dst_p0 + 0x40000u, t, pol_en);

        // Half 3 (p0+1, h=1) -> c1; retire & store Half 2 from c0
        #pragma unroll
        for (auto& v : c1) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db0 + 1536u), c1, false, std::make_index_sequence<64>{});
        mma_64x128x32_u8s8(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db0 + 1538u), c1, true,  std::make_index_sequence<64>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<1>();
        #pragma unroll
        for (auto& v : c0) cute::warpgroup_fence_operand(v);
        store_l0_half<true>(c0, b_p0 + 256u, dst_p1, t, pol_en);

        // Drain Half 3 from c1
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& v : c1) cute::warpgroup_fence_operand(v);
        store_l0_half<true>(c1, b_p0 + 384u, dst_p1 + 0x40000u, t, pol_en);
    }
    // Make X1_steal stores globally visible to TMA proxy before Sup L1 runs.
    asm volatile("fence.proxy.async.global;" ::: "memory");
}

// Run one 128x256x4096 hidden tile (Sup L1 on role 5 or Sup L2 on role 4) with 2x X cluster multicast
// and 0-cycle overlapped W0 reload during t=31 + epilogue.
// Uses persistent ready_base/empty_base mbarriers initialized once at kernel startup (zero runtime re-init).
__device__ __forceinline__ void run_sup_hidden_tile(unsigned base, uint8_t* __restrict__ smem,
                                                    const FrontWeightMaps* __restrict__ maps,
                                                    const CUtensorMap* __restrict__ tmap_w0,
                                                    bool is_l1, unsigned g, unsigned tile_j, unsigned steps,
                                                    unsigned col, unsigned pair_bar, unsigned rem_pair_bar,
                                                    unsigned rem_steal_empty_base, unsigned& pair_phase,
                                                    unsigned& w0_phase, unsigned& sup_par,
                                                    bool reload_w0, unsigned tid) {
    using namespace tpow_embed_v4::detail;
    const unsigned col_t = 2u * tile_j + col;
    const unsigned slot_y1 = g & 1u;
    const unsigned ready_base = base + kStealReadyBarOff;
    const unsigned empty_base = base + kStealEmptyBarOff;
    const unsigned w0_bar = base + kW0BarOff;
    const unsigned sp_cur = sup_par;

    // Pre-arm expect_tx on stages 0..2 BEFORE cluster pair sync so neither CTA can receive
    // any bias or multicast X completion before its local ready_base has armed expect_tx.
    asm volatile("barrier.sync 6, 256;" ::: "memory");
    if (tid == 0u) {
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 50176;" :: "r"(ready_base + 0u)  : "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 49152;" :: "r"(ready_base + 8u)  : "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 49152;" :: "r"(ready_base + 16u) : "memory");
    }
    sync_pair_wg01(pair_bar, rem_pair_bar, pair_phase, tid);

    uint64_t pol_x, pol_el;
    if (tile_j == 7u) asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_x));
    else              asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_x));
    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));

    auto issue_xw = [&](unsigned step_t) {
        const unsigned s = step_t % 3u;
        const unsigned dst = base + s * 49152u;
        const unsigned bar = ready_base + s * 8u;
        if (col == (step_t & 1u)) {
            const unsigned sec = c_steal_sector[(is_l1 ? 0u : (32u + slot_y1 * 16u)) + (step_t >> 1u)]
                               + (step_t & 1u) * 64u;
            load_y1_tiles(&maps->y1r[0], sec, dst, bar, 0x3u, pol_x);
        }
        if (is_l1 || col_t < 14u) {
            const unsigned pbit = ((kFrontWeightPhase >> (step_t >> 1u)) ^ (0x6996u >> col_t) ^ unsigned(!is_l1)) & 1u;
            const unsigned y = ((col_t & 1u) << 6u) | (pbit << 5u);
            const unsigned z = (col_t & 2u);
            const unsigned w = (col_t & 4u) >> 1u;
            const unsigned v = (step_t << 2u) | ((col_t & 8u) >> 2u);
            asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                         "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                         :: "r"(dst + 16384u), "l"(&maps->both), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                            "r"(bar), "l"(pol_el) : "memory");
        } else {
            asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                         "[%0], [%1], 32768, [%2], %3;"
                         :: "r"(dst + 16384u),
                            "l"(c_pipe.w2 + (size_t(step_t) * 4096u + col_t * 256u) * 128u),
                            "r"(bar), "l"(pol_el) : "memory");
        }
    };

    if (tid == 0u) {
        unsigned b_is_l1 = unsigned(is_l1);
        asm volatile("" : "+r"(b_is_l1));
        const uint32_t* const b_ptr = (b_is_l1 ? c_pipe.b1 : c_pipe.b2) + col_t * 256u;
        asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], 1024, [%2];"
                     :: "r"(base + kStealBiasOff), "l"(b_ptr), "r"(ready_base) : "memory");
        issue_xw(0u);
        issue_xw(1u);
        issue_xw(2u);
    }

    uint32_t c[128];
    #pragma unroll
    for (int i = 0; i < 128; ++i) c[i] = kOffset;

    const unsigned wg = tid >> 7u;
    const unsigned ax_base = __shfl_sync(0xffffffffu, ((base + wg * 8192u) >> 4u) | (1u << 16u), 0);
    const unsigned bw_base = __shfl_sync(0xffffffffu, ((base + 16384u) >> 4u) | (1u << 16u), 0);
    constexpr uint64_t kADescHi = (2ull << 62) | (32ull << 32);
    constexpr uint64_t kBDescHi = wire::descriptor_high<TPOW_W_SWIZZLE>();

    #pragma unroll 1
    for (unsigned step_t = 0u; step_t < 32u; ++step_t) {
        const unsigned s = step_t % 3u;
        const unsigned ph_r = ((step_t / 3u) ^ ((s != 2u) ? sp_cur : 0u)) & 1u;
        wait_parity(ready_base + s * 8u, ph_r);
        const unsigned stage_off16 = s * (49152u >> 4u);
        #pragma unroll
        for (int i = 0; i < 128; ++i) cute::warpgroup_fence_operand(c[i]);
        cute::warpgroup_arrive();
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const uint64_t da = kADescHi | uint64_t(ax_base + stage_off16 + unsigned(j / 2) * 256u + unsigned(j & 1) * 2u);
            const uint64_t db = kBDescHi | uint64_t(bw_base + stage_off16 + wire::mma_step<TPOW_W_SWIZZLE>(j));
            mma_64x256x32_s8s8(da, db, c, std::make_index_sequence<128>{});
        }
        cute::warpgroup_commit_batch();
        if (step_t >= 1u) {
            cute::warpgroup_wait<1>();
            asm volatile("barrier.sync 6, 256;" ::: "memory");
            if (step_t + 2u < 32u) {
                if (tid == 0u) {
                    const unsigned prev_s = (step_t - 1u) % 3u;
                    const unsigned ph_e = (((step_t - 1u) / 3u) ^ ((prev_s == 2u) ? sp_cur : 0u)) & 1u;
                    asm volatile("mbarrier.arrive.release.cta.shared::cta.b64 _, [%0];" :: "r"(empty_base + prev_s * 8u) : "memory");
                    asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];" :: "r"(rem_steal_empty_base + prev_s * 8u) : "memory");
                    wait_parity_cluster(empty_base + prev_s * 8u, ph_e);
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 49152;"
                                 :: "r"(ready_base + prev_s * 8u) : "memory");
                    issue_xw(step_t + 2u);
                }
            } else if (step_t == 31u && reload_w0) {
                // Stages 0 (t=30) and 2 (t=29) are dead -> overlap W0[0..2, 6..7] reload behind t=31 WGMMA!
                if (tid == 0u) {
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 131072;" :: "r"(w0_bar) : "memory");
                    #pragma unroll
                    for (unsigned p = 0u; p < 3u; ++p)
                        tma_load_cta(base + kW0Off + p * 16384u, tmap_w0, 0, int(fr_output_panel(p, col) * 256u), w0_bar, 0x14F0000000000000ULL);
                    #pragma unroll
                    for (unsigned p = 6u; p < 8u; ++p)
                        tma_load_cta(base + kW0Off + p * 16384u, tmap_w0, 0, int(fr_output_panel(p, col) * 256u), w0_bar, 0x14F0000000000000ULL);
                }
            }
        }
    }
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int i = 0; i < 128; ++i) cute::warpgroup_fence_operand(c[i]);

    if (reload_w0) {
        asm volatile("barrier.sync 6, 256;" ::: "memory");
        if (tid == 0u) {
            #pragma unroll
            for (unsigned p = 3u; p < 6u; ++p)
                tma_load_cta(base + kW0Off + p * 16384u, tmap_w0, 0, int(fr_output_panel(p, col) * 256u), w0_bar, 0x14F0000000000000ULL);
        }
        w0_phase ^= 1u;
    }

    // Epilogue (overlaps 100% with W0 reload!): recompute output address cleanly after WGMMA drain.
    unsigned late_tid = tid, late_g = g, late_col_t = col_t;
    asm volatile("" : "+r"(late_tid), "+r"(late_g), "+r"(late_col_t));
    const unsigned l_wg = late_tid >> 7u;
    const unsigned l_lane = late_tid & 3u;
    const unsigned l_vec = wire::xvec<64>(((late_tid & 127u) >> 5u) * 16u + ((late_tid & 31u) >> 2u), l_lane);
    const uint32_t* const bias = reinterpret_cast<const uint32_t*>(smem + kStealBiasOff);

    int8_t* dst0;
    uint64_t pol_y;
    if (is_l1) {
        const unsigned s0 = c_steal_sector[32u + (late_g & 1u) * 16u + late_col_t];
        dst0 = c_x1_origin + size_t(s0) * 4096u + l_wg * 65536u + l_vec;
        asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_y));
    } else {
        const unsigned strip = steps - 1u - (late_g / 6u);
        const unsigned row128 = late_g % 6u;
        const unsigned u = 2u * row128 + l_wg;
        const unsigned rq = u / 3u;
        const unsigned sub64 = u - rq * 3u;
        dst0 = c_pipe.act0 + (size_t(home_group(strip)) + home_line(strip, 2u * late_col_t, rq)) * 128u
             + size_t(sub64) * (2u * kHomeStride) + l_vec;
        asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_y));
    }

    #pragma unroll
    for (int gg = 0; gg < 4; ++gg) {
        uint32_t v0[16], v1[16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            const uint2 b = *reinterpret_cast<const uint2*>(bias + gg * 64 + j * 8 + l_lane * 2);
            const uint32_t b0_val = TPOW_RF_BANK_SWAP ? b.y : b.x;
            const uint32_t b1_val = TPOW_RF_BANK_SWAP ? b.x : b.y;
            const int a0 = gg * 32 + j * 4;
            v0[j * 2 + 0] = c[a0 + 0] * tpow::Q_MUL + b0_val;
            v0[j * 2 + 1] = c[a0 + 1] * tpow::Q_MUL + b1_val;
            v1[j * 2 + 0] = c[a0 + 2] * tpow::Q_MUL + b0_val;
            v1[j * 2 + 1] = c[a0 + 3] * tpow::Q_MUL + b1_val;
        }
        const uint4 z0 = make_uint4(pack_top(v0[0], v0[1], v0[2], v0[3]),
                                    pack_top(v0[4], v0[5], v0[6], v0[7]),
                                    pack_top(v0[8], v0[9], v0[10], v0[11]),
                                    pack_top(v0[12], v0[13], v0[14], v0[15]));
        const uint4 z1 = make_uint4(pack_top(v1[0], v1[1], v1[2], v1[3]),
                                    pack_top(v1[4], v1[5], v1[6], v1[7]),
                                    pack_top(v1[8], v1[9], v1[10], v1[11]),
                                    pack_top(v1[12], v1[13], v1[14], v1[15]));
        int8_t* d = is_l1
            ? (dst0 + (gg >= 2 ? 0x40000u : 0u) + ((gg & 1) ? 16384u : 0u))
            : (dst0 + ((gg & 1) ? kHomeStride : 0u) + (gg >= 2 ? 0x4000u : 0u));
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(d),        "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(pol_y) : "memory");
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(d + 512u), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol_y) : "memory");
    }

    sup_par = sp_cur ^ 1u;
    if (tile_j == 7u) {
        if (is_l1) asm volatile("fence.proxy.async.global;" ::: "memory");
        sync_pair_wg01(pair_bar, rem_pair_bar, pair_phase, tid);
        if (col == 0u && tid == 0u) {
            uint32_t* flag = (is_l1 ? c_pipe.steal_y1_ready : c_pipe.steal_y1_done) + late_g;
            asm volatile("st.release.gpu.global.u32 [%0], 1;" :: "l"(flag) : "memory");
        }
    }
}

__device__ __forceinline__ void front_reclaim_body(unsigned steps,
                                                   const tpow_embed_v4::EmbedInput* __restrict__ input,
                                                   const CUtensorMap* tmap_w0,
                                                   const uint32_t* __restrict__ b0_adj,
                                                   tpow_embed_v4::DeferredDigest prev,
                                                   const FrontWeightMaps* maps,
                                                   unsigned feed_pair) {
    using namespace tpow_embed_v4::detail;
    if (steps == 0u) return;

    extern __shared__ __align__(1024) uint8_t smem[];
    const unsigned base = static_cast<unsigned>(__cvta_generic_to_shared(smem));
    const unsigned col = blockIdx.x & 1u;
    const unsigned tid = threadIdx.x;
    const unsigned wg = tid >> 7u;

    const unsigned full_bar = base + kFullBarOff;
    const unsigned empty_bar = base + kEmptyBarOff;
    const unsigned w0_bar = base + kW0BarOff;
    const unsigned pair_bar = base + kPairBarOff;
    const unsigned steal_ready_bar = base + kStealReadyBarOff;
    const unsigned steal_empty_bar = base + kStealEmptyBarOff;
    const unsigned cmd_bar = base + kCmdBarOff;

    // Cache W0 folded bias (permanent, never overwritten).
    auto* cached = reinterpret_cast<uint32_t*>(smem + kW0BiasOff);
    for (unsigned j = tid; j < 8u * 256u; j += 384u) {
        const uint32_t bv = b0_adj[fr_output_panel(j >> 8u, col) * 256u +
                                   ((j & 240u) | ((j & 12u) >> 1u) | ((j & 2u) << 2u) | (j & 1u))];
        cached[j ^ 1u] = bv;
    }

    const unsigned max_steal = front_max_steal(steps);
    const unsigned v_freeze = steps - max_steal;

    if (tid == 0u) {
        #pragma unroll
        for (unsigned s = 0u; s < 6u; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full_bar + s * 8u) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;" :: "r"(empty_bar + s * 8u) : "memory");
        }
        #pragma unroll
        for (unsigned s = 0u; s < 3u; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(steal_ready_bar + s * 8u) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;" :: "r"(steal_empty_bar + s * 8u) : "memory");
        }
        #pragma unroll
        for (unsigned s = 0u; s < 2u; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(cmd_bar + s * 8u) : "memory");
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(w0_bar) : "memory");
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;" :: "r"(pair_bar) : "memory");
        *reinterpret_cast<uint32_t*>(smem + kVBoundOff) = 0u;
        *reinterpret_cast<uint32_t*>(smem + kCmdOff + 0u) = 0u;
        *reinterpret_cast<uint32_t*>(smem + kCmdOff + 4u) = 0u;

        auto* st = reinterpret_cast<ReclaimState*>(smem + kStateOff);
        st->turn = 0u;
        st->V = steps;
        st->p_started = 0u;
        st->g_cur = 0u;
        st->tile_j = 0u;
        st->mode = 0u;
        st->frozen = (max_steal == 0u) ? 1u : 0u;
        st->need_l0 = 1u;
        st->w0_dirty = 1u;
        st->w0_phase = 0u;
        st->pair_phase = 0u;
        st->cmd_slot = 0u;
        st->cmd_phase = 0u;
        st->sup_par = 0u;
        st->cur_reload = 0u;
        st->max_steal = max_steal;
        st->v_pub = max_steal ? (v_freeze - 16u) : 0xffffffffu;
        st->v_acq = max_steal ? (v_freeze - 4u) : 0xffffffffu;

        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 131072;" :: "r"(w0_bar) : "memory");
        #pragma unroll
        for (unsigned p = 0u; p < 8u; ++p)
            tma_load_cta(base + kW0Off + p * 16384u, tmap_w0, 0, int(fr_output_panel(p, col) * 256u), w0_bar, 0x14F0000000000000ULL);
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    if (wg == 2u) {
        unsigned rem_full_base;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_full_base) : "r"(full_bar), "r"(col ^ 1u));
        const unsigned q = (tid - 256u) + col * 128u;
        const unsigned off = q * 32u;
        const unsigned sw_off = off ^ ((off >> 3u) & 48u);
        unsigned rem_x0_base;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_x0_base) : "r"(base + kX0RingOff + sw_off), "r"(col ^ 1u));
        const FastPrgRegs fpr = make_fast_prg(*input);

        const unsigned total_steps_3 = 3u * steps;
        const unsigned step_check_v = max_steal ? 3u * (v_freeze - 2u) : 0xffffffffu;
        unsigned x0_end = total_steps_3;
        unsigned slot = 0u, phase = 0u;
        auto* sy = reinterpret_cast<uint32_t (*)[132]>(smem + kDigestSyOff);

        for (unsigned step = 0u; step < total_steps_3; ++step) {
            if (step < x0_end) {
                if (step >= 6u) wait_parity(empty_bar + slot * 8u, phase ^ 1u);
                if (step == step_check_v) {
                    x0_end = 3u * (*reinterpret_cast<volatile uint32_t*>(smem + kVBoundOff));
                }
                const unsigned mt = (step / 3u) * 6u + feed_pair * 3u + (step % 3u);
                const unsigned local = (mt * 128u) * 2u + q;
                uint32_t w[8]{};
                if (local < fpr.blocks) fast_prg_block(fpr, fpr.first + local, w);
                #pragma unroll
                for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
                const unsigned dst = kX0RingOff + slot * 8192u + sw_off;
                *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
                *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
                const unsigned remote = rem_x0_base + slot * 8192u;
                const unsigned rbar = rem_full_base + slot * 8u;
                asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                             :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(rbar) : "memory");
                asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                             :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "r"(rbar) : "memory");
                asm volatile("fence.proxy.async.shared::cta; barrier.sync 3, 128;" ::: "memory");
                if (tid == 256u) {
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 4096;"
                                 :: "r"(full_bar + slot * 8u) : "memory");
                }
                if (++slot == 6u) { slot = 0u; phase ^= 1u; }
            }
            if (prev.input) {
                if (step >= x0_end) asm volatile("barrier.sync 3, 128;" ::: "memory");
                const unsigned run = (step / tpow_embed_v4::kRunPeriod) * 4u + 2u * feed_pair + col;
                tpow_embed_v4::reduce_digest(prev, run, step % tpow_embed_v4::kRunPeriod, sy, tid - 256u);
            } else if (step >= x0_end) {
                break;
            }
        }
    } else {
        volatile ReclaimState* const st = reinterpret_cast<volatile ReclaimState*>(smem + kStateOff);
        if (tid == 0u) {
            unsigned r_empty, r_pair, r_steal_empty, r_cmd, r_cmd_bar;
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r_empty)       : "r"(empty_bar),                  "r"(col ^ 1u));
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r_pair)        : "r"(pair_bar),                   "r"(col ^ 1u));
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r_steal_empty) : "r"(steal_empty_bar),            "r"(col ^ 1u));
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r_cmd)         : "r"(base + kCmdOff),             "r"(col ^ 1u));
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r_cmd_bar)     : "r"(cmd_bar),                    "r"(col ^ 1u));
            st->rem_empty_base = r_empty;
            st->rem_pair_bar = r_pair;
            st->rem_steal_empty_base = r_steal_empty;
            st->rem_cmd_addr = r_cmd;
            st->rem_cmd_bar = r_cmd_bar;
        }
        asm volatile("barrier.sync 5, 256;" ::: "memory");

        auto broadcast_cmd = [&](unsigned cmd_val) -> unsigned {
            const unsigned slot = st->cmd_slot;
            unsigned pp = st->pair_phase;
            const unsigned cph = st->cmd_phase;
            // Cluster-ordered pair sync ensures CTA 1 finished any prior read of cmd[slot].
            sync_pair_wg01(pair_bar, st->rem_pair_bar, pp, tid);
            if (col == 0u) {
                if (tid == 0u) {
                    *reinterpret_cast<uint32_t*>(smem + kCmdOff + slot * 4u) = cmd_val;
                    asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.u32 [%0], %1, [%2];"
                                 :: "r"(st->rem_cmd_addr + slot * 4u), "r"(cmd_val), "r"(st->rem_cmd_bar + slot * 8u) : "memory");
                }
                asm volatile("barrier.sync 6, 256;" ::: "memory");
            } else {
                if (tid == 0u) {
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 4;"
                                 :: "r"(cmd_bar + slot * 8u) : "memory");
                }
                wait_parity(cmd_bar + slot * 8u, cph);
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            }
            const unsigned res = *reinterpret_cast<volatile uint32_t*>(smem + kCmdOff + slot * 4u);
            asm volatile("barrier.sync 5, 256;" ::: "memory");
            if (tid == 0u) {
                st->pair_phase = pp;
                st->cmd_slot = slot ^ 1u;
                if (slot != 0u) st->cmd_phase = cph ^ 1u;
            }
            asm volatile("barrier.sync 5, 256;" ::: "memory");
            return res;
        };

        auto check_slack = [&](unsigned turn_v) -> bool {
            uint32_t cd;
            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                         : "=r"(cd) : "l"(c_pipe.sup_cons_done + 2u * (turn_v - 1u) + feed_pair) : "memory");
            return cd < 32u;
        };

        // Single unified state-machine loop: EXACTLY 1 inline site each for regular L0, steal L0, and Sup L1/L2!
        #pragma unroll 1
        while (true) {
            unsigned action = 0u; // 0=exit, 1=regular_l0, 2=steal_l0, 3=sup_tile, 4=continue
            const unsigned mode = st->mode;

            if (mode == 0u) {
                // PRE_REGULAR
                const unsigned cur_turn = st->turn;
                if (cur_turn < st->V) {
                    if (cur_turn == st->v_pub && feed_pair == 1u) {
                        if (tid == 0u) {
                            const unsigned new_v = steps - st->p_started;
                            st->frozen = 1u;
                            st->V = new_v;
                            if (col == 0u) {
                                asm volatile("st.release.gpu.global.u32 [%0], %1;"
                                             :: "l"(c_pipe.front_v_bound), "r"(new_v) : "memory");
                            }
                        }
                    }
                    if (cur_turn == st->v_acq) {
                        if (tid == 0u) {
                            unsigned vb = st->V;
                            if (feed_pair == 0u) {
                                vb = 0u;
                                do {
                                    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                                 : "=r"(vb) : "l"(c_pipe.front_v_bound) : "memory");
                                    if (vb == 0u) asm volatile("nanosleep.u32 64;" ::: "memory");
                                } while (vb == 0u);
                                st->V = vb;
                            }
                            *reinterpret_cast<volatile uint32_t*>(smem + kVBoundOff) = vb;
                            __threadfence_block();
                        }
                    }
                    if (tid == 0u) st->mode = 1u;
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                    action = 1u;
                } else {
                    if (tid == 0u) st->mode = 3u;
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                    action = 4u;
                }
            } else if (mode == 1u) {
                // POST_REGULAR: opportunistic zero-stall steal during L1 slack window.
                const unsigned cur_turn = st->turn;
                if (st->max_steal != 0u && cur_turn >= 1u && cur_turn + 1u < st->V) {
                    unsigned cmd_local = 0u;
                    if (col == 0u && tid == 0u && check_slack(cur_turn)) {
                        const unsigned g_c = st->g_cur;
                        if (feed_pair == 1u) {
                            if (st->need_l0 != 0u) {
                                bool y1_free = true;
                                if (g_c >= 2u) {
                                    uint32_t d;
                                    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                                 : "=r"(d) : "l"(c_pipe.steal_y1_done + (g_c - 2u)) : "memory");
                                    y1_free = (d != 0u);
                                }
                                if (y1_free) {
                                    if ((g_c % 6u) != 0u) {
                                        cmd_local = 1u;
                                    } else if (st->frozen == 0u && st->p_started < st->max_steal &&
                                               (steps - (st->p_started + 1u)) > cur_turn + 72u) {
                                        cmd_local = 1u;
                                    }
                                }
                            } else {
                                cmd_local = 2u;
                            }
                        } else {
                            if (g_c < 6u * st->max_steal) {
                                uint32_t r;
                                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                             : "=r"(r) : "l"(c_pipe.steal_y1_ready + g_c) : "memory");
                                if (r != 0u) cmd_local = 2u;
                            }
                        }
                    }
                    const unsigned cmd = broadcast_cmd(cmd_local);
                    if (cmd == 1u) {
                        if (tid == 0u) {
                            if ((st->g_cur % 6u) == 0u) st->p_started = st->p_started + 1u;
                            st->need_l0 = 0u;
                            st->tile_j = 0u;
                            st->mode = 2u;
                        }
                        asm volatile("barrier.sync 5, 256;" ::: "memory");
                        action = 2u;
                    } else if (cmd == 2u) {
                        if (tid == 0u) {
                            st->cur_reload = 1u;
                            st->turn = cur_turn + 1u;
                            st->mode = 0u;
                        }
                        asm volatile("barrier.sync 5, 256;" ::: "memory");
                        action = 3u;
                    } else {
                        if (tid == 0u) {
                            st->turn = cur_turn + 1u;
                            st->mode = 0u;
                        }
                        asm volatile("barrier.sync 5, 256;" ::: "memory");
                        action = 4u;
                    }
                } else {
                    if (tid == 0u) {
                        st->turn = cur_turn + 1u;
                        st->mode = 0u;
                    }
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                    action = 4u;
                }
            } else if (mode == 2u) {
                // POST_STEAL_L0: Role 5 re-checks slack after L0_steal to run tile_j=0 immediately if room.
                const unsigned cur_turn = st->turn;
                unsigned cmd2_local = 0u;
                if (col == 0u && tid == 0u && check_slack(cur_turn)) cmd2_local = 2u;
                const unsigned cmd2 = broadcast_cmd(cmd2_local);
                if (tid == 0u) {
                    st->cur_reload = 1u;
                    st->turn = cur_turn + 1u;
                    st->mode = 0u;
                }
                asm volatile("barrier.sync 5, 256;" ::: "memory");
                action = (cmd2 == 2u) ? 3u : 4u;
            } else {
                // DRAIN (mode == 3): complete remaining committed stolen groups in [V, steps).
                const unsigned total_g = 6u * (steps - st->V);
                const unsigned g_c = st->g_cur;
                if (g_c >= total_g) {
                    action = 0u;
                } else if (feed_pair == 1u) {
                    if (st->need_l0 != 0u) {
                        if (g_c >= 2u) {
                            if (tid == 0u) {
                                uint32_t d;
                                do {
                                    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                                 : "=r"(d) : "l"(c_pipe.steal_y1_done + (g_c - 2u)) : "memory");
                                    if (d == 0u) asm volatile("nanosleep.u32 64;" ::: "memory");
                                } while (d == 0u);
                            }
                            asm volatile("barrier.sync 5, 256;" ::: "memory");
                        }
                        if (tid == 0u) {
                            st->need_l0 = 0u;
                            st->tile_j = 0u;
                        }
                        asm volatile("barrier.sync 5, 256;" ::: "memory");
                        action = 2u;
                    } else {
                        if (tid == 0u) {
                            st->cur_reload = (st->tile_j == 7u && g_c + 1u < total_g) ? 1u : 0u;
                        }
                        asm volatile("barrier.sync 5, 256;" ::: "memory");
                        action = 3u;
                    }
                } else {
                    if (st->tile_j == 0u) {
                        if (tid == 0u) {
                            uint32_t r;
                            do {
                                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                                             : "=r"(r) : "l"(c_pipe.steal_y1_ready + g_c) : "memory");
                                if (r == 0u) asm volatile("nanosleep.u32 64;" ::: "memory");
                            } while (r == 0u);
                        }
                        asm volatile("barrier.sync 5, 256;" ::: "memory");
                    }
                    if (tid == 0u) st->cur_reload = 0u;
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                    action = 3u;
                }
            }

            if (action == 0u) break;
            if (action == 4u) continue;

            if (action == 1u) {
                if (st->w0_dirty != 0u) {
                    wait_parity(w0_bar, st->w0_phase);
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                    if (tid == 0u) st->w0_dirty = 0u;
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                }
                run_l0_regular_strip(base, smem, st->turn, feed_pair, col, st->rem_empty_base, tid);
            } else if (action == 2u) {
                if (st->w0_dirty != 0u) {
                    wait_parity(w0_bar, st->w0_phase);
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                    if (tid == 0u) st->w0_dirty = 0u;
                    asm volatile("barrier.sync 5, 256;" ::: "memory");
                }
                const unsigned g_c = st->g_cur;
                run_l0_steal_128(base, smem, input, steps - 1u - (g_c / 6u), g_c % 6u, col, tid);
            } else {
                unsigned pp = st->pair_phase;
                unsigned wp = st->w0_phase;
                unsigned sp = st->sup_par;
                const bool reload = (st->cur_reload != 0u);
                run_sup_hidden_tile(base, smem, maps, tmap_w0, feed_pair == 1u, st->g_cur, st->tile_j, steps, col,
                                    pair_bar, st->rem_pair_bar, st->rem_steal_empty_base, pp, wp, sp, reload, tid);
                asm volatile("barrier.sync 5, 256;" ::: "memory");
                if (tid == 0u) {
                    st->pair_phase = pp;
                    st->w0_phase = wp;
                    st->sup_par = sp;
                    if (reload) st->w0_dirty = 1u;
                    const unsigned next_j = st->tile_j + 1u;
                    if (next_j == 8u) {
                        st->tile_j = 0u;
                        st->g_cur = st->g_cur + 1u;
                        st->need_l0 = 1u;
                    } else {
                        st->tile_j = next_j;
                    }
                }
                asm volatile("barrier.sync 5, 256;" ::: "memory");
            }
        }
    }

    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

} // namespace tpow_front_reclaim

#endif // TPOW_FRONT_RECLAIM
