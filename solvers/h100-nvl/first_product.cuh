#pragma once

// Each band contains two 192-row activation tiles. Four clusters
// share two bands in 4 by 4 groups. Another two share one band
// in 2 by 8 groups. The final group of eight readers takes four
// steps per band, leaving eight blocks to produce new input.
// Twenty additional blocks handle the tail on a separate stream.
namespace first_layer {
constexpr unsigned bands = 3 * 138;
constexpr unsigned extra = 34;
constexpr unsigned total = bands + extra;
constexpr unsigned main_tiles = 2 * total;
constexpr unsigned main_slots = 6;
constexpr unsigned slow_slots = 2;
constexpr unsigned slots = main_slots + slow_slots;
constexpr unsigned credits = 512;
static_assert((bands - 12 * extra) < 13 && bands >= 12 * extra);
static_assert(total <= credits && main_slots >= 6 && slow_slots >= 2);
static_assert((main_tiles + 128 + 32) * 192 == kRows);

// The next iteration's first read is posted before the current
// iteration returns its credit. Allow two complete steps in each ring.
#ifdef __CUDACC__
#define FIRST_HD __host__ __device__ __forceinline__
#else
#define FIRST_HD inline
#endif

FIRST_HD constexpr unsigned slot(unsigned band) {
    return band >= bands ? main_slots + (band - bands) % slow_slots : band % main_slots;
}

// Insert a slow band after the first three of each group of twelve.
// The last six regular bands have no insertion.
FIRST_HD constexpr unsigned destination(unsigned task) {
    unsigned group = task / 13, i = task % 13;
    if (group >= extra) return task - extra;
    return i == 3 ? bands + group : 12 * group + i - (i > 3);
}

template<int M, int N>
FIRST_HD constexpr Tile tile_for(unsigned b, unsigned i, unsigned layout) {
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
    } else {
        static_assert(N == 2);
        if (b < 16) return {main_tiles + i, b, 0, 0, i == 0, i != 0, false, false};
        unsigned u = i % 32, g = i / 32;
        return {main_tiles + 128 + ((g & 1) ? 31 - u : u), g * 4 + b - 16, 0, g & 1,
                u == 0, u != 0, i != 0 && u == 0, false};
    }
}

#undef FIRST_HD

#ifdef __CUDACC__
template<int M, int N>
__device__ __forceinline__ Tile tile(unsigned i, unsigned layout) {
    return tile_for<M, N>(blockIdx.x, i, layout);
}

// Use distinct counters for each logical band. Readers acquire two
// producer completions per epoch (2 * ep1). A producer reusing the
// physical slot acquires all 32 reader completions per epoch (32 * ep1).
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

#if TPOW_EMBED_V4
// Eight blocks in four pairs. Avoid cluster barriers inside this loop.
// Other blocks in the same cluster need the data being published.
__device__ __forceinline__ void feed(
    uint32_t* gates,
    uint32_t ep1,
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
    // The upper octet of the embedding cluster forms four pairs.
    const unsigned pair = (blockIdx.x & 7u) / 2u, col = blockIdx.x & 1;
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
    const unsigned credit_req = 32u * ep1;
    for (unsigned task = pair; task < total; task += 4) {
        const unsigned logical = destination(task);
        const unsigned resident = slot(logical);
        if (tid == 0) {
            const unsigned d = logical >= bands ? slow_slots : main_slots;
            if (logical >= d + (logical >= bands ? bands : 0u))
                first_layer::wait(gates + credits + logical - d, credit_req);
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
#endif
#endif
} // namespace first_layer
