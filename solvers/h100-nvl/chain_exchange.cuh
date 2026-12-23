#pragma once
#include <stdint.h>

// After the successor-weighted assignment, exchange runs between two
// 32-quad cycles. Only the choice of channel permutation is affected.
#ifdef __CUDACC__
#define CHAIN_HD __host__ __device__ __forceinline__
#else
#define CHAIN_HD inline
#endif

namespace chain_exchange {

struct Pair {
    unsigned a, b;
};

CHAIN_HD Pair slots(unsigned pair, unsigned parity, unsigned round,
                    unsigned step, unsigned shift) {
    // First eight cycles against the last eight, changing partners each round.
    const unsigned partner = 8u + ((pair + 3u * round) & 7u);
    return {64u * pair + 2u * step + parity,
            64u * partner + 2u * ((step + shift) & 31u) + parity};
}

struct Delta {
    int column, boundary;
};

// Same physical links as tpow_parc4::joint_cost. Both column neighbors
// belong to the opposite parity. W4 reads the panels in reverse order.
CHAIN_HD int column_gain(const uint8_t* cols, const uint16_t* p, bool reverse,
                         unsigned q, unsigned i, unsigned old_row, unsigned new_row) {
    const unsigned same = p[4u * (q ^ 1u) + i];
    int gain = int(cols[old_row + same]) - int(cols[new_row + same]);
    const bool internal = (((q >> 4) ^ q) & 1u) != 0u;
    if (internal || ((q >> 5) & 3u) != (((q & 1u) ^ unsigned(reverse)) ? 3u : 0u)) {
        const int stride = !internal && reverse ? -49 : 15;
        const int other = int(q) + ((q & 1u) ? stride : -stride);
        const unsigned k = p[4 * other + i];
        gain += int(cols[old_row + k]) - int(cols[new_row + k]);
    }
    return gain;
}

// This edge joins the two current groups to the next two. If the decisions
// agree, the original edges survive (possibly in the other cycle).
CHAIN_HD int crossing_gain(const uint8_t* rows, unsigned a, unsigned b,
                           unsigned next_a, unsigned next_b) {
    return int(rows[a + next_a]) + int(rows[b + next_b])
         - int(rows[a + next_b]) - int(rows[b + next_a]);
}

CHAIN_HD Delta delta(const uint8_t* rows, const uint8_t* cols, const uint16_t* p,
                     bool reverse, Pair q, unsigned i, int column_weight) {
    const unsigned a = 4096u * p[4 * q.a + i], b = 4096u * p[4 * q.b + i];
    const uint16_t* na = p + 4u * ((q.a & ~63u) | ((q.a + 2u) & 63u));
    const uint16_t* nb = p + 4u * ((q.b & ~63u) | ((q.b + 2u) & 63u));
    const unsigned rot = (i + 1u) & 3u;
    return {column_weight * (column_gain(cols, p, reverse, q.a, i, a, b) +
                             column_gain(cols, p, reverse, q.b, i, b, a)),
            11 * crossing_gain(rows, a, b, na[rot], nb[rot]) +
             3 * crossing_gain(rows, a, b, na[i], nb[i])};
}

struct Path {
    int gain;
    unsigned mask;
};

CHAIN_HD Path best(Path a, Path b) {
    return (a.gain > b.gain || (a.gain == b.gain && a.mask < b.mask)) ? a : b;
}

CHAIN_HD Path concat(Path a, Path b) {
    return {a.gain + b.gain, a.mask | b.mask};
}

// Row = swap at the start of the interval. Column = swap just past its end.
// Each step owns its outgoing boundary, including the edge 31 -> 0.
struct Table {
    Path v[2][2];
};

CHAIN_HD Table single(Delta d, unsigned step) {
    const unsigned bit = 1u << step;
    Table t;
    t.v[0][0] = {0, 0};
    t.v[0][1] = {d.boundary, 0};
    t.v[1][0] = {d.column + d.boundary, bit};
    t.v[1][1] = {d.column, bit};
    return t;
}

CHAIN_HD Table join(Table a, Table b) {
    Table c;
    for (int i = 0; i != 2; ++i)
        for (int j = 0; j != 2; ++j)
            c.v[i][j] = best(concat(a.v[i][0], b.v[0][j]), concat(a.v[i][1], b.v[1][j]));
    return c;
}

CHAIN_HD Path close_cycle(Table t) {
    return best(t.v[0][0], t.v[1][1]);
}

#if defined(__CUDACC__)
// One block per alignment. Four warps load the four positions of every
// quad. Warp zero composes transfer tables for lengths 2, 4, 8, 16, 32.
__global__ void __launch_bounds__(128)
score_runs(const uint8_t* __restrict__ dist, const uint16_t* __restrict__ perm,
           uint64_t* __restrict__ choices, unsigned parity, unsigned round) {
    constexpr unsigned full = 0xffffffffu;
    const unsigned step = threadIdx.x & 31u, i = threadIdx.x >> 5;
    const unsigned layer = blockIdx.y, pair = blockIdx.x >> 5, shift = blockIdx.x & 31u;
    const uint8_t* rows = dist + (layer << 24);
    const uint8_t* cols = rows + (4u << 24);
    const Pair q = slots(pair, parity, round, step, shift);
    __shared__ Delta part[4][32];
    part[i][step] = delta(rows, cols, perm + 4096u * layer, layer == 2u, q, i, TPOW_D4_K_WEIGHT);
    __syncthreads();
    if (i != 0u) return;

    Delta d{};
    #pragma unroll
    for (unsigned j = 0; j < 4; ++j) {
        d.column += part[j][step].column;
        d.boundary += part[j][step].boundary;
    }
    Table t = single(d, step);
    #pragma unroll
    for (unsigned width = 1; width < 32; width *= 2) {
        Table right;
        #pragma unroll
        for (int r = 0; r < 2; ++r) {
            #pragma unroll
            for (int c = 0; c < 2; ++c) {
                right.v[r][c].gain = __shfl_down_sync(full, t.v[r][c].gain, width);
                right.v[r][c].mask = __shfl_down_sync(full, t.v[r][c].mask, width);
            }
        }
        t = join(t, right);
    }
    if (step == 0) {
        const Path pick = close_cycle(t);
        choices[layer * 256u + blockIdx.x] = (uint64_t(pick.gain) << 32) | pick.mask;
    }
}

// One warp per pair. All candidates read the same old layout. After the
// kernel boundary only this warp owns these two cycles, and the winning
// shift maps lanes bijectively to the slots of the second cycle.
__global__ void __launch_bounds__(32)
apply_runs(const uint64_t* __restrict__ choices, uint16_t* __restrict__ perm,
           unsigned parity, unsigned round) {
    constexpr unsigned full = 0xffffffffu;
    constexpr unsigned max_gain = 32u * 4u * 255u * (4u * TPOW_D4_K_WEIGHT + 2u * (11u + 3u));
    static_assert(max_gain < (1u << 27));
    const unsigned lane = threadIdx.x;
    const uint64_t offer = choices[blockIdx.x * 32u + lane];
    const unsigned key = (unsigned(offer >> 32) << 5) | (31u - lane);
    const unsigned shift = 31u - (__reduce_max_sync(full, key) & 31u);
    const unsigned mask = __shfl_sync(full, unsigned(offer), shift);
    if ((mask >> lane) & 1u) {
        const Pair q = slots(blockIdx.x & 7u, parity, round, lane, shift);
        uint16_t* p = perm + 4096u * (blockIdx.x >> 3);
        #pragma unroll
        for (unsigned j = 0; j < 4; ++j) {
            const uint16_t a = p[4u * q.a + j];
            p[4u * q.a + j] = p[4u * q.b + j];
            p[4u * q.b + j] = a;
        }
    }
}
#endif
} // namespace chain_exchange
#undef CHAIN_HD
