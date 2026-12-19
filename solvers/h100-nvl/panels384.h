#pragma once
#include <cstddef>
#include <cstdint>
#ifdef __CUDACC__
#define PANEL_HD __host__ __device__ __forceinline__
#else
#define PANEL_HD inline
#endif
namespace panels384 {
using u = unsigned;
// The two or three X slots share a 224 KiB allocation with a longer
// W ring. Projection reserves its last 16 KiB for two W5 banks.
// Biases and the ready / retired barriers live above that allocation.
constexpr u xsize = 49152, wsize = 16384, store = 224 * 1024;
constexpr u barriers = store + 1024, retired = barriers + 32, bytes = retired + 32;
// Four senders per row supply 12 KiB each. The other block in every
// column sends a 16 KiB W panel to the two blocks in that column.
PANEL_HD constexpr bool supplies_x(u block) {
    return ((block ^ (block >> 1)) & 1) == 0;
}
PANEL_HD constexpr u population(u b) {
    return supplies_x(b) ? 8 : 2;
}
PANEL_HD constexpr u recipients(u b) {
    return supplies_x(b) ? 0x5555u << (b & 1) : 3u << (b & 14);
}
PANEL_HD constexpr u segment(u b) {
    return (b / 4) % 4;
}
PANEL_HD constexpr u distributor(u b, u lane) {
    const u row = b & 1, col = b / 2 % 8;
    return lane == 4 ? col * 2 + ((col & 1) ^ 1) : (lane & 3) * 4 + 3 * row;
}
// Six clusters hold columns fixed and advance by four strips. The
// seventh covers two strips in eight, with two successive column
// groups per strip. Alternate the retained X and W across turns.
struct Place {
    u strip, column, phase, bank;
    bool keepX, keepW, reload;
};
template <u Slots, bool Head> PANEL_HD constexpr Place place(u b, u i) {
    static_assert(Slots == 2 || Slots == 3);
    constexpr u avail = 14 - 3 * Slots - u(Head);
    if (b < 96) {
        const u y = b / 64;
        return {4 * i + 2 * y + b % 2, b / 2 % 32, (y * 16 - i * avail) & 31, 0, false, bool(i), !i};
    }
    const u pass = (i + 1) / 2, bank = pass & 1;
    return {8 * (i / 2) + 2 + 4 * (b % 2),
            16 + bank * 8 + b / 2 % 8,
            (16 - pass * Slots - (i / 2) * avail) & 31,
            bank,
            bool(i & 1),
            i && !(i & 1),
            !i || bool(i & 1)};
}
template <u Slots, bool Head> struct Tile {
    // Every sender contributes to every phase. Retained panels refresh
    // their first 16 bytes so a peer can only retire the slot after
    // the sender observed its previous generation complete.
    static constexpr u avail = 14 - 3 * Slots - u(Head);
    u stamp, t, p, a, w, parity, count;
    bool loadW, loadX, loadB;
    PANEL_HD constexpr Tile(Place f, u i, u k)
        : stamp(i * 32 + k), t(k), p((f.phase + k) & 31), a(stamp % Slots), w(stamp % avail),
          parity(stamp / Slots % 2), count(0), loadW(!(f.keepW && k < avail)),
          loadX(!(f.keepX && k + u(Head) < Slots)), loadB(!k && f.reload) {
        count = (loadX ? xsize : 64) + (loadW ? wsize : 16) + 512 * loadB;
    }
    PANEL_HD constexpr u destW() const { return xsize * Slots + w * wsize; }
    PANEL_HD constexpr u destX() const { return a * xsize; }
};
// The standard W layout interleaves the two halves of each 256-column
// panel. Rotate the 4 KiB page index so a whole half is contiguous.
// The permuted channel order and the SW32 bytes inside each page stay put.
PANEL_HD constexpr u packed_source(u a) {
    return (a & ~32767u) | ((a & 16384u) >> 2) | ((a & 12288u) << 1) | (a & 4095u);
}
constexpr u fifth = store - wsize;
PANEL_HD constexpr u w5off(u bank) {
    return fifth + 4096 * bank;
}
PANEL_HD constexpr size_t part_index(u strip, u wg, u high) {
    return size_t(strip * 6u + 3u * high + wg) * 2048u;
}
PANEL_HD constexpr u out_vector(u lane, u piece) {
    return (lane / 32 * 4 + piece) * 32 + lane % 32;
}
PANEL_HD constexpr bool need5(u b, u i, u t) {
    return t == 0 && (i == 0 || (b >= 96 && i == 1));
}
PANEL_HD constexpr size_t xaddr(Place f, u p, u c) {
    return size_t(32u * f.strip + p) * xsize + c * 6144u;
}
PANEL_HD constexpr u woff(u n, u k) {
    const u v = n % 128 * 32 + k % 32;
    return k / 128 * 4096 * 128 + n / 128 * 16384 + (k / 32 % 4) * 4096 + (v ^ ((v >> 3) & 16u));
}
PANEL_HD constexpr u waddr(Place f, u p, u r = 0, u j = 0) {
    return p * 4096 * 128 + f.column * 16384 + (r * 2 + j) * 4096;
}
} // namespace panels384
#undef PANEL_HD
