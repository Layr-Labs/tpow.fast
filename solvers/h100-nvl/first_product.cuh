#pragma once

// A band holds two 192-row activation tiles. The first six clusters
// consume three bands per step. Eight blocks of the seventh cluster
// finish one more band every four steps. Its remaining blocks embed
// all these bands. The twenty independent blocks handle the tail.
// Parameterized across kTilesPerBlock in {128, 256}.
namespace first_layer {
static_assert(tpow_schedule::kTilesPerBlock == 128 || tpow_schedule::kTilesPerBlock == 256);
constexpr unsigned main_steps = (tpow_schedule::kTilesPerBlock / 128u) * 138u;
constexpr unsigned bands = 3u * main_steps;
constexpr unsigned extra = (tpow_schedule::kTilesPerBlock / 128u) * 34u;
constexpr unsigned slow_steps = 4u * extra;
constexpr unsigned total = bands + extra;
constexpr unsigned main_tiles = 2u * total;
constexpr unsigned main_slots = 6;
constexpr unsigned slow_slots = 2;
constexpr unsigned slots = main_slots + slow_slots;
constexpr unsigned credits = (total <= 512u) ? 512u : 1024u;
static_assert((bands - 12u * extra) < 13u && bands >= 12u * extra);
static_assert(total <= credits && main_slots >= 6 && slow_slots >= 2);
static_assert((main_tiles + tpow_schedule::kTilesPerBlock + tpow_schedule::kTilesPerBlock / 4u) * 192u == tpow_schedule::kRows);

// The next iteration's first read is posted before the current
// iteration returns its credit. Allow two complete steps in each ring.
__device__ __forceinline__ unsigned slot(unsigned band) {
    return band >= bands ? main_slots + (band - bands) % slow_slots : band % main_slots;
}

// Insert a slow band after the first three of each group of twelve.
// The last six (or twelve) regular bands have no insertion.
__device__ __forceinline__ unsigned destination(unsigned task) {
    unsigned group = task / 13u, i = task % 13u;
    if (group >= extra) return task - extra;
    return i == 3u ? bands + group : 12u * group + i - (i > 3u);
}

template<int N>
__device__ __forceinline__ tpow_schedule::Tile tile(unsigned i) {
    unsigned b = blockIdx.x;
    if constexpr (N == 8) {
        return {6 * i + 2 * (b / 32) + (b & 1), (b >> 1) & 15, 8 * (b / 32), 0,
                i == 0, i != 0, false, 0u};
    } else if constexpr (N == 4) {
        return {2 * bands + 2 * (i / 4) + (b & 1), ((b & 7) >> 1) + 4 * (i & 3),
                24, i & 1, true, false, bool(i & 3), 0u};
    } else {
        static_assert(N == 2);
        if (b < 16) return {main_tiles + i, b, 0, 0, i == 0, i != 0, false, 0u};
        constexpr unsigned n = tpow_schedule::kTilesPerBlock / 4u;
        unsigned u = i % n, g = i / n;
        return {main_tiles + tpow_schedule::kTilesPerBlock + ((g & 1) ? (n - 1u - u) : u),
                g * 4u + b - 16u, 0, g & 1u,
                u == 0, u != 0, i != 0 && u == 0, 0u};
    }
}

// Use distinct counters for each logical band. Readers acquire two
// producer completions. A producer reusing the physical slot acquires
// all 32 reader completions (four visits of eight in the slow ring).
#ifdef __CUDACC__
__device__ __forceinline__ void wait(uint32_t* p, unsigned required) {
    unsigned v;
    asm volatile("ld.acquire.gpu.global.u32 %0,[%1];" : "=r"(v) : "l"(p) : "memory");
    if (v < required) {
        do {
#if defined(__CUDA_ARCH__)
            __nanosleep(32);
#endif
            asm volatile("ld.acquire.gpu.global.u32 %0,[%1];" : "=r"(v) : "l"(p) : "memory");
        } while (v < required);
    }
    asm volatile("fence.proxy.async.global;" ::: "memory");
}

__device__ __forceinline__ void post(uint32_t* p) {
    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(p) : "memory");
}
#endif

#if TPOW_EMBED_V4
// Eight blocks in four pairs. Avoid cluster barriers inside this loop.
// Other blocks in the same cluster need the data being published.
__device__ __forceinline__ void feed(
    uint32_t* gates,
    const tpow_embed_v4::EmbedInput* __restrict__ input,
    const CUtensorMap* tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* y_panel,
    int x0_row_base,
    unsigned epoch = 1u)
{
    using namespace tpow_embed_v4;
    using namespace tpow_embed_v4::detail;
    constexpr int CN = 2;
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const unsigned pair = (blockIdx.x - 104u) / 2u, col = blockIdx.x & 1;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + 16;
    const int tid = threadIdx.x, wg = tid / 128;
    const EmbedInput in = *input;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
    }
    if (tid == 0) {
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + 2 * A + p * B, tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }

    __syncthreads();
    wait_parity(weights, 0);
    for (unsigned task = pair; task < total; task += 4) {
        const unsigned logical = destination(task);
        const unsigned resident = slot(logical);
        const unsigned d = logical >= bands ? slow_slots : main_slots;
        const bool need_wait = logical >= d + (logical >= bands ? bands : 0);
        // One warpgroup expands the next 128 inputs into the opposite
        // bank while two consume the current inputs. During step == -1,
        // tid == 0 acquires any needed consumer credits in parallel with
        // warpgroup 2's first PRG expansion before step == 0 writes y_panel.
        #pragma unroll 1
        for (int step = -1; step < 3; ++step) {
            const unsigned bank = unsigned(step) & 1;
            if (wg == 2 && step < 2) {
                unsigned row = x0_row_base + logical * 384u + (step + 1) * 128u;
                #pragma unroll 1
                for (unsigned sub = 0; sub < 2; ++sub) {
                    uint32_t w[8];
                    unsigned q = tid - 256 + 128 * sub;
                    tpow::prg_block_mid(in.mid, in.first + 2ull * row + q, w);
                    #pragma unroll
                    for (auto& word : w) word = tpow::bswap32(word);
                    unsigned off = q * 32;
                    const unsigned dst = (bank ^ 1u) * A + (off ^ ((off >> 3) & 48u));
                    *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
                    *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
                }
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            } else if (step < 0) {
                if (tid == 0 && need_wait) {
                    first_layer::wait(gates + credits + logical - d, 32u * epoch);
                }
            } else if (wg < 2) {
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
} // namespace first_layer
