#pragma once
#include "strip.cuh"

#ifdef __CUDACC__
#define WAVE_HD __host__ __device__ __forceinline__
#else
#define WAVE_HD inline
#endif

namespace tpow_schedule {

// Each of three pipeline slots holds one 192 x 64 activation and one
// 256 x 64 weight panel. At the global input, a warpgroup occupies
// alternate 4 KiB planes of the enclosing K128 strip. Divide the three
// selected planes into 2 + 2 + 4 chunks so that no copy straddles a gap.
struct Panel64 {
    static constexpr unsigned x = kXBytes / 2;
    static constexpr unsigned w = kWBytes / 2;
    static constexpr unsigned stage = x + w;
    WAVE_HD static constexpr unsigned partial(unsigned c) {
        return c < 4 ? c * 2048 : (c + 4) * 1024;
    }
    WAVE_HD static constexpr unsigned extent(unsigned c) { return c < 4 ? 2048 : 1024; }
};

// Each layer visits the same rows twice to form the two 2048-column halves.
// In KiB the layout is
//   [0,84) pipeline, [84,96) common first panel, [96,132) and [132,168)
//   alternating low halves, [168,216) high half, [216,224) projection.
// On an even iteration, hold the new common panel in eight registers per
// lane. On the odd iteration every reader acknowledges the old image before
// the common panel and the high half can change.
template<unsigned D>
struct Wave {
    static_assert(D >= 2 && D <= 4);
    static constexpr unsigned length = D * kTilesPerBlock;
    static constexpr unsigned anchor = 3 * Panel64::stage;
    static constexpr unsigned upper = anchor + 7 * Panel64::x;
    static constexpr unsigned projection = upper + 4 * Panel64::x;
    static constexpr unsigned bias = 2 * kStageBytes + 80;
    static_assert(projection + 8192 + 3 * 24 <= bias);
    static constexpr unsigned head = bias + 2 * kBiasBytes;
    static constexpr unsigned finished = head + 8;
    static_assert(projection + 8192 == 2 * kStageBytes);
    WAVE_HD static constexpr unsigned layer(unsigned it) { return it / 2 % D; }
    WAVE_HD static constexpr unsigned row(Strip p, unsigned it) { return p.row(it / (2 * D) * 4); }
    WAVE_HD static constexpr bool last(unsigned it) { return layer(it) == D - 1; }
    WAVE_HD static constexpr unsigned slot(unsigned it, unsigned t) { return (it * 64 + t) % 3; }
    WAVE_HD static constexpr unsigned phase(unsigned it, unsigned t) { return ((it * 64 + t) / 3) & 1; }
    WAVE_HD static constexpr unsigned first(unsigned it) { return anchor + ((it >> 1) & 1) * 3 * Panel64::x; }
    WAVE_HD static constexpr unsigned cached(unsigned it, unsigned t) {
        const unsigned section = t & 3;
        const unsigned region = (t & 32) ? upper : section ? first(it ^ 2) : anchor;
        return region + section * Panel64::x;
    }
    WAVE_HD static constexpr unsigned panel(Strip p, unsigned it, unsigned t) {
        return p.panel(layer(it) ? 2 : 0, t / 2);
    }
    WAVE_HD static constexpr unsigned ext_x(Strip p, unsigned it, unsigned t) {
        const unsigned loc = Panel64::partial(p.c);
        return act_offset_tile(panel(p, it, t), row(p, it)) + loc + (loc / 4096 + (t & 1)) * 4096;
    }
    WAVE_HD static constexpr unsigned ext_w(Strip p, unsigned it, unsigned t) {
        return ((layer(it) * 32 + panel(p, it, t)) * 4096 + p.col(it) * 256) * 128+
                (t & 1) * Panel64::w + p.r * Panel64::w / 2;
    }
    WAVE_HD static constexpr bool local(unsigned it, unsigned t) {
        return layer(it) != 0 && ((t & 28u) == 0);
    }
    WAVE_HD static constexpr unsigned bytes(unsigned it, unsigned t) {
        return Panel64::w + (local(it, t) ? 0 : Panel64::x) + (t == 4 ? kBiasBytes : 0);
    }
    WAVE_HD static constexpr unsigned aaddr(unsigned it, unsigned t) {
        return local(it, t) ? cached(it, t) : slot(it, t) * Panel64::stage;
    }
};
static_assert(Wave<3>::finished + 8 == 2 * kStageBytes + 2144);

// The embedding reuses the same three slots and barrier offsets. Two
// W0 panels plus their biases stay resident across all 64 row groups.
// The raw input borrows the X area of the first slot of each new row.
struct Stem {
    using Pipe = Wave<3>;
    static constexpr unsigned primary = 3 * Panel64::stage;
    static constexpr unsigned weights = primary + 8 * Panel64::x;
    static constexpr unsigned biases = weights + 2 * 16384;
    static constexpr unsigned steps = kTilesPerBlock;
    Strip p;
    WAVE_HD static constexpr Stem make(unsigned block) { return {Strip::make(block)}; }
    WAVE_HD constexpr unsigned row(unsigned it) const { return p.row(it * 2); }
    WAVE_HD constexpr unsigned col(unsigned it) const { return p.col(it ^ ((it >> 1) & 1)); }
    WAVE_HD static constexpr unsigned tick(unsigned it, unsigned t) {
        // With three slots, steps 61..63 stay in place as 0..2.
        if (!(it & 1)) return t;
        return t < 3 ? t + 61 : t >= 61 ? t - 61 : t;
    }
    WAVE_HD static constexpr bool local(unsigned it, unsigned t) { return (tick(it, t) & 28u) == 0; }
    WAVE_HD constexpr unsigned panel(unsigned it, unsigned t) const {
        return p.panel(2, tick(it, t) / 2);
    }
    WAVE_HD constexpr unsigned waddr(unsigned it, unsigned t) const {
        return (panel(it, t) * 4096 + col(it) * 256) * 128 + (tick(it, t) & 1) * Panel64::w + p.r * 8192;
    }
    WAVE_HD static constexpr unsigned cached(unsigned it, unsigned t) {
        const unsigned u = tick(it, t);
        return primary + ((u & 3) + ((u & 32) >> 3)) * Panel64::x;
    }
    WAVE_HD static constexpr unsigned raw(unsigned it) { return Pipe::slot(it, 0) * Panel64::stage; }
    WAVE_HD static constexpr unsigned aaddr(unsigned it, unsigned t) {
        return local(it, t) ? cached(it, t) : Pipe::slot(it, t) * Panel64::stage;
    }
    WAVE_HD static constexpr bool load_x(unsigned it, unsigned t) {
        return !local(it, t) && (!(it & 1) || t >= 3);
    }
    WAVE_HD static constexpr bool load_w(unsigned it, unsigned t) {
        return !it || (it & 1) || t >= 3;
    }
    WAVE_HD static constexpr unsigned bytes(unsigned it, unsigned t) {
        return (load_w(it, t) ? Panel64::w : 0) + (load_x(it, t) ? Panel64::x : 0) + (t == 4 ? kBiasBytes : 0);
    }
};
static_assert(Stem::biases + 2048 <= 2 * kStageBytes);

} // namespace tpow_schedule
#undef WAVE_HD
