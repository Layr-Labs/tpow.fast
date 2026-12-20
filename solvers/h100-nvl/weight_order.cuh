#pragma once
#include <cstdint>

// All labels are relative to one block of the current output layer.
// Distances here decide a physical ordering only.
namespace weight_order {
#ifdef __CUDACC__
#define ORDER_HD __host__ __device__ __forceinline__
#define ORDER_UNROLL _Pragma("unroll")
#else
#define ORDER_HD inline
#define ORDER_UNROLL
#endif

struct alignas(8) Quad {
    uint16_t x[4];
};
constexpr unsigned none = ~0u;

ORDER_HD unsigned lane(unsigned o, unsigned k) {
    return (o + ((o & 4u) ? 4u - k : k)) & 3u;
}

ORDER_HD Quad turn(Quad t, unsigned o) {
    // Reflect around index zero and then rotate. Orders with a
    // reflection use a reversed rotation relative to the input.
    if (o & 4u) {
        const uint16_t tmp = t.x[1]; t.x[1] = t.x[3]; t.x[3] = tmp;
        o = (4u - (o & 3u)) & 3u;
    }
    if (o & 2u) t = Quad{{t.x[2],t.x[3],t.x[0],t.x[1]}};
    if (o & 1u) t = Quad{{t.x[1],t.x[2],t.x[3],t.x[0]}};
    return t;
}

ORDER_HD uint8_t distance(int a, int b, int common) {
    const int d = a + b - 2 * common;
    return uint8_t(d <= 15744 ? 0 : d >= 16764 ? 255 : (d - 15744) / 4);
}

struct Options { unsigned value[8]; };
template<unsigned G>
ORDER_HD Options prices(const uint8_t* d, Quad t) {
    unsigned edges[4];
    ORDER_UNROLL
    for (unsigned j = 0; j < 4; ++j)
        edges[j] = d[unsigned(t.x[j]) * G + t.x[(j + 1) & 3]];
    Options out;
    unsigned least = none;
    ORDER_UNROLL
    for (unsigned r = 0; r < 8; ++r) {
        const unsigned u = (r - (r >> 2)) & 3u;
        const unsigned v = (u + ((r & 4u) ? 3u : 1u)) & 3u;
        const unsigned p = 32u * edges[u] + 23u * edges[v] + 30u * edges[u ^ 2u];
        out.value[r] = p;
        least = p < least ? p : least;
    }
    ORDER_UNROLL
    for (unsigned r = 0; r < 8; ++r) out.value[r] -= least;
    return out;
}

template<unsigned G>
ORDER_HD Options parallel_cost(const uint8_t* d, Quad from, Quad to) {
    // All eight orientations share the same 16 distances.
    unsigned m[4][4];
    ORDER_UNROLL
    for (int j = 0; j < 4; ++j) {
        const uint8_t* row = d + unsigned(from.x[j]) * G;
        ORDER_UNROLL
        for (int k = 0; k < 4; ++k) m[j][k] = row[to.x[k]];
    }
    Options out;
    ORDER_UNROLL
    for (unsigned r = 0; r < 8; ++r) {
        unsigned sum = 0;
        ORDER_UNROLL
        for (unsigned j = 0; j < 4; ++j) sum += m[j][lane(r, j)];
        out.value[r] = sum;
    }
    return out;
}

template<unsigned G>
ORDER_HD unsigned choice(const uint8_t* d, Quad prev, Quad first, Quad t,
                         const Options& extra, unsigned q, unsigned pos) {
    if (pos < 2) {
        unsigned label = none;
        ORDER_UNROLL
        for (unsigned r = 0; r < 8; ++r)
            if (extra.value[r] == 0u && r < label) label = r;
        return (q << 3) | label;
    }
    const Options p = parallel_cost<G>(d, prev, t);
    Options f{};
    if (pos >= 62) f = parallel_cost<G>(d, first, t);
    unsigned best = none;
    ORDER_UNROLL
    for (unsigned r = 0; r < 8; ++r) {
        // An incoming edge uses the successor of this candidate
        // lane. The closing edge goes out, so offset the other way.
        const unsigned step = (r & 4u) ? 3u : 1u;
        const unsigned forward = (r & 4u) | ((r + step) & 3u);
        const unsigned backward = (r & 4u) | ((r - step) & 3u);
        unsigned score = extra.value[r] + 30u * p.value[forward] + 7u * p.value[r];
        if (pos >= 62) score += 30u * f.value[backward] + 7u * f.value[r];
        const unsigned key = (score << 13) | (q << 3) | r;
        best = key < best ? key : best;
    }
    return best;
}
#undef ORDER_UNROLL
#undef ORDER_HD
} // namespace weight_order
