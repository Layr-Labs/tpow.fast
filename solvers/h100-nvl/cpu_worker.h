#pragma once

#include <cstdint>
#include "tpow_device.cuh"

namespace tpow_cpu {

struct alignas(64) CpuModel {
    // AMX / AVX-512 VNNI unified B-tile layout:
    // w[nb = 0..N/32-1][kb = 0..K/64-1][half = 0..1][k16 = 0..15][n16 = 0..15][b4 = 0..3]
    int8_t w0[4096 * 64];
    int8_t wh[4][4096 * 4096];
    int8_t w5[32 * 4096];

    // Pre-multiplied biases: b_q[j] = b_raw[j] * Q_MUL (mod 2^32) for AMX / scalar.
    uint32_t b0_q[4096];
    uint32_t bh_q[4][4096];
    uint32_t b5_q[32];

    // Offset-compensated biases for unsigned-A AVX-512 VNNI:
    // b_vq[j] = (b_raw[j] - 128 * sum_k W[j][k]) * Q_MUL (mod 2^32).
    uint32_t b0_vq[4096];
    uint32_t bh_vq[4][4096];
    uint32_t b5_vq[32];
};

using WaitModelFn = bool (*)(void* ctx);

// Initialize persistent CPU co-workers, probe ISA/kernel AMX permissions, and
// run an untimed 10-unit live self-test comparing active path against scalar reference.
// Returns true iff at least AMX or AVX-512 VNNI is available, fast, and passes the self-test.
bool cpu_worker_init(CpuModel* model_buf);

// Reset work-stealing bounds and timers at the start of a timed tpow_run call.
void cpu_worker_reset_run(const tpow::SeedWords& sw,
                          const tpow::DigestMidstate& dmid,
                          uint64_t first_unit,
                          uint64_t n_units,
                          unsigned initial_gpu_claimed);

// Notify worker threads that the async D2H CpuModel copy has been enqueued and
// provide the blocking wait callback to synchronize before stealing units.
void cpu_worker_notify_dma_queued(WaitModelFn wait_fn, void* wait_ctx);

// Atomically claim the next GPU batch [out_offset, out_offset + len).
// Tapers tail batch size in kGrid (12,672) multiples down toward the GPU/CPU rendezvous
// threshold before returning 0 once the GPU frontier meets cpu_tail.
unsigned cpu_worker_claim_gpu_batch(unsigned max_batch_units, uint64_t* out_offset);

// Wait for active CPU workers to finish their in-flight chunk and return the
// contiguous tail digest buffer covering [n_units - count, n_units).
uint64_t cpu_worker_finish_and_get_tail(const uint8_t** out_digests);

// Portable scalar 8-unit block evaluator (used in self-test and host verification).
void eval_block8_scalar(const CpuModel* model,
                        const tpow::PrgMidstate& x_mid,
                        const tpow::DigestMidstate& d_mid,
                        uint64_t unit_base,
                        uint32_t valid_units,
                        uint8_t* out_digests);

} // namespace tpow_cpu
