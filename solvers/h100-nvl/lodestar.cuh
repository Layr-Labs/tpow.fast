#pragma once
// A vertical pair shares 64 KiB of W and injects 12 KiB of X. One
// endpoint handles X and a short W prefix, the other just the suffix.
// Rotate the two jobs per slot. All 16 inject exactly 38 KiB on refill.
#ifdef __CUDACC__
#define LODE_HD __host__ __device__
#else
#define LODE_HD
#endif
namespace lodestar {
constexpr unsigned xbytes=12*1024, small=26*1024, large=38*1024;
constexpr unsigned second=88*1024; // [X0 W0 W1 X1]
struct Origin {
    unsigned rank, slot;
    LODE_HD constexpr bool horizontal() const { return !((rank^(rank>>1)^slot)&1); }
    LODE_HD constexpr unsigned xpanel() const { return rank>>3; }
    LODE_HD constexpr unsigned xoff() const { return ((rank>>2)&1)*xbytes; }
    LODE_HD constexpr unsigned xdst() const { return xpanel()*second+xoff(); }
    LODE_HD constexpr unsigned woff() const { return horizontal()?0:small; }
    LODE_HD constexpr unsigned wbytes() const { return horizontal()?small:large; }
    LODE_HD constexpr unsigned readers() const { return horizontal()?9:2; }
    LODE_HD constexpr bool reads(unsigned consumer) const {
        return (rank>>1)==(consumer>>1) || (horizontal() && !((rank^consumer)&1));
    }
};
static_assert(small+xbytes==large && small+large==65536);
}
#undef LODE_HD
