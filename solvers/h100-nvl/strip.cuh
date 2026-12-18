#pragma once
#include "schedule.cuh"
#ifdef __CUDACC__
#define STRIP_HD __host__ __device__ __forceinline__
#else
#define STRIP_HD inline
#endif
namespace tpow_schedule {
// Each of 16 CTAs keeps four 24 KiB activation panels. The two
// rows of eight run independent cyclic permutations at each K step.
struct Strip {
    static constexpr unsigned x_bytes = kXBytes;          // 24 KiB
    static constexpr unsigned w_bytes = kWBytes;          // 32 KiB
    static constexpr unsigned buffer = 2 * kPanelBytes;    // 112 KiB
    static constexpr unsigned projection = buffer + 4 * x_bytes;
    static constexpr unsigned total = projection + 8192;
    static constexpr unsigned length = 2 * kTilesPerBlock;
    static constexpr unsigned senders = 8, contributors = 9;
    unsigned b, rank, r, c, initial;
    STRIP_HD static constexpr Strip make(unsigned block) {
        return {block, block & 15, block & 1, (block >> 1) & 7, block & 16};
    }
    STRIP_HD constexpr unsigned row(unsigned it) const {
        return (b >> 4) * 2 + r + (it >> 2) * 14;
    }
    STRIP_HD constexpr unsigned col(unsigned it) const {
        return c + ((it & 1) * 8 ^ (initial >> 1));
    }
    STRIP_HD constexpr bool second(unsigned it) const { return (it & 2) != 0; }
    STRIP_HD constexpr unsigned panel(unsigned it, unsigned t) const {
        unsigned shift = second(it) ? 2 * c : 0;
        return (initial ^ (t & 17u)) | ((t + shift) & 14u);
    }
    STRIP_HD constexpr unsigned target(unsigned t) const {
        return r + 2 * ((c - (t >> 1)) & 7u);
    }
    STRIP_HD constexpr unsigned source(unsigned t) const {
        return r + 2 * ((c + (t >> 1)) & 7u);
    }
    STRIP_HD constexpr unsigned local_base(unsigned it) const {
        return buffer + (it & 1u) * 2 * kXBytes;
    }
    STRIP_HD constexpr unsigned local_panel(unsigned t) const {
        return buffer + ((t & 1u) + ((t >> 3) & 2u)) * kXBytes;
    }
    STRIP_HD constexpr bool local(unsigned it, unsigned t) const {
        return second(it) && (t & 14u) == 0;
    }
    STRIP_HD constexpr unsigned operand_x(unsigned it, unsigned t) const {
        return local(it, t) ? local_panel(t) : (t & 1u) * kPanelBytes;
    }
    STRIP_HD constexpr unsigned operand_w(unsigned t) const {
        return (t & 1u) * kPanelBytes + kXBytes;
    }
    STRIP_HD constexpr unsigned global_w(unsigned it, unsigned t) const {
        return ((unsigned(second(it)) * 32u + panel(it, t)) * 4096u + col(it) * 256u) * 128u +
               r * (kWBytes / 2);
    }
    STRIP_HD constexpr unsigned global_x(unsigned it, unsigned t) const {
        return act_offset_tile(panel(it, t), row(it)) + c * (kXBytes / 8);
    }
    STRIP_HD constexpr unsigned expected(unsigned it, unsigned t) const {
        return (local(it, t) ? 0u : unsigned(kXBytes)) + kWBytes + (t == 2 ? kBiasBytes : 0u);
    }
};
}
#undef STRIP_HD
