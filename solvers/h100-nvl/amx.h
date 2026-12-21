#pragma once

#include <stddef.h>
#include <stdint.h>

// Zero-GPU-cost pure-CPU AVX-512 VNNI + SHA-NI host suffix engine.
// Designed for AMD EPYC 9654 (ranked runner) and Intel Xeon (Lucid),
// with zero GPU kernels, zero PCIe traffic, and zero GPU syncs.

#ifndef TPOW_CPU_TARGET
#define TPOW_CPU_TARGET 198
#endif
#ifndef TPOW_CPU_CEILING
#define TPOW_CPU_CEILING 199
#endif
#ifndef TPOW_CPU_THREADS
#define TPOW_CPU_THREADS 2
#endif
#ifndef TPOW_CPU_CHUNK
#define TPOW_CPU_CHUNK 48
#endif

namespace amx {

constexpr unsigned drain = 1;
constexpr unsigned grain = 1;
constexpr int threads = TPOW_CPU_THREADS;
constexpr int target = TPOW_CPU_TARGET;
constexpr int ceiling = TPOW_CPU_CEILING;
constexpr unsigned chunk_units = TPOW_CPU_CHUNK;  // 6 units = 96 rows = 16 x 6 (fits in 1 MiB L2)

constexpr int width = 4096;
constexpr int max_units = 16384;
constexpr size_t weights = size_t(width) * (64u + 4u * width + 32u);
constexpr size_t biases = 5u * width + 32u;

// Row stride padded by 64 bytes (4160 B = 65 cache lines) to eliminate 4K aliasing
// and L1D set conflicts across the 6 simultaneous rows of the 6x64 microkernel.
constexpr int row_stride = width + 64;

constexpr int in_width(int l) { return l == 0 ? 64 : width; }
constexpr int out_width(int l) { return l == 5 ? 32 : width; }
constexpr int panel_cols(int l) { return l == 5 ? 32 : 64; }
constexpr int num_panels(int l) { return out_width(l) / panel_cols(l); }
constexpr size_t start(int l) {
    return l == 0 ? 0u : size_t(64) * width + size_t(l - 1) * width * width;
}
constexpr size_t bias_start(int l) { return size_t(l) * width; }

// Pure-CPU VNNI-packed model:
// - Weights packed into 64-col panels (32-col for head l=5), K-groups of 4 consecutive
//   int8 bytes per output channel (64 bytes per 16 channels, matching vpdpbusd).
// - Biases pre-folded with -128 * sum_k W_l[j][k] and multiplied by Q_MUL mod 2^32.
//   For layers 0..4, bit 31 is XORed (0x80000000u) so requant outputs u8 = (int8 ^ 0x80)
//   directly with zero runtime XOR cost. Layer 5 outputs unshifted int8 for SHA-256.
struct alignas(64) Model {
    int8_t w[weights];
    uint32_t b[biases];
};

bool supported();
bool init();
void begin(const uint8_t* seed, uint64_t end, uint64_t units);
unsigned completed();
void observe(uint64_t n, uint64_t gpu_progress, unsigned batch, unsigned grid);
unsigned join();
unsigned join_aligned(uint64_t max_suffix, unsigned align_grain, uint64_t max_wait_ns);
// Switch to 1-unit drain claims, let in-flight multi-unit claims finish (bounded by max_wait_ns of
// pure sleep = 0 CPU cores), then join. Wastes ~0 CPU work; call only with a GPU runway > max_wait_ns.
unsigned join_settled(uint64_t max_wait_ns);
void abort();
const uint8_t* suffix(unsigned count);

// Self-contained RAII suffix guard for 5-line drop-in integration into any GPU solver.
struct Tail {
    bool running = false;
    void start(const uint8_t* seed, uint64_t end, uint64_t units) {
        begin(seed, end, units);
        running = true;
    }
    unsigned finish() {
        if (!running) return 0;
        running = false;
        return join();
    }
    unsigned finish_aligned(uint64_t max_suffix, unsigned align_grain, uint64_t max_wait_ns) {
        if (!running) return 0;
        running = false;
        return join_aligned(max_suffix, align_grain, max_wait_ns);
    }
    unsigned finish_settled(uint64_t max_wait_ns) {
        if (!running) return 0;
        running = false;
        return join_settled(max_wait_ns);
    }
    ~Tail() {
        if (running) abort();
    }
};

#ifdef TPOW_VNNI_BENCH
struct BenchStats {
    uint64_t model_ns = 0;
    uint64_t total_ns = 0;
    uint64_t cpu_ns = 0;
    unsigned units = 0;
    bool sha_ni = false;
    bool vnni = false;
    int cpus[4] = {-1, -1, -1, -1};
};
bool bench_run(const uint8_t* seed, uint64_t first_unit, unsigned n_units,
               uint64_t deadline_ns, bool paced, BenchStats* stats, uint8_t* out_digests);
#endif

}  // namespace amx
