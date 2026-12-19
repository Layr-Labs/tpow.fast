#pragma once
// Host reference models for the PR 272–283 experiments. They do not
// select any behavior in the CUDA worker.
#include "../schedule.cuh"
#include "../wire_layout.h"

namespace tpow_schedule {
constexpr unsigned kGridUnits = kRows / 16;
constexpr unsigned kRowsPerStep = kRows / kTilesPerBlock;
constexpr unsigned kUnitsPerStep = kRowsPerStep / 16;
constexpr unsigned kStepGroup = 8;
static_assert(kGridUnits == kUnitsPerStep * kTilesPerBlock && kTilesPerBlock % kStepGroup == 0);
static_assert((kStepGroup * kRowsPerStep) % 128 == 0);

// The side pairs finish a strip every eight steps. Clear exactly the
// projection rows that can receive an additive reduction, including padding.
constexpr unsigned padded_units(unsigned valid) {
    constexpr unsigned quantum = kStepGroup * kUnitsPerStep;
    return (valid + quantum - 1) / quantum * quantum;
}

// Four K32 products per commit. The projection always requires two groups.
constexpr int kRegularGroups = 2;
static_assert(kRegularGroups == 1 || kRegularGroups == 2);
template<bool Head>
constexpr int kGroupsPerStage = Head ? 2 : kRegularGroups;

// Either all columns issue one X slice, or alternate the two halves
// of the sender set between the two independent pipeline slots.
template<int M, int N, int Senders = N>
struct Multicast {
    static_assert((Senders == N || 2 * Senders == N) && M*N <= 16);
    static_assert(Senders % 2 == 0 && (2*kXBytes) % Senders == 0);
    static constexpr unsigned bytes = 2*kXBytes / Senders;

    static constexpr bool sends_x(unsigned rank, unsigned slot) {
        return Senders == N || rank / (M * Senders) == slot;
    }
    static constexpr unsigned panel(unsigned rank) {
        return (rank / M % Senders) / (Senders / 2);
    }
    static constexpr unsigned offset(unsigned rank) {
        return rank / M % (Senders / 2) * bytes;
    }
    static constexpr unsigned x_mask(unsigned rank) {
        constexpr unsigned row = ((1u << (M * N)) - 1) / ((1u << M) - 1);
        return row << (rank % M);
    }
    static constexpr bool release_to(unsigned reader, unsigned sender, unsigned slot) {
        return sender < M * N && (reader / M == sender / M ||
               (sends_x(sender, slot) && reader % M == sender % M));
    }
    static constexpr unsigned readers(unsigned sender, unsigned slot) {
        return M + (sends_x(sender, slot) ? N - 1 : 0);
    }
};

} // namespace tpow_schedule

namespace wire {
constexpr unsigned kDistanceTiles = 16;
struct DistanceTile { unsigned row, col; };

// Pair the short row y of the lower triangle with long row 15-y.
constexpr DistanceTile distance_tile(unsigned x, unsigned y) {
    return x <= y ? DistanceTile{y, x}
                  : DistanceTile{kDistanceTiles - 1 - y, kDistanceTiles - x};
}

template<unsigned W,unsigned Rows=256>
constexpr unsigned activation_step(unsigned j) {
    return (j*32/W)*Rows*(W/16)+(j*32%W)/16;
}
} // namespace wire
