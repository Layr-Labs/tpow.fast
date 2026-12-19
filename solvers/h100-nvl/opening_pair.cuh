#pragma once
#if TPOW_EMBED_V4 && TPOW_SIDE_TOPO == 2

// Complete grids only (K=2: 2,112 tile-rows = 25,344 units).
// A 1-wave L2 embed + 2-step 128-SM prefill makes H1 tiles 0..15 and
// pre-warms co_pair Bands 0..3, then co_pair makes the next 2,096 while
// consuming the preceding tiles in H2. The last two steps of H2 gather
// the remaining 16 tiles. All row numbers below count tiles of 192 rows.
namespace opening {
namespace early {
using namespace tpow_schedule;
#ifdef __CUDACC__
#define FHD __forceinline__ __device__ __host__
#else
#define FHD inline
#endif

enum class Pass { Prefill, PreH1, End, Main, Side, Retry };

// One publication counter per H1 output tile row. Readers return a
// separate credit after the last copy from a reusable slot. Independent
// readers never have to release storage to keep the main kernel moving.
constexpr unsigned prefill_tiles = 16, end_steps = 2;
constexpr unsigned steps = 524, probes = 256;
constexpr unsigned retry_count = 2110, returns = 2112, exc = 4224;
constexpr unsigned lead = 2, small_lead = 1, last_start = 5 + lead + small_lead;
constexpr unsigned ex_slots = 4;
constexpr unsigned phase = 16, slow_phase = 8, tail = 4, cols = 16 + tail;
static_assert(4 * steps < retry_count && retry_count + 2 == returns);
static_assert(returns + 4 * steps <= exc && exc + 2 * 1056 <= 6400);
static_assert(last_start + 16 <= 32 && prefill_tiles + 4 * steps == 2112);
static_assert(lead >= 1 && small_lead >= 1 && last_start <= prefill_tiles);

// Four ranks write four rows per step. Ranks 0/1 keep the last four
// columns live while the next row starts to arrive. Rank 2 sends three
// rows out of four to a slower group, using two banks of three slots.
// The other rank 2 rows and rank 3 have dedicated storage until the join.
FHD constexpr unsigned slow_wave(unsigned i, unsigned r) {
    return ((i >> 2) - 1) * 4 + r;
}
FHD constexpr bool direct_slow(unsigned i) {
    return i >= 520 || i % 4 == 3;
}
FHD constexpr unsigned slow_slot(unsigned i) {
    return 712 + 3 * ((i / 4) & 1) + i % 4;
}
FHD constexpr unsigned fast_slot(unsigned r) {
    return 704 + r;
}
FHD constexpr unsigned physical(unsigned i, unsigned r) {
    if (r == 3) return i < 524 - lead ? 32 + lead + i : 16 + i - (524 - lead);
    if (r == 2) {
        if (i % 4 == 3) {
            unsigned j = i / 4;
            return j < 131 - small_lead ? 560 + small_lead + j : 16 + lead + j - (131 - small_lead);
        }
        if (i >= 520) return 16 + lead + small_lead + (i - 520);
        return slow_slot(i);
    }
    return i == 523 ? 19 + lead + small_lead + r : fast_slot(r);
}

// Invert terminal slot placement so the outputs follow logical row order.
FHD constexpr unsigned logical(unsigned row) {
    if (row < 16) return row;
    if (row < 16 + lead) return 16 + 4 * (524 - lead + row - 16) + 3;
    row -= 16 + lead;
    if (row < small_lead) return 16 + 16 * (131 - small_lead + row) + 14;
    row -= small_lead;
    if (row < 3) return 16 + 4 * (520 + row) + 2;
    return 16 + 4 * 523 + (row - 3);
}

struct Plan {
    unsigned group, r, c;
    FHD constexpr bool slow() const { return group == 6; }
    FHD constexpr bool consumer() const { return group >= 4; }
    FHD constexpr bool shared_row(unsigned i) const {
        if (!consumer()) return r < 2 ? i < 523 : r == 2 && !direct_slow(i);
        return slow() ? i >= 4 : i >= 1;
    }
    FHD constexpr bool publish(unsigned i) const {
        if (r == 3) return i < 524 - lead;
        if (r == 2 && (i & 3) == 3) return i / 4 < 131 - small_lead;
        return shared_row(i);
    }
    FHD constexpr unsigned key(unsigned i) const {
        if (!consumer()) return 4 * i + r;
        return slow() ? 4 * slow_wave(i, r) + 2 : 4 * (i - 1) + r;
    }
    FHD constexpr unsigned distance() const { return r == 2 ? 8u : 1u; }
    FHD constexpr unsigned send_step() const { return slow() ? 15 : 15 - tail; }
    FHD constexpr unsigned x_panel(unsigned i, unsigned t, unsigned panel) const {
        return !slow() && shared_row(i) ? 2 * ((16 * (i - 1) + t) % cols) : panel;
    }
    template<bool Src>
    FHD constexpr Tile locate(unsigned i) const {
        if (!consumer()) {
            const unsigned col = 4 * group + c;
            const unsigned visit = ((col - phase / 2) & 15) ^ (((i + 1) & 1) ? 14 : 0);
            const unsigned dst = !Src && r < 2 && i < 523 ? (16 * i + visit) % cols : col;
            const unsigned row = Src ? 2 * ((2 * i + r / 2) % ex_slots) + r % 2 : physical(i, r);
            return {row, dst, 0, 0, i == 0, i != 0, false, false};
        }
        if (!slow()) {
            const unsigned row = i == 0 ? lead + small_lead + r : Src ? fast_slot(r) : 16 + key(i);
            return {row, 8 * (group - 4) + c, phase, 0, i == 0, i != 0, false, false};
        }
        const unsigned row = i < 4 ? 2 + lead + small_lead + r
                                   : Src ? slow_slot(slow_wave(i, r)) : 16 + key(i);
        return {row, 4 * (i & 3) + c, slow_phase, i & 1, true, false, bool(i & 3), false};
    }
};

FHD constexpr Plan plan(unsigned b, unsigned order) {
    unsigned g = (order >> (3 * (b / 16))) & 7, t = b & 15u;
    return g < 4 ? Plan{g, t & 3u, t / 4} : g < 6 ? Plan{g, t & 1u, t / 2} : Plan{g, t % 3, t / 3};
}
FHD constexpr unsigned independent_key(unsigned b, unsigned u) {
    return b < 16 ? 4 * (u - lead) + 3 : 16 * (u - small_lead) + 14;
}
template<bool Src>
FHD constexpr unsigned independent_row(unsigned b, unsigned u) {
    if (b < 16 && u < lead) return u;
    if (b >= 16 && u < small_lead) return lead + u;
    return Src ? (b < 16 ? 32 : 560) + u : 16 + independent_key(b, u);
}
template<bool Src>
FHD constexpr Tile side(unsigned block, unsigned i) {
    if (block < 16)
        return {independent_row<Src>(block, i), block, 24, 0, i == 0, i != 0, false, false};
    const unsigned j = i >> 2, v = i & 3;
    const unsigned g = (j & 1) ? 3 - v : v;
    const bool retain = i != 0 && v == 0;
    return {independent_row<Src>(block, j), 4 * g + block - 16, 0, (i - j) & 1,
            !retain, retain, v != 0, false};
}
template<bool Src>
FHD constexpr Tile retry(unsigned block, unsigned i, unsigned n) {
    const unsigned u = i + (block < 16 ? 524 : 131) - n;
    return {independent_row<Src>(block, u), block & 15u, block < 16 ? 24u : 0u,
            0, i == 0, i != 0, false, false};
}
template<int M, int N>
FHD constexpr Tile pre(unsigned block, unsigned i, unsigned layout) {
    Tile t{};
    if constexpr (M == 1) {
        t = tile_at<1, 2>(block, i, end_steps);
        t.phase = (layout >> 20) & 30u;
    } else {
        t = four_tile<M, N>(block + (M == 2 ? 112 : 0), i, layout);
    }
    return t;
}
template<int M, int N, bool Src>
FHD constexpr Tile last(unsigned block, unsigned i, unsigned layout) {
    Tile t = pre<M, N>(block, i, layout);
    t.row = Src ? last_start + t.row : logical(last_start + t.row);
    return t;
}
#undef FHD
} // namespace early

// The prefill uses four pairs of embedding blocks. The last eight
// H1 readers take four steps to process their two rows. The main
// kernel instead leaves four embedding blocks and twelve H2 readers.
namespace first_layer {
constexpr unsigned bands = 3 * 5;
constexpr unsigned extra = 1;
constexpr unsigned total = bands + extra;
constexpr unsigned main_tiles = 2 * total;
constexpr unsigned main_slots = 6;
constexpr unsigned slow_slots = 2;
constexpr unsigned slots = main_slots + slow_slots;
constexpr unsigned credits = 1056;
static_assert((bands - 12 * extra) < 13 && bands >= 12 * extra);
static_assert(total <= credits && main_slots >= 6 && slow_slots >= 2);
static_assert(main_tiles == 32);

// The next iteration's first read is posted before the current
// iteration returns its credit. Allow two complete steps in each ring.
__device__ __forceinline__ unsigned slot(unsigned band) {
    return band >= bands ? main_slots + (band - bands) % slow_slots : band % main_slots;
}

// Insert the slow band after three regular bands.
__device__ __forceinline__ unsigned destination(unsigned task) {
    unsigned group = task / 13, i = task % 13;
    if (group >= extra) return task - extra;
    return i == 3 ? bands + group : 12 * group + i - (i > 3);
}

template<int M, int N>
__device__ __forceinline__ Tile tile(unsigned i, unsigned layout) {
    const unsigned b = blockIdx.x;
    const unsigned group = (layout >> (3 * (b / 16))) & 7u;
    const unsigned inc = (layout >> 20) & 30u, delta = (layout >> 24) & 30u;
    if constexpr (M == 4) {
        return {6 * i + (b & 3), 4 * group + ((b >> 2) & 3),
                (delta * group) & 31u, 0, i == 0, i != 0, false, false};
    } else if constexpr (N == 8) {
        return {6 * i + 4 + (b & 1), ((b >> 1) & 7) + 8 * (group & 1),
                (group == 4 ? inc : (inc + delta) & 31u), 0, i == 0, i != 0, false, false};
    } else if constexpr (N == 4) {
        return {2 * bands + 2 * (i / 4) + (b & 1), ((b & 7) >> 1) + 4 * (i & 3),
                24, i & 1, true, false, bool(i & 3), false};
    }
}

// Use distinct counters for each logical band. Readers acquire two
// producer completions. A producer reusing the physical slot acquires
// all 32 reader completions (four visits of eight in the slow ring).
__device__ __forceinline__ void wait(uint32_t* p, unsigned required) {
    unsigned v;
    do {
        asm volatile("ld.acquire.gpu.global.u32 %0,[%1];" : "=r"(v) : "l"(p) : "memory");
    } while (v < required);
    asm volatile("fence.proxy.async.global;" ::: "memory");
}

__device__ __forceinline__ void post(uint32_t* p) {
    unsigned old;
    asm volatile("atom.release.gpu.global.add.u32 %0,[%1],1;" : "=r"(old) : "l"(p) : "memory");
}

// Within a cluster the consumer blocks wait on the input. Only use
// block-local barriers in this loop. Match cluster barriers at the ends.
template<bool Prefill>
__device__ __forceinline__ void feed(
    uint32_t* gates,
    const tpow_embed_v4::EmbedInput* __restrict__ input,
    const CUtensorMap* tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* y_panel,
    int x0_row_base)
{
    using namespace tpow_embed_v4;
    using namespace tpow_embed_v4::detail;
    constexpr int CN = 2;
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    constexpr unsigned pairs = Prefill ? 4 : 2;
    const unsigned pair = (blockIdx.x & (2 * pairs - 1)) / 2u, col = blockIdx.x & 1;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + 16;
    const int tid = threadIdx.x, wg = tid / 128;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
    }
    if (tid == 0) {
        #pragma unroll
        for (int j = 0; j < 3; ++j)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + 2 * A + p * B, tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }

    __syncthreads();
    wait_parity(weights, 0);
    for (unsigned task = (Prefill ? pair : early::ex_slots + pair); task < (Prefill ? total : 2 * early::steps); task += pairs) {
        const unsigned logical = Prefill ? destination(task) : task;
        const unsigned resident = Prefill ? slot(logical) : logical % early::ex_slots;
        if (tid == 0) {
            unsigned d = Prefill ? (logical >= bands ? slow_slots : main_slots) : early::ex_slots;
            if (logical >= d + (Prefill && logical >= bands ? bands : 0))
                first_layer::wait(gates + credits + logical - d, 32);
        }
        __syncthreads();
        // One warpgroup expands the next 128 inputs into the opposite
        // bank while two consume the current inputs. Each column block
        // generates both halves locally to allow independent progress.
        #pragma unroll 1
        for (int step = -1; step < 3; ++step) {
            const unsigned bank = unsigned(step) & 1;
            if (wg == 2 && step < 2) {
                unsigned row = x0_row_base + logical * 384u + (step + 1) * 128u;
                #pragma unroll 1
                for (unsigned sub = 0; sub < 2; ++sub) {
                    uint32_t w[8];
                    unsigned q = tid - 256 + 128 * sub;
                    tpow::prg_block_mid(input->mid, input->first + 2ull * row + q, w);
                    #pragma unroll
                    for (auto& word : w) word = tpow::bswap32(word);
                    unsigned off = q * 32;
                    const unsigned dst = (bank ^ 1u) * A + (off ^ ((off >> 3) & 48u));
                    *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
                    *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
                }
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            } else if (wg < 2 && step >= 0) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                write_panel<CN, 0>(smem, y_panel, col, 3 * resident + step, bank);
            }
            __syncthreads();
        }
        asm volatile("fence.proxy.async.global;" ::: "memory");
        __syncthreads();
        if (tid == 0) post(gates + logical);
    }
}
} // namespace first_layer

// 1-wave L2-resident embed prefill (72 CTAs = 36 1x2 pairs, 1 128-row M-tile/pair):
// pairs 0..23 write 16 prefill tile-rows to x_prefill; pairs 24..35 pre-warm co_pair
// Bands 0..3 (8 tile-rows) into x_copair and publish gates_copair[exc + 0..3] = 2.
__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
embed_opening_prefill(
    const tpow_embed_v4::EmbedInput* __restrict__ input,
    const __grid_constant__ CUtensorMap tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    unsigned row_base,
    int8_t* x_prefill,
    int8_t* x_copair,
    uint32_t* gates_copair)
{
    using namespace tpow_embed_v4;
    using namespace tpow_embed_v4::detail;
    constexpr int CN = 2;
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const unsigned pair = blockIdx.x >> 1, col = blockIdx.x & 1u;
    const bool is_co = pair >= 24u;
    const int mt = is_co ? int(pair - 24u) : int(pair);
    const unsigned x0_base = is_co ? (row_base + early::prefill_tiles * 192u) : row_base;
    int8_t* y_panel = is_co ? x_copair : x_prefill;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + 16;
    const int tid = threadIdx.x, wg = tid / 128;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
    }
    if (tid == 0) {
        #pragma unroll
        for (int j = 0; j < 3; ++j)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + 2 * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }
    if (blockIdx.x == 0 && tid < int(early::ex_slots)) {
        gates_copair[early::exc + unsigned(tid)] = 2u;
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    if (wg == 2) {
        const unsigned q = unsigned(tid - 256) + col * 128u;
        const unsigned local = (x0_base + unsigned(mt) * unsigned(BM)) * 2u + q;
        uint32_t w[8]{};
        if (local < input->blocks) {
            tpow::prg_block_mid(input->mid, input->first + local, w);
            #pragma unroll
            for (auto& word : w) word = tpow::bswap32(word);
        }
        const unsigned off = q * 32u;
        const unsigned dst = off ^ ((off >> 3) & 48u);
        *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
        *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
        uint32_t remote;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(base + dst), "r"(col ^ 1u));
        asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]) : "memory");
        asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    } else {
        wait_parity(weights, 0);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    if (wg < 2) {
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        write_panel<CN, 0>(smem, y_panel, col, mt, 0);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// A side stream might make no forward progress during the main kernel.
// The main kernel never waits on these probes. A miss redirects further
// reads in this block to immutable prefill data until the stream join.
__device__ __forceinline__ bool available(unsigned* p, unsigned need) {
    #pragma unroll 1
    for (unsigned j = 0; j < early::probes; j++) {
        unsigned value;
        asm volatile("ld.acquire.gpu.global.u32 %0,[%1];" : "=r"(value) : "l"(p) : "memory");
        if (value >= need) {
            asm volatile("fence.proxy.async.global;" ::: "memory");
            return true;
        }
    }
    return false;
}

template<int M, int N, early::Pass Pass>
__device__ __forceinline__ void hidden_body(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       unsigned length, uint32_t* gates = nullptr) {
    constexpr bool Feed = Pass == early::Pass::Prefill;
    constexpr bool main_pair = Pass == early::Pass::Main;
    constexpr bool reader = main_pair && M != 4;
    constexpr bool pre_h1 = Pass == early::Pass::PreH1;
    constexpr bool end = Pass == early::Pass::End;
    const auto plan = early::plan(blockIdx.x, length);
    constexpr bool four = !Feed || M == 4;
    constexpr bool concurrent = Pass == early::Pass::Side;
    constexpr bool replay = Pass == early::Pass::Retry;
    unsigned iterations = early::steps;
    if constexpr (end || pre_h1) iterations = early::end_steps;
    if constexpr (replay) iterations = length;
    if constexpr (Feed) iterations = (N == 8 || M == 4) ? 5 : 4;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 3 && N == 4 && main_pair) || (M == 4 && N == 4)
                  || (M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    const int consumers = M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto locate = [&](unsigned i, auto source) {
        if constexpr (main_pair) {
            return plan.template locate<decltype(source)::value>(i);
        } else if constexpr (Pass == early::Pass::Side) {
            return early::side<decltype(source)::value>(blockIdx.x, i);
        } else if constexpr (replay) {
            return early::retry<decltype(source)::value>(blockIdx.x, i, length);
        } else if constexpr (pre_h1) {
            return early::pre<M, N>(blockIdx.x, i, length);
        } else if constexpr (end) {
            return early::last<M, N, decltype(source)::value>(blockIdx.x, i, length);
        } else {
            static_assert(Feed);
            return first_layer::tile<M, N>(i, length);
        }
    };
    bool missed = false;
    auto issue = [&](unsigned it, unsigned t) {
        if ((concurrent ? tid == 0 : tid < 32 && elected) && it < iterations) {
            if constexpr (concurrent) {
                const bool small = blockIdx.x >= 16;
                const unsigned u = small ? it / 4 : it;
                if (t == 0 && !missed && (!small || !(it & 3))
                    && u >= (small ? early::small_lead : early::lead)) {
                    if (!available(gates + early::independent_key(blockIdx.x, u), 16u)) {
                        missed = true;
                        atomicMax(gates + early::retry_count + unsigned(small), (small ? 131u : 524u) - u);
                    }
                }
            }
            if constexpr (main_pair) {
                if constexpr (reader) {
                    if (t == 0 && (M != 3 || !(it & 3)) && plan.shared_row(it))
                        first_layer::wait(gates + plan.key(it), 16);
                } else {
                    if (t == 0) first_layer::wait(gates + early::exc + 2 * it + plan.r / 2, 2);
                    if (t == 14 && plan.shared_row(it) && it >= plan.distance())
                        first_layer::wait(gates + early::returns + plan.key(it - plan.distance()), 16);
                }
            }
            const auto tile = locate(it, std::true_type{});
            if constexpr (Feed) {
                if (t == 0 && (M == 4 || N == 8 || !(it & 3)))
                    first_layer::wait(gates + tile.row / 2, 2);
            }
            const auto tx = transfer<false>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            // Keep every slot's arrival/empty protocol intact even when a
            // resident operand survives. Each tile advances each parity 8 times.
            if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = M == 3 ? (blockIdx.x & 15u) % 3 : blockIdx.x % M;
            const unsigned c = M == 3 ? (blockIdx.x & 15u) / 3 : blockIdx.x / M % N;
            if (tx.x) {
                uint64_t activation;
                if constexpr (TPOW_X_HINT) {
                    if (tile.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    else
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                } else {
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                }
                unsigned source = concurrent && missed ? 0u : tile.row;
                if constexpr (Feed)
                    source = 2 * first_layer::slot(tile.row / 2) + (tile.row & 1);
                const int8_t* input = x + act_offset_tile(reader ? plan.x_panel(it, t, tx.panel) : tx.panel, source);
                // A 1 by 2 pair shares two full panels. A 4 by 4 group
                // uses two senders per panel. The 2 by 8 layout uses four.
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                constexpr unsigned perPanel = four ? N / 2 : (N == 2 ? 1 : 4);
                constexpr unsigned bytes = kXBytes / perPanel;
                #pragma unroll
                for (unsigned slice = c; slice < 2 * perPanel; slice += N) {
                    unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + half * kPanelBytes + offset),
                                    "l"(input + half * kActStride + offset), "r"(bar),
                                    "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                }
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                if constexpr (M == 3) {
                    // Ranks 0/1 each send half the first panel. Rank 2
                    // sends the whole second panel to this group of three.
                    const unsigned p = r == 2;
                    const unsigned off = (r & 1u) * 16384u;
                    const unsigned bytes = p ? 32768 : 16384;
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128 + off;
                    const unsigned b = dst + p * kPanelBytes + kXBytes + off;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(7u << (3 * c))), "l"(policy), "r"(bytes) : "memory");
                } else if constexpr (M == 4) {
                    // Ranks 0/1 send the two halves of panel 0.
                    // Ranks 2/3 do likewise for panel 1.
                    const unsigned p = r >> 1;
                    const unsigned off = (r & 1u) * 16384u;
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128 + off;
                    const unsigned b = dst + p * kPanelBytes + kXBytes + off;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 16384, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(15u << (4 * c))), "l"(policy) : "memory");
                } else {
                    #pragma unroll
                    for (unsigned p = r; p < 2; p += M) {
                        const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                        unsigned b = dst + p * kPanelBytes + kXBytes;
                        if constexpr (M == 1) {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3;"
                                         :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                        } else {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3, %4;"
                                         :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c))), "l"(policy) : "memory");
                        }
                    }
                }
            }
        }
    };
    issue(0, 0);

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < iterations; ++iter) {
        const auto tile = locate(iter, std::false_type{});
        const int col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        #pragma unroll ((end || pre_h1) ? 4 : 2)
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if constexpr (Feed) {
                // All 16 reads are now in shared memory. The producer
                // can overwrite the global slot during the last dot.
                if (t == 15 && tid == 0) {
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + first_layer::credits + tile.row / 2);
                }
            }
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            // The producer posts after all 384 threads finish the
            // preceding stores. Every reader returns a credit after
            // copying the columns that the next producer may reuse.
            if constexpr (main_pair && !reader) {
                if (t == 0 && iter && plan.publish(iter - 1)) {
                    asm volatile("barrier.sync 9, 384;" ::: "memory");
                    if (tid == 0) first_layer::post(gates + plan.key(iter - 1));
                }
            }
            if constexpr (reader) {
                if (plan.shared_row(iter) && t == plan.send_step() - 1 && tid == 128) {
                    wait_stage(ready + 8, ((plan.send_step() / 2) & 1));
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + early::returns + plan.key(iter));
                }
            }
            if constexpr (main_pair && !reader) {
                if (t == 15 - 1 && tid == 128) {
                    wait_stage(ready + 8, 1);
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + early::exc + first_layer::credits + 2 * iter + plan.r / 2);
                }
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // Group 2 can retire an even stage after submitting the next
            // odd stage. Groups 0 and 1 drain after each stage.
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M, N>(release, 0);
            }
            if (!main_pair && t == 15) {
                #pragma unroll
                for (int j = 0; j < (Feed ? 2 : 4); ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            release_stage<M, N>(release, s);
        }
        if constexpr (main_pair) {
            epilogue<true, 0, false>(c, tile.row, col, tile_bias, y);
            #pragma unroll
            for (int j = 0; j < 128; ++j)
                asm volatile("mov.b32 %0, %1;" : "=r"(next[j]) : "n"(kOffset));
        } else {
            epilogue<true, Feed ? 2 : 4>(c, tile.row, col, tile_bias, y, first_bias, next);
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

__global__ void __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
feed_first(const tpow_embed_v4::EmbedInput* input, const __grid_constant__ CUtensorMap tmap,
           const uint32_t* __restrict__ b0, unsigned row_base, int8_t* x,
           const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* y, uint32_t* gates, unsigned layout) {
    // Only the logical group moves. The rank within each cluster
    // is unchanged, so multicast masks keep the same recipients.
    const unsigned group = (layout >> (3 * (blockIdx.x / 16))) & 7u;
    if (group < 4) {
        hidden_body<4, 4, early::Pass::Prefill>(x, w, bias, y, layout, gates);
    } else if (group < 6) {
        hidden_body<2, 8, early::Pass::Prefill>(x, w, bias, y, layout, gates);
    } else if ((blockIdx.x & 15u) < 8) {
        hidden_body<2, 4, early::Pass::Prefill>(x, w, bias, y, layout, gates);
    } else {
        // Match the cluster-wide setup and drain in hidden_body.
        asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        first_layer::feed<true>(gates, input, &tmap, b0, x, row_base);
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}

__global__ void __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
co_pair(const tpow_embed_v4::EmbedInput* input, const __grid_constant__ CUtensorMap tmap,
        const uint32_t* b0, unsigned row_base, int8_t* x, const int8_t* w,
        const uint32_t* b, const int8_t* w2, const uint32_t* b2, int8_t* inter,
        int8_t* y, uint32_t* gates, unsigned layout) {
    const unsigned g = early::plan(blockIdx.x, layout).group;
    if (g < 4) {
        hidden_body<4, 4, early::Pass::Main>(x, w, b, inter, layout, gates);
    } else if (g < 6) {
        hidden_body<2, 8, early::Pass::Main>(inter, w2, b2, y, layout, gates);
    } else if ((blockIdx.x & 15) < 12) {
        hidden_body<3, 4, early::Pass::Main>(inter, w2, b2, y, layout, gates);
    } else {
        asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        first_layer::feed<false>(gates + early::exc, input, &tmap, b0, x, row_base);
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}

__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
co_side(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, uint32_t* gates) {
    hidden_body<1, 2, early::Pass::Side>(x, w, b, y, 0, gates);
}

// The two groups may have stopped reading valid data at different rows.
// Each gets sixteen blocks to overwrite every column starting with that
// group's earliest miss. All producers have finished by this point.
__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
again16(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, uint32_t* gates) {
    const unsigned count = gates[early::retry_count + unsigned(blockIdx.x >= 16)];
    if (!count) return;
    hidden_body<1, 2, early::Pass::Retry>(x, w, b, y, count, gates);
}

template<int M, int N>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(M * N, 1, 1)
co_prefill(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, unsigned layout) {
    hidden_body<M, N, early::Pass::PreH1>(x, w, b, y, layout);
}

template<int M, int N>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(M * N, 1, 1)
co_end(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, unsigned layout) {
    hidden_body<M, N, early::Pass::End>(x, w, b, y, layout);
}

} // namespace opening
#endif
