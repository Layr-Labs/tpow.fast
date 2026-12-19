#pragma once

// A native octet has six X sources, one per contiguous 64x128 slab.
// Columns 3 and 7 are dedicated W senders. All columns still consume
// both X halves, but only the two vertical W consumers return a credit
// to a W-only source. The producer set is fixed across slot turns,
// including those in which retained W needs no TMA transaction.
namespace caprail {
#ifdef __CUDACC__
#define RAIL_HD __host__ __device__
#else
#define RAIL_HD
#endif
RAIL_HD constexpr bool sends_x(unsigned col) { return col % 4 != 3; }
RAIL_HD constexpr unsigned readers(unsigned rank) { return sends_x(rank / 2) ? 9 : 2; }
RAIL_HD constexpr bool acknowledge(unsigned rank, unsigned dst) {
    return (rank / 2 == dst / 2) || ((rank & 1) == (dst & 1) && sends_x(dst / 2));
}
RAIL_HD constexpr unsigned slab(unsigned col) { return (col & 3) * 8192; }
#undef RAIL_HD

// A slot can be recycled only after the union of the two multicast
// masks has reported. Check the producer and consumer views together.
constexpr bool valid() {
    unsigned covered[2] = {}, credits = 0;
    for (unsigned producer = 0; producer < 16; ++producer) {
        unsigned row = producer & 1, col = producer >> 1;
        unsigned xmask = sends_x(col) ? 0x5555u << row : 0;
        unsigned wmask = 3u << (2 * col);
        unsigned count = 0;
        for (unsigned rank = 0; rank < 16; ++rank) {
            bool uses = ((xmask | wmask) >> rank) & 1u;
            if (uses != acknowledge(rank, producer)) return false;
            count += uses;
        }
        if (count != readers(producer)) return false;
        credits += count;
        if (!xmask) continue;
        unsigned bit = 1u << (3 * (col / 4) + slab(col) / 8192);
        if (slab(col) % 8192 || slab(col) >= 24576 || (covered[row] & bit)) return false;
        covered[row] |= bit;
    }
    return credits == 116 && covered[0] == 63 && covered[1] == 63;
}
static_assert(valid(), "incomplete X panel or inconsistent native release graph");
}
