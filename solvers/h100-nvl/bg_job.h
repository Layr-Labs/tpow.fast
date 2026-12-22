#pragma once
#include <future>
#include <chrono>
#include <stdint.h>

namespace bg_order {
bool available();
bool pair_search(const uint8_t* dist, uint16_t* out);

// One job per RUN. The futures join on scope exit, including CUDA errors.
struct Job {
    std::future<bool> work[2];
    bool late = false;

    void start(const uint8_t* dist, uint16_t* out) {
        try {
            for (int i = 0; i < 2; ++i)
                work[i] = std::async(std::launch::async, pair_search,
                                     dist + i*2*4096*4096, out + i*2*4096);
        } catch (...) {
            // If either launch failed, finish() will select the GPU fallback.
        }
    }

    bool ready(std::chrono::steady_clock::time_point deadline) {
        for (auto& w : work)
            if (w.valid() && w.wait_until(deadline) != std::future_status::ready)
                return false;
        return true;
    }

    bool finish() {
        bool ok = true;
        for (auto& w : work) {
            try {
                if (!w.valid() || !w.get()) ok = false;
            } catch (...) { ok = false; }
        }
        return ok;
    }
};
}
