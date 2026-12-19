// Warp-specialized 2+1 warpgroup Fused L0 (Embed) + L1 (Hidden 1) Hopper sm_90a kernel.
// Eliminates the standalone embed_panel_v4 launch and all ~550 GiB of embed<->L1 HBM3 activation traffic.
//
// Architecture (384 threads = 3 warpgroups per CTA):
// - WG0, WG1 (256 threads, setmaxnreg.inc 200): compute 128x256 L1 output tile via MMA_64x256x32_SS,
//   storing directly into BLOCK384 SW64 S.act[1] (exact layout expected by L2's 192x256 kernel).
// - WG2 (128 threads, setmaxnreg.dec 104): dedicated producer warpgroup (2*200 + 104 = 504 == 3*168 CTAPOOL) that:
//   1. Generates X0 (128x64) via SHA-256 PRG distributed across N row-peers (local st.shared + remote STAS),
//      double-buffered across tiles and fully overlapped with WG0/WG1.
//   2. Streams W1 (SW32) via TMA multicast across M column-peers with stationary-W KREUSE (XOR 14).
//   3. Computes L0 (128 x (256/N) per CTA) via MMA_64x32x32_SS against SW64 W0 (loaded 2 KiB/slice
//      from 256 KiB L2-resident W0), requantizes with b0, and scatters packed SW64 X1 directly into
//      all N row-peers' SMEM via local st.shared + remote st.async (STAS) mbarrier::complete_tx::bytes.
//
// GPC-safe 132-SM grid decomposition (identical cluster sizes to proven 7x16 + 1x8 + 6x2):
// - Main: 112 CTAs = 7x(2x8) [or 14x(2x4) portable], N=8 (or 4): 194 tiles/CTA on full grid.
// - Mid:    8 CTAs = 1x(1x8), N=8: 194 tiles/CTA on full grid (exact match with Main).
// - Side:  12 CTAs = 6x(1x2), N=2: 172 tiles/CTA on full grid (finishes ~3.3% before Main/Mid; zero tail lag!).
#pragma once

#include <stdint.h>
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"
#ifdef __CUDACC__
#include <cuda.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>
#include "embed_panel_v4.cuh"
#define L1_HD __host__ __device__ __forceinline__
#else
#define L1_HD inline
#endif

namespace tpow_fused_l0_l1 {

using tpow_embed_v4::EmbedInput;

constexpr uint32_t kOffset = 1376256u;
constexpr uint32_t kQMul = tpow::Q_MUL;

// SMEM layout (total 218,112 B = 213 KiB < 232,448 B Hopper limit):
// [0 .. 131072):      W1 ring: 2 stages x 2 panels x 32 KiB = 128 KiB (SW32)
// [131072 .. 196608): X1 ring: 2 stages x 2 panels x 16 KiB =  64 KiB (SW64, 128 rows x 128 cols/panel)
// [196608 .. 212992): X0 ring: 2 tile slots x 8 KiB         =  16 KiB (SW64, 128 rows x 64 cols)
// [212992 .. 215040): W0 slab: 1 slice x 2 KiB              =   2 KiB (SW64, 32 cols x 64 K)
// [215040 .. 217088): b1:      2 banks x 1 KiB              =   2 KiB (256 u32)
// [217088 .. 218112): mbarriers (6 pairs = 96 B, padded to 1 KiB)
constexpr unsigned kW1StageBytes = 2u * 32768u;
constexpr unsigned kX1PanelBytes = 128u * 128u;        // 16,384 B (2 WGs x 8,192 B)
constexpr unsigned kX1StageBytes = 2u * kX1PanelBytes; // 32,768 B
constexpr unsigned kX0SlotBytes  = 128u * 64u;         // 8,192 B (2 WGs x 4,096 B)
constexpr unsigned kW0BufBytes   = 32u * 64u;          // 2,048 B (1 slice at a time)

constexpr unsigned kW1Off  = 0u;
constexpr unsigned kX1Off  = kW1Off + 2u * kW1StageBytes;  // 131,072
constexpr unsigned kX0Off  = kX1Off + 2u * kX1StageBytes;  // 196,608
constexpr unsigned kW0Off  = kX0Off + 2u * kX0SlotBytes;   // 212,992
constexpr unsigned kB1Off  = kW0Off + kW0BufBytes;         // 215,040
constexpr unsigned kBarOff = kB1Off + 2u * 1024u;          // 217,088
constexpr unsigned kSmem   = kBarOff + 1024u;              // 218,112 B (< 232,448 B)

// Roles: 0 = Main (112 CTAs, M=2, N=8 or 4), 1 = Mid (8 CTAs, M=1, N=8), 2 = Side (12 CTAs, M=1, N=2)
struct L1Tile {
    unsigned row;      // 128-row tile index in [0, total_row_tiles)
    unsigned col;      // 256-col tile index in [0, 16)
    unsigned phase;    // K-panel rotation in {0, 8, 16, 24}
    unsigned bank;     // b1 bank in {0, 1}
    bool load_bias;
    bool reuse_w;
};

template<bool Full, int Role>
L1_HD constexpr unsigned l1_cta_steps(unsigned steps) {
    if constexpr (Full) {
        return (Role == 2) ? 172u : 194u;
    } else {
        return (steps >> 3) * 12u;
    }
}

template<bool Full, int Role>
L1_HD constexpr L1Tile l1_tile_at(unsigned bid, unsigned it, unsigned steps) {
    if constexpr (Full) {
        // Full grid: 1,584 row tiles x 16 cols = 25,344 tiles.
        // Main (112 CTAs x 194): bands 0..2 cover rows 0..1163 (cols 0..15); band 3 covers rows 1164..1551 (cols 0..7).
        // Mid (8 CTAs x 194): covers even rows 1164, 1166, ..., 1550 (cols 8..15).
        // Side (12 CTAs = 6 pairs x 172):
        //   pairs 0..3 (bid 0..7): odd rows 1165, 1167, ..., 1507 (172 tiles, cols 8..15, stationary W).
        //   pairs 4..5 (bid 8..11):
        //     it in [0, 44):  remaining 22 odd rows 1509..1551 (2 phases x 22 tiles: p4->{8,9},{10,11}; p5->{12,13},{14,15}).
        //     it in [44,172): remaining 32 rows 1552..1583 (4 phases x 32 tiles: p4->{0..7}; p5->{8..15}).
        if constexpr (Role == 0) {
            const unsigned band = bid >> 5;
            const unsigned col = (bid >> 1) & 15u;
            const unsigned r = bid & 1u;
            if (band < 3u) {
                return {6u * it + 2u * band + r, col, band * 8u, 0u, it == 0u, it != 0u};
            } else {
                return {1164u + 2u * it + r, col, 24u, 0u, it == 0u, it != 0u};
            }
        } else if constexpr (Role == 1) {
            return {1164u + 2u * it, 8u + bid, 24u, 0u, it == 0u, it != 0u};
        } else {
            const unsigned pair = bid >> 1; // 0..5
            const unsigned c = bid & 1u;
            if (pair < 4u) {
                return {1165u + 2u * it, 8u + 2u * pair + c, 24u, 0u, it == 0u, it != 0u};
            }
            const unsigned sp = pair - 4u; // 0 or 1
            if (it < 44u) {
                const unsigned ph = it / 22u; // 0 or 1
                const unsigned u = it % 22u;
                const unsigned row_idx = (ph & 1u) ? (21u - u) : u;
                return {1509u + 2u * row_idx, 8u + 4u * sp + 2u * ph + c, 24u, ph & 1u, u == 0u, u != 0u};
            } else {
                const unsigned it2 = it - 44u; // 0..127
                const unsigned ph = it2 >> 5;  // 0..3
                const unsigned u = it2 & 31u;  // 0..31
                const unsigned row_idx = (ph & 1u) ? (31u - u) : u;
                // Bank alternation continues cleanly from ph=1 (bank 1) at it=43 -> ph=0 uses bank 0!
                return {1552u + row_idx, 8u * sp + 2u * ph + c, 0u, ph & 1u, u == 0u, u != 0u};
            }
        }
    } else {
        // Short grid: steps = 8*k (k = 1..15), total_row_tiles = 99*k, s = 12*k tiles/CTA.
        const unsigned k = steps >> 3;
        if constexpr (Role == 0) {
            const unsigned band = bid >> 5;
            const unsigned col = (bid >> 1) & 15u;
            const unsigned r = bid & 1u;
            if (band < 3u) {
                return {6u * it + 2u * band + r, col, band * 8u, 0u, it == 0u, it != 0u};
            } else {
                return {72u * k + 2u * it + r, col, 24u, 0u, it == 0u, it != 0u};
            }
        } else if constexpr (Role == 1) {
            return {72u * k + 2u * it, 8u + bid, 24u, 0u, it == 0u, it != 0u};
        } else {
            const unsigned pair = bid >> 1;
            const unsigned c = bid & 1u;
            if (pair < 4u) {
                return {72u * k + 2u * it + 1u, 8u + 2u * pair + c, 24u, 0u, it == 0u, it != 0u};
            }
            const unsigned sp = pair - 4u; // 0 or 1
            const unsigned rem = 3u * k;   // 3*k rows x 4 phases = 12*k tiles
            const unsigned ph = it / rem;  // 0..3
            const unsigned u = it % rem;
            const unsigned row_idx = (ph & 1u) ? (rem - 1u - u) : u;
            return {96u * k + row_idx, 8u * sp + 2u * ph + c, 0u, ph & 1u, u == 0u, u != 0u};
        }
    }
}

struct L1Transfer {
    unsigned panel; // even K-panel index in [0, 30], covers K = panel*128 .. panel*128+255
    unsigned w_bytes;
    bool w;
    bool bias;
};

L1_HD constexpr L1Transfer l1_transfer(const L1Tile& tile, unsigned it, unsigned t) {
    const unsigned kt = (TPOW_KREUSE && (it & 1u)) ? (t ^ 14u) : t;
    const bool reuse = TPOW_KREUSE && (t < 2u);
    const bool w = !(reuse && tile.reuse_w);
    const bool bias = (t == 2u) && tile.load_bias;
    return {(2u * kt + tile.phase) & 31u,
            (w ? kW1StageBytes : 0u) + (bias ? 1024u : 0u),
            w, bias};
}

// SW64 byte offset inside a 32x64 (2048 B) W0 slice or 64x64 (4096 B) X0 slab.
L1_HD constexpr unsigned sw64_byte(unsigned r, unsigned k) {
    const unsigned off = r * 64u + k;
    return off ^ ((off >> 3) & 48u);
}

// Destination offset inside a 32 KiB X1 stage for slice s8 in [0, 8), warpgroup row-half rb in {0, 1},
// row within 64-row WG r_in_wg in [0, 64), and lane4 = tid & 3.
// Matches wire::xvec<64> and W1's packed(k) column order bit-for-bit!
L1_HD constexpr unsigned x1_smem_offset(unsigned s8, unsigned rb, unsigned r_in_wg, unsigned lane4) {
    const unsigned panel_half = s8 >> 2;         // 0 or 1 (panel 0 or panel 1 of K=256 stage)
    const unsigned half64 = (s8 >> 1) & 1u;      // 0 or 1 (low/high 64 cols inside K=128 panel)
    const unsigned half32 = s8 & 1u;             // 0 or 1 (bytes 0..7 or 8..15 of the uint4)
    return panel_half * kX1PanelBytes + rb * 8192u + wire::xvec<64>(r_in_wg, half64 * 4u + lane4) + half32 * 8u;
}

// Output offset into S.act[1] (TPOW_BLOCK384, SW64) for 128-row L1 tile.
L1_HD constexpr size_t l1_out_offset(unsigned tile_row, unsigned col, unsigned wg, unsigned r_in_wg,
                                     unsigned g, unsigned lane4, unsigned i) {
    const unsigned channel = col + g * 64u;
    const unsigned panel = channel >> 7;
    const unsigned row_base = tile_row * 128u + wg * 64u;
    const unsigned act_off = tpow_schedule::act_offset(panel, row_base);
    return size_t(act_off) + wire::xvec<64>(r_in_wg, (g & 1u) * 4u + lane4) + i * 512u;
}

#ifdef __CUDACC__

// Pack canonical row-major W0[4096][64] into 128 SW64-swizzled 32x64 (2048 B) slices.
// Launch <<<64, 256>>> (16,384 uint4s = 256 KiB total, < 5 us).
__global__ void __launch_bounds__(256)
pack_w0_sw64_kernel(const int8_t* __restrict__ w0_raw, int8_t* __restrict__ w0_sw64) {
    const unsigned idx = blockIdx.x * 256u + threadIdx.x;
    if (idx >= 16384u) return;
    const unsigned slice = idx >> 7;         // 0 .. 127
    const unsigned in_slice = idx & 127u;    // 0 .. 127
    const unsigned r = in_slice >> 2;        // 0 .. 31
    const unsigned v = in_slice & 3u;        // 0 .. 3
    const unsigned dst_off = slice * 2048u + sw64_byte(r, v * 16u);
    const unsigned src_off = (slice * 32u + r) * 64u + v * 16u;
    *reinterpret_cast<uint4*>(w0_sw64 + dst_off) = *reinterpret_cast<const uint4*>(w0_raw + src_off);
}

namespace detail {

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

__device__ __forceinline__ unsigned map_peer(unsigned addr, unsigned rank) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(addr), "r"(rank));
    return peer;
}

__device__ __forceinline__ void wait_parity_sleep(unsigned bar, unsigned parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ void wait_parity_fast(unsigned bar, unsigned parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

template<size_t... I>
__device__ __forceinline__ void mma256(uint64_t a, uint64_t b, uint32_t* c, std::index_sequence<I...>) {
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

template<size_t... I>
__device__ __forceinline__ void mma32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x32x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x32x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

template<int M, int N>
__device__ __forceinline__ void generate_x0_tile(
    const EmbedInput* __restrict__ inp,
    unsigned grid_row0,
    unsigned row_tile,
    unsigned x0_slot_addr,
    unsigned ready_x0_bar,
    unsigned ltid,
    unsigned r,
    unsigned c) {
    // 128 rows x 2 PRG blocks = 256 blocks per tile, divided across N row-peers:
    // N=8 -> 32 blocks/CTA (ltid < 32); N=4 -> 64 blocks/CTA (ltid < 64); N=2 -> 128 blocks/CTA (all ltid).
    constexpr unsigned kBlksPerCta = 256u / unsigned(N);
    constexpr unsigned kRemoteX0Bytes = (unsigned(N) - 1u) * (kX0SlotBytes / unsigned(N));
    if (ltid < kBlksPerCta) {
        const unsigned q = c * kBlksPerCta + ltid; // 0..255
        const unsigned local_blk = (grid_row0 + row_tile * 128u) * 2u + q;
        uint32_t w[8]{};
        if (local_blk < inp->blocks) {
            tpow::prg_block_mid(inp->mid, inp->first + uint64_t(local_blk), w);
            #pragma unroll
            for (int i = 0; i < 8; ++i) w[i] = tpow::bswap32(w[i]);
        }
        const unsigned off = q * 32u;
        const unsigned dst = x0_slot_addr + (off ^ ((off >> 3) & 48u));
        const unsigned dst2 = dst ^ 16u;
        // Local CTA store (st.async requires target != self CTA).
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(dst), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]) : "memory");
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(dst2), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]) : "memory");
        // Remote row-peers via st.async (STAS.128) with hardware complete_tx::bytes ordering.
        #pragma unroll
        for (unsigned dp = 1u; dp < unsigned(N); ++dp) {
            const unsigned peer_c = (c + dp) % unsigned(N);
            const unsigned rank = peer_c * unsigned(M) + r;
            const unsigned rdst0 = map_peer(dst, rank);
            const unsigned rdst1 = map_peer(dst2, rank);
            const unsigned rbar  = map_peer(ready_x0_bar, rank);
            asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(rdst0), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(rbar) : "memory");
            asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(rdst1), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "r"(rbar) : "memory");
        }
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync 10, 128;" ::: "memory");
    if (ltid == 0u) {
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(ready_x0_bar), "n"(kRemoteX0Bytes) : "memory");
    }
}

} // namespace detail

template<bool Full, int Role, int M, int N>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(M * N, 1, 1)
fused_l0_l1_kernel(const EmbedInput* __restrict__ inp,
                   const int8_t* __restrict__ w0_sw64,
                   const uint32_t* __restrict__ b0,
                   const int8_t* __restrict__ w1,
                   const uint32_t* __restrict__ b1,
                   int8_t* __restrict__ y_out,
                   unsigned grid_row0,
                   unsigned steps_in) {
    using namespace detail;
    static_assert((M == 2 && (N == 8 || N == 4)) || (M == 1 && (N == 8 || N == 2)));
    extern __shared__ __align__(1024) unsigned char smem[];
    const unsigned base = static_cast<unsigned>(__cvta_generic_to_shared(smem));
    const unsigned tid = threadIdx.x;
    const unsigned wg = __shfl_sync(0xffffffffu, tid >> 7, 0);
    const unsigned steps = Full ? tpow_schedule::kTilesPerBlock : steps_in;
    const unsigned bid = blockIdx.x;
    const unsigned my_steps = l1_cta_steps<Full, Role>(steps);

    const unsigned ready_w  = base + kBarOff;
    const unsigned empty_w  = ready_w + 16u;
    const unsigned ready_x  = empty_w + 16u;
    const unsigned empty_x  = ready_x + 16u;
    const unsigned ready_x0 = empty_x + 16u;
    const unsigned empty_x0 = ready_x0 + 16u;

    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < 2; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;"  :: "r"(ready_w + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty_w + s * 8), "n"(M));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;"  :: "r"(ready_x + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty_x + s * 8), "n"(N));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;"  :: "r"(ready_x0 + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty_x0 + s * 8), "n"(N));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    const unsigned r = bid % unsigned(M);
    const unsigned c = (bid / unsigned(M)) % unsigned(N);

    if (wg == 2u) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        asm volatile("setmaxnreg.dec.sync.aligned.u32 104;\n");
#endif
        const unsigned ltid = tid & 127u;
        const unsigned warp = ltid >> 5;
        const unsigned lane = ltid & 31u;
        const unsigned r_in_wg = warp * 16u + (lane >> 2);
        const unsigned lane4 = lane & 3u;

        unsigned elected = 0;
        if (ltid < 32u) {
            asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
        }
        uint64_t w_policy;
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w_policy));

        if (my_steps > 0u) {
            const auto tile0 = l1_tile_at<Full, Role>(bid, 0u, steps);
            generate_x0_tile<M, N>(inp, grid_row0, tile0.row, base + kX0Off, ready_x0, ltid, r, c);
        }

        #pragma unroll 1
        for (unsigned it = 0u; it < my_steps; ++it) {
            const auto tile = l1_tile_at<Full, Role>(bid, it, steps);
            const unsigned col = tile.col * 256u;
            const unsigned x0_slot = it & 1u;
            const unsigned x0_addr = base + kX0Off + x0_slot * kX0SlotBytes;

            wait_parity_fast(ready_x0 + x0_slot * 8u, (it >> 1) & 1u);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

            #pragma unroll 1
            for (unsigned t = 0u; t < 16u; ++t) {
                const auto tx = l1_transfer(tile, it, t);
                const unsigned s = t & 1u;
                const unsigned phase = (t >> 1) & 1u;

                // 1) Issue W1 TMA (and optional b1) for stage s via elected thread
                if (ltid < 32u && elected) {
                    if (it > 0u || t >= 2u) {
                        wait_parity_fast(empty_w + s * 8u, 1u ^ phase);
                    }
                    const unsigned wbar = ready_w + s * 8u;
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                                 :: "r"(wbar), "r"(tx.w_bytes) : "memory");
                    if (tx.bias) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                     "[%0], [%1], 1024, [%2];"
                                     :: "r"(base + kB1Off + tile.bank * 1024u), "l"(b1 + col), "r"(wbar) : "memory");
                    }
                    if (tx.w) {
                        const unsigned wdst_base = base + kW1Off + s * kW1StageBytes;
                        #pragma unroll
                        for (unsigned p = r; p < 2u; p += unsigned(M)) {
                            const int8_t* src = w1 + size_t((tx.panel + p) * 4096u + col) * 128u;
                            const unsigned wdst = wdst_base + p * 32768u;
                            if constexpr (M == 1) {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                             "[%0], [%1], 32768, [%2], %3;"
                                             :: "r"(wdst), "l"(src), "r"(wbar), "l"(w_policy) : "memory");
                            } else {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], 32768, [%2], %3, %4;"
                                             :: "r"(wdst), "l"(src), "r"(wbar),
                                                "h"(uint16_t(3u << (2u * c))), "l"(w_policy) : "memory");
                            }
                        }
                    }
                }

                // 2) Wait for X1[s] slot to be free from WG0/WG1 across all N row-peers
                if (it > 0u || t >= 2u) {
                    wait_parity_fast(empty_x + s * 8u, 1u ^ phase);
                }

                // 3) Stream W0 slice-by-slice (2 KiB each), compute L0 MMA_64x32x32, scatter SW64 X1 to N peers
                constexpr unsigned kSlicesPerCta = 8u / unsigned(N); // 1 for N=8, 2 for N=4, 4 for N=2
                const unsigned slice_base = tx.panel * 4u + c * kSlicesPerCta;
                const unsigned x1_stage_addr = base + kX1Off + s * kX1StageBytes;
                const uint64_t db = (2ull << 62) | (32ull << 32) | (1ull << 16) | ((base + kW0Off) >> 4);

                #pragma unroll 1
                for (unsigned sl = 0u; sl < kSlicesPerCta; ++sl) {
                    const int8_t* w0_src = w0_sw64 + size_t(slice_base + sl) * 2048u + ltid * 16u;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(base + kW0Off + ltid * 16u), "l"(w0_src) : "memory");
                    asm volatile("cp.async.commit_group; cp.async.wait_group 0; fence.proxy.async.shared::cta;" ::: "memory");
                    asm volatile("barrier.sync 10, 128;" ::: "memory");

                    const unsigned s8 = c * kSlicesPerCta + sl;
                    const unsigned ch0 = (slice_base + sl) * 32u;
                    const uint32_t* b0p = b0 + ch0;
                    const uint2 bv0 = __ldg(reinterpret_cast<const uint2*>(b0p + 0u  + lane4 * 2u));
                    const uint2 bv1 = __ldg(reinterpret_cast<const uint2*>(b0p + 8u  + lane4 * 2u));
                    const uint2 bv2 = __ldg(reinterpret_cast<const uint2*>(b0p + 16u + lane4 * 2u));
                    const uint2 bv3 = __ldg(reinterpret_cast<const uint2*>(b0p + 24u + lane4 * 2u));

                    #pragma unroll
                    for (unsigned rb = 0u; rb < 2u; ++rb) {
                        uint32_t ea[16];
                        const uint64_t da = (2ull << 62) | (32ull << 32) | (1ull << 16) | ((x0_addr + rb * 4096u) >> 4);
                        cute::warpgroup_arrive();
                        mma32(da, db, ea, false, std::make_index_sequence<16>{});
                        mma32(da + 2u, db + 2u, ea, true, std::make_index_sequence<16>{});
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<0>();
                        #pragma unroll
                        for (auto& v : ea) cute::warpgroup_fence_operand(v);

                        const uint32_t r0_lo = pack_top(ea[0] * kQMul + bv0.x, ea[1] * kQMul + bv0.y,
                                                        ea[4] * kQMul + bv1.x, ea[5] * kQMul + bv1.y);
                        const uint32_t r0_hi = pack_top(ea[8] * kQMul + bv2.x, ea[9] * kQMul + bv2.y,
                                                        ea[12] * kQMul + bv3.x, ea[13] * kQMul + bv3.y);
                        const uint32_t r8_lo = pack_top(ea[2] * kQMul + bv0.x, ea[3] * kQMul + bv0.y,
                                                        ea[6] * kQMul + bv1.x, ea[7] * kQMul + bv1.y);
                        const uint32_t r8_hi = pack_top(ea[10] * kQMul + bv2.x, ea[11] * kQMul + bv2.y,
                                                        ea[14] * kQMul + bv3.x, ea[15] * kQMul + bv3.y);

                        const unsigned dst_r0 = x1_stage_addr + x1_smem_offset(s8, rb, r_in_wg, lane4);
                        const unsigned dst_r8 = dst_r0 + 512u;
                        // Local CTA store (st.async requires target != self CTA).
                        asm volatile("st.shared.v2.u32 [%0], {%1,%2};"
                                     :: "r"(dst_r0), "r"(r0_lo), "r"(r0_hi) : "memory");
                        asm volatile("st.shared.v2.u32 [%0], {%1,%2};"
                                     :: "r"(dst_r8), "r"(r8_lo), "r"(r8_hi) : "memory");
                        // Remote row-peers via st.async (STAS.64) with hardware complete_tx::bytes ordering.
                        #pragma unroll
                        for (unsigned dp = 1u; dp < unsigned(N); ++dp) {
                            const unsigned peer_c = (c + dp) % unsigned(N);
                            const unsigned rank = peer_c * unsigned(M) + r;
                            const unsigned p_r0 = map_peer(dst_r0, rank);
                            const unsigned p_r8 = map_peer(dst_r8, rank);
                            const unsigned rbar = map_peer(ready_x + s * 8u, rank);
                            asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v2.u32 [%0], {%1,%2}, [%3];"
                                         :: "r"(p_r0), "r"(r0_lo), "r"(r0_hi), "r"(rbar) : "memory");
                            asm volatile("st.async.weak.shared::cluster.mbarrier::complete_tx::bytes.v2.u32 [%0], {%1,%2}, [%3];"
                                         :: "r"(p_r8), "r"(r8_lo), "r"(r8_hi), "r"(rbar) : "memory");
                        }
                    }
                    if constexpr (kSlicesPerCta > 1u) {
                        asm volatile("barrier.sync 10, 128;" ::: "memory");
                    }
                }

                // 4) Fence local stores and arm ready_x[s] with remote STAS byte count.
                constexpr unsigned kRemoteX1Bytes = (unsigned(N) - 1u) * (kX1StageBytes / unsigned(N));
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync 10, 128;" ::: "memory");
                if (ltid == 0u) {
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                                 :: "r"(ready_x + s * 8u), "n"(kRemoteX1Bytes) : "memory");
                }
            }

            if (ltid < unsigned(N)) {
                const unsigned ebar = map_peer(empty_x0 + x0_slot * 8u, ltid * unsigned(M) + r);
                asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(ebar) : "memory");
            }

            if (it + 1u < my_steps) {
                const unsigned next_slot = x0_slot ^ 1u;
                if (it >= 1u) {
                    wait_parity_fast(empty_x0 + next_slot * 8u, 1u ^ (((it + 1u) >> 1) & 1u));
                }
                const auto next_tile = l1_tile_at<Full, Role>(bid, it + 1u, steps);
                generate_x0_tile<M, N>(inp, grid_row0, next_tile.row,
                                       base + kX0Off + next_slot * kX0SlotBytes,
                                       ready_x0 + next_slot * 8u, ltid, r, c);
            }
        }
    } else {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        asm volatile("setmaxnreg.inc.sync.aligned.u32 200;\n");
#endif
        const unsigned ltid = tid & 127u;
        const unsigned warp = ltid >> 5;
        const unsigned lane = ltid & 31u;
        const unsigned r_in_wg = warp * 16u + (lane >> 2);
        const unsigned lane4 = lane & 3u;

        const uint32_t low = (base >> 4) + (1u << 16);
        const uint32_t ax_base = low + (kX1Off >> 4) + wg * (64u * 8u);
        const uint32_t bw_base = low + (kW1Off >> 4);
        constexpr uint64_t high_w = wire::descriptor_high<TPOW_W_SWIZZLE>();
        constexpr uint64_t high_x = (2ull << 62) | (32ull << 32);

        const unsigned empty_w_peer = (ltid < unsigned(M)) ? map_peer(empty_w, c * unsigned(M) + ltid) : 0u;
        const unsigned empty_x_peer = (ltid < unsigned(N)) ? map_peer(empty_x, ltid * unsigned(M) + r) : 0u;

        uint32_t c_acc[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c_acc[i] = kOffset;

        #pragma unroll 1
        for (unsigned it = 0u; it < my_steps; ++it) {
            const auto tile = l1_tile_at<Full, Role>(bid, it, steps);
            const unsigned col = tile.col * 256u;
            const uint32_t* tile_bias = reinterpret_cast<const uint32_t*>(smem + kB1Off + tile.bank * 1024u);

            #pragma unroll 4
            for (unsigned t = 0u; t < 16u; ++t) {
                const unsigned s = t & 1u;
                const unsigned phase = (t >> 1) & 1u;
                wait_parity_sleep(ready_w + s * 8u, phase);
                wait_parity_sleep(ready_x + s * 8u, phase);
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

                #pragma unroll
                for (auto& v : c_acc) cute::warpgroup_fence_operand(v);
                cute::warpgroup_arrive();
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const uint32_t aslab = ax_base + ((s * kX1StageBytes + unsigned(i) * kX1PanelBytes) >> 4);
                    const uint32_t bslab = bw_base + ((s * kW1StageBytes + unsigned(i) * 32768u) >> 4);
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma256(high_x | (aslab + (j / 2) * 256u + (j % 2) * 2u),
                               high_w | (bslab + wire::mma_step<TPOW_W_SWIZZLE>(j)),
                               c_acc, std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c_acc) cute::warpgroup_fence_operand(v);

                if (ltid < 32u) {
                    const unsigned gate = 6u + s;
                    if (wg == 1u) {
                        asm volatile("barrier.arrive %0, 64;" :: "r"(gate) : "memory");
                    } else {
                        asm volatile("barrier.sync %0, 64;" :: "r"(gate) : "memory");
                        if (ltid < unsigned(M)) {
                            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                                         :: "r"(empty_w_peer + s * 8u) : "memory");
                        }
                        if (ltid < unsigned(N)) {
                            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                                         :: "r"(empty_x_peer + s * 8u) : "memory");
                        }
                    }
                }
            }

            #pragma unroll
            for (unsigned g = 0u; g < 4u; ++g) {
                uint32_t v0[16], v1[16];
                #pragma unroll
                for (unsigned j = 0u; j < 8u; ++j) {
                    const uint2 b = *reinterpret_cast<const uint2*>(tile_bias + g * 64u + j * 8u + lane4 * 2u);
                    const unsigned a0 = g * 32u + j * 4u;
                    v0[j * 2u]      = c_acc[a0 + 0u] * kQMul + b.x;
                    v0[j * 2u + 1u] = c_acc[a0 + 1u] * kQMul + b.y;
                    v1[j * 2u]      = c_acc[a0 + 2u] * kQMul + b.x;
                    v1[j * 2u + 1u] = c_acc[a0 + 3u] * kQMul + b.y;
                    asm volatile("mov.b32 %0, %1;" : "=r"(c_acc[a0 + 0u]) : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(c_acc[a0 + 1u]) : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(c_acc[a0 + 2u]) : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(c_acc[a0 + 3u]) : "n"(kOffset));
                }
                const uint4 z0 = make_uint4(
                    pack_top(v0[0], v0[1], v0[2], v0[3]), pack_top(v0[4], v0[5], v0[6], v0[7]),
                    pack_top(v0[8], v0[9], v0[10], v0[11]), pack_top(v0[12], v0[13], v0[14], v0[15]));
                const uint4 z1 = make_uint4(
                    pack_top(v1[0], v1[1], v1[2], v1[3]), pack_top(v1[4], v1[5], v1[6], v1[7]),
                    pack_top(v1[8], v1[9], v1[10], v1[11]), pack_top(v1[12], v1[13], v1[14], v1[15]));
                int8_t* dst0 = y_out + l1_out_offset(tile.row, col, wg, r_in_wg, g, lane4, 0u);
                asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w) : "memory");
                asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst0 + 512u), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w) : "memory");
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

#endif // __CUDACC__

} // namespace tpow_fused_l0_l1
#undef L1_HD
