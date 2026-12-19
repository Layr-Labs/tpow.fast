#pragma once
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
// N is the number of columns in one cluster. The main and middle
// clusters have two rows, the pairs have one. A pair loads its own
// weights while it multicasts the two halves of the activation.
template <u N> struct Group {
    static_assert(N == 2 || N == 4 || N == 8);
    static constexpr u ranks = N == 2 ? 2 : N * 2;
    static constexpr u sources = N == 2 ? 2 : N / 2;
    static constexpr u fragment = xsize / sources;
    static constexpr u releases = sources + (N != 2);
    PANEL_HD static constexpr bool supplies_x(u b) { return N == 2 || ((b ^ (b >> 1)) & 1) == 0; }
    PANEL_HD static constexpr u population(u b) { return supplies_x(b) ? N : 2; }
    PANEL_HD static constexpr u recipients(u b) {
        if constexpr (N == 2) return 3;
        return supplies_x(b) ? ((N == 8 ? 0x5555u : 0x55u) << (b & 1)) : 3u << (b & (ranks - 2));
    }
    PANEL_HD static constexpr u segment(u b) { return N == 2 ? b & 1 : b / 4 % sources; }
    PANEL_HD static constexpr u distributor(u b, u lane) {
        if constexpr (N == 2) return lane & 1;
        const u row = b & 1, col = b / 2 % N;
        return lane == sources ? col * 2 + ((col & 1) ^ 1) : (lane % sources) * 4 + 3 * row;
    }
};

struct Place {
    u strip, column, phase, bank;
    bool keepX, keepW, reload;
};

// The high halves of strips 2 and 3 use two successive column
// groups. On alternate turns a block keeps X or W. Both column
// groups remain in their own bias and W5 banks after their first use.
template <u Slots, bool Head, u N = 8> PANEL_HD constexpr Place place(u b, u i, u steps = 128) {
    static_assert(Slots == 2 || Slots == 3);
    constexpr u avail = 14 - 3 * Slots - u(Head);
    if constexpr (N == 8) {
        if (b < 96) {
            const u y = b / 64;
            return {4 * i + 2 * y + b % 2, b / 2 % 32, (y * 16 - i * avail) & 31, 0, false, bool(i), !i};
        }
    }
    if constexpr (N == 2) {
        // Four pairs finish the last quarter of strip 3. Two
        // additional pairs traverse the supplemental rows eight times.
        if (b < 8) return {4 * i + 3, 24 + b, (24 - i * avail) & 31, 0, false, bool(i), !i};
        const u n = steps / 8, ph = i / n, j = i - ph * n;
        return {4 * steps + ((ph & 1) ? n - 1 - j : j),
                4 * ph + b - 8,
                (0u - ph * Slots - (i - ph) * avail) & 31,
                ph & 1,
                bool(i && !j),
                bool(j),
                !j};
    } else {
        const u pass = (i + 1) / 2, bank = pass & 1;
        return {8 * (i / 2) + (N == 8 ? 2 : 3) + 4 * (b % 2),
                16 + bank * N + b / 2 % N,
                ((N == 8 ? 16u : 24u) - pass * Slots - (i / 2) * avail) & 31,
                bank,
                bool(i & 1),
                i && !(i & 1),
                i < 2};
    }
}
template <u Slots, bool Head, u N = 8> struct Tile {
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
        count = (loadX ? xsize : 16 * Group<N>::sources) + (loadW ? wsize : (N == 2 ? 0 : 16)) + 512 * loadB;
    }
    PANEL_HD constexpr u destW() const { return xsize * Slots + w * wsize; }
    PANEL_HD constexpr u destX() const { return a * xsize; }
};
constexpr u fifth = store - wsize;
PANEL_HD constexpr u w5off(u bank) {
    return fifth + 4096 * bank;
}
PANEL_HD constexpr u part_index(u strip, u wg, u high) {
    return (strip * 6 + 3 * high + wg) * 2048;
}
PANEL_HD constexpr u out_vector(u lane, u piece) {
    return (lane / 32 * 4 + piece) * 32 + lane % 32;
}
PANEL_HD constexpr u xaddr(Place f, u p, u c) {
    return (32 * f.strip + p) * xsize + c * 6144;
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
