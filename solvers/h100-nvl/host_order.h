#pragma once
// Channel ordering on the two CPU workers while the GPU computes the opening bundle.
//
// The GPU still builds the 4096x4096 distance tables. The host searches them for an order, using the
// weights and the chain layout of par32_qb8_pot_persistent_kernel, and the solver adopts the result
// between two bundles. An order only decides which physical slot a channel occupies. It can change
// power and speed but not a digest, as long as every table that uses it is rebuilt at the same point.
#include <stdint.h>

#ifndef TPOW_HOST_ORDER_BEAM
#define TPOW_HOST_ORDER_BEAM 8          // 1..16. As wide as the GPU search; wider costs time and gains almost nothing.
#endif

namespace horder {

constexpr int kRows = 4096;
constexpr int kTables = 5;              // 0..3: rows of W1..W4 (P1..P4), 4: rows of W0 (P0)
constexpr unsigned kAll = (1u << kTables) - 1u;

bool supported();                       // AVX-512F and AVX-512BW, enabled by the operating system
uint64_t now_ns();                      // CLOCK_MONOTONIC

// Main thread. arm() starts a job over five tables of kRows * kRows bytes, none of them readable yet;
// no worker may still be inside work(). After narrow_ns the search drops to a beam of 2 to finish soon.
void arm(const uint8_t* tables, uint64_t narrow_ns);
void table_ready(int table);
unsigned wait(uint64_t until_ns);       // sleeps until all tables are settled or until_ns; returns a mask of finished ones
uint64_t settled_ns();                  // when the last table was settled, 0 before that
const uint16_t* order(int table);       // valid once wait() has returned the table's bit
void cancel();                          // makes work() and wait() return soon

// Both suffix workers, before they pack the CPU model. Sleeps while the next table is in transit.
void work(int worker);

bool is_permutation(const uint16_t* order);

// One table on one thread. The job uses it; the tests call it directly.
struct Weights {
    int w01, w12, w23;                  // neighbours inside a group of four
    int rotate, same;                   // next group of the chain, member p to p+1 and p to p
    int near_cut, near_free, near_shift, near_gain;     // penalty for using rows with many close partners early
};
extern const Weights kHidden, kInput;
struct Scratch;
bool search(const uint8_t* dist, const Weights& w, int beam, uint16_t* order, Scratch& scratch, uint64_t narrow_ns);

}  // namespace horder
