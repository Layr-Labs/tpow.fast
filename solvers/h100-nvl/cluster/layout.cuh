#pragma once
#include <stdint.h>
#ifdef __CUDACC__
#define GRID_HD __host__ __device__ __forceinline__
#else
#define GRID_HD inline
#endif
namespace tpow_dsm {
constexpr unsigned slot_bytes = 65536, panel_bytes = 2048;
constexpr unsigned hi = 3 * slot_bytes, mbar = hi + 32768;
constexpr unsigned bias_off = mbar + 128, route_off = bias_off + 1536;
constexpr unsigned smem = route_off + 128;
static_assert(smem <= 232448);
// Four uint32 values per lane. Within the 64-row group the digest
// reader expects consecutive 16-row units, then N8 slices, then lanes.
GRID_HD constexpr unsigned projection_index(unsigned tid, unsigned n8) {
    return ((tid >> 5) * 4 + n8) * 32 + (tid & 31);
}
GRID_HD constexpr unsigned begin(unsigned p) {
    return p == 0 ? 0 : p == 1 ? 384 : 736;
}
GRID_HD constexpr unsigned width(unsigned p) {
    return p == 0 ? 384 : p == 1 ? 352 : 288;
}
GRID_HD constexpr unsigned pass_of(unsigned t) {
    return t < 384 ? 0 : t < 736 ? 1 : 2;
}
// Within each K128 visit the four source quadrants in disjoint
// symmetric pairs. The XOR order gives every rank a local first read.
// In the second order each K32 matching reflects the four columns
// about a different sum, visiting sums 3, 0, 2 and 1. In phase, each
// adjacent pair of columns makes three remote requests per K64.
GRID_HD constexpr unsigned source_column(unsigned c, unsigned tick, bool reflect = false) {
    const unsigned flip = (0u - (tick & 1)) & 3u;
    const unsigned delta = flip ^ ((tick >> 1) & 1u);
    return reflect ? ((3u - delta - c) & 3u) : (c ^ delta);
}
template <unsigned M> GRID_HD constexpr unsigned virtual_rank(unsigned rank) {
    return 4 * (rank % 4) + (rank / 4) % M;
}
GRID_HD constexpr unsigned physical_rank(unsigned row, unsigned c) {
    return row * 4 + c;
}
template <unsigned M> GRID_HD constexpr unsigned destination_mask(unsigned c) {
    return (((1u << (4 * M)) - 1) / 15) << c;
}
GRID_HD constexpr unsigned k32(unsigned dst, unsigned tick, bool reflect = false) {
    return source_column(dst, tick, reflect) * 32 + (tick >> 2);
}
GRID_HD constexpr unsigned turn(unsigned epoch, unsigned physical) {
    return (3 + physical - epoch % 3) % 3;
}
GRID_HD constexpr unsigned member(unsigned x) {
    return (x & 16) + ((x & 2) << 2) + ((x & 12) >> 1) + (x & 1);
}
// A ready SW64 input supplies a 128-row piece to four column peers.
// W0 and b0 have a disjoint sender for each block row. The cluster
// visits strip IDs c, c + step, c + 2*step, so the first phase is
// always zero even when different clusters finish different counts.
template <unsigned M>
struct PrimeTile {
    static_assert(M == 2 || M == 4);
    static constexpr unsigned w_bytes = 65536 / M, b_bytes = 4096 / M, x_bytes = 8192 / 4;
    static constexpr unsigned total = 65536 + 8192 + 4096;
    unsigned w, b, x, phase;
    uint16_t weight_mask, row_mask;
    GRID_HD static constexpr PrimeTile make(unsigned row, unsigned column) {
        const unsigned r = row / 128 % M;
        const unsigned epoch = row / (128 * M) / (M == 4 ? 7 : 1);
        return {r * w_bytes, r * b_bytes, column * x_bytes, epoch & 1u,
                uint16_t(destination_mask<M>(column)), uint16_t(15u << (4 * r))};
    }
};
// In each pass slot zero retires 22 times and slots one and two
// retire 21 times. Resetting at zero waits for the preceding K end.
GRID_HD constexpr unsigned parity(unsigned pass, unsigned epoch, unsigned step) {
    return ((step / 3) ^ ((step % 3) ? (pass + epoch) : 0u)) & 1;
}
// A column of M blocks uses 1, 2 or M senders. An aligned group of
// adjacent ranks shares each request. Column parity spreads the load.
struct Senders {
    unsigned first, count;
    GRID_HD constexpr bool includes(unsigned row) const { return row - first < count; }
    // Number of consecutive fragments this sender contributes to K64.
    GRID_HD constexpr unsigned span() const { return count == 1 ? 4u : count == 2 ? 2u : 1u; }
};
template <unsigned M> GRID_HD constexpr Senders senders(unsigned rank, unsigned requested) {
    static_assert(M == 2 || M == 4);
    const unsigned count = requested > M ? M : requested;
    return {(rank / 4 * count) & (M - 1), count};
}
// Two equal N fragments for each K32 of a stage. The first 24 KiB of
// the free activation bank becomes live at pass one. Its final 16 KiB
// also becomes live at pass two. The middle space and the upper 32 KiB
// hold all twelve transfer fragments without touching earlier outputs.
constexpr unsigned stripe = 2 * panel_bytes;
GRID_HD constexpr unsigned region(unsigned pass, unsigned epoch, unsigned s, unsigned half, bool second) {
    unsigned i = 4 * s + 2 * half + unsigned(second);
    unsigned upper = pass == 0 ? 4 : pass == 1 ? 5 : 7;
    unsigned n = width(pass) * 16;
    return i < upper ? hi + i * n : turn(epoch, 2) * slot_bytes + (pass ? 24576u : 0u) + (i - upper) * n;
}
// Store K32 steps contiguously within an output pass. Each half
// starts on a 256-byte boundary, where the 32-byte swizzle restarts.
GRID_HD constexpr unsigned waddr(unsigned t, unsigned tick, unsigned j) {
    unsigned group = t / 1024, within = t % 1024, pass = pass_of(within);
    unsigned x = (within - begin(pass)) * 32 + j;
    return (group * 1024 + begin(pass)) * 4096 + tick * width(pass) * 32 + (x ^ ((x >> 3) & 16));
}
} // namespace tpow_dsm
#undef GRID_HD
