#pragma once
#include "schedule.cuh"

struct RelayTile {
    tpow_schedule::Tile tile;
    unsigned layer, in_row, out_row;
    bool publish, expand;
};

// Each 384-row pair has 32 panels plus 32-2N spare panels.
// Products 1 and 3 occupy the upper view. Product 2 uses the lower view.
constexpr unsigned relay_bytes = (14u * 48 + 56 + 3 * 60) * tpow_schedule::kActStride;

template<int M, int N>
#ifdef __CUDACC__
__host__ __device__ __forceinline__
#endif
constexpr unsigned relay_base(unsigned local, unsigned image) {
    const unsigned pair = local >> 1;
    const unsigned high = 1 - (image & 1);
    const unsigned extra = N == 8 ? (pair + high) * 16u :
                           N == 4 ? 224u + high * 24u :
                                    248u + (pair - 15u + high) * 28u;
    return extra * tpow_schedule::kActStride;
}

template<int M, int N>
#ifdef __CUDACC__
__host__ __device__ __forceinline__
#endif
constexpr RelayTile relay_tile(unsigned block, unsigned iter) {
    static_assert((M == 2 && (N == 8 || N == 4)) || (M == 1 && N == 2));
    constexpr unsigned h = N == 2 ? 8 : 4;
    const unsigned segment = iter / (4 * h);
    const unsigned layer = iter / h % 4;
    const unsigned j = iter % h;
    const unsigned cluster = block / (M * N);
    const unsigned r = block % M;
    const unsigned c = block / M % N;
    // Visit both main strips, then return in reverse order at high columns.
    const unsigned strip = N == 8 ? ((j ^ (j >> 1) ^ layer) & 1) : 0;
    const unsigned step = N == 8 ? j >> 1 : j;
    // Start L3 with high columns to leave the live L2 stripe untouched.
    const unsigned pass = layer == 2 ? (16 / N - 1 - step) : step;
    const unsigned local = N == 8 ? 4 * cluster + 2 * strip + r :
                           N == 4 ? 28 + r : 30 + cluster;
    const unsigned row = N == 8 ? 28 * segment + local :
                         N == 4 ? 896 + 2 * segment + r :
                                  960 + 6 * segment + cluster;
    const bool same_w = N == 8 && (j & 1);
    const bool same_x = N == 8 ? j == 2 : j != 0;
    const unsigned phase = N == 8 && layer == 1 ? 24u : 8u;
    const tpow_schedule::Tile tile{row, pass * N + c, phase, step & 1,
                                   !same_w, same_w, same_x, layer == 0};
    const bool publish = layer != 3 && j >= h - 2;
    const bool expand = (layer != 3 && j == h - 1) || (layer != 0 && j == 0);
    return {tile, layer, layer == 0 ? row : local, layer == 3 ? row : local,
            publish, expand};
}
