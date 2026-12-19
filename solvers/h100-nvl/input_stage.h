#pragma once

#include <atomic>
#include <condition_variable>
#include <mutex>
#include <thread>

namespace raw_input {
// There are two device input slots and three host slots. While preparing
// batch b+2, any DMA from host slot (b+2)%3 for b-1 has completed before the
// b-2 digest. The main thread consumed that digest on the prior iteration.
class Stage {
    struct Request {
        uint64_t batch = 0, ctr = 0;
        uint8_t* dst = nullptr;
        unsigned blocks = 0;
    };
    std::mutex lock;
    std::condition_variable wake;
    std::atomic<uint64_t> skipped{0};
    std::atomic<uint64_t> done[3]{{0}, {0}, {0}};
    tpow::PrgMidstate prefix{};
    Request next;
    std::thread worker;

    void run() {
        for (;;) {
            Request task;
            {
                std::unique_lock<std::mutex> guard(lock);
                wake.wait(guard, [&]{ return next.batch || skipped.load() == UINT64_MAX; });
                if (skipped.load() == UINT64_MAX) return;
                task = next;
                next = {};
            }
            // Drop old work without waiting for the whole 50 MiB buffer.
            unsigned q = 0;
            while (q < task.blocks && task.batch > skipped.load(std::memory_order_acquire)) {
                const unsigned n = task.blocks - q < 16384 ? task.blocks - q : 16384;
                fill(prefix, task.ctr + q, task.dst + q * 32, n);
                q += n;
            }
            if (q == task.blocks) done[task.batch % 3].store(task.batch, std::memory_order_release);
        }
    }
public:
    bool start(const tpow::PrgMidstate& mid) {
        prefix = mid;
        try {
            worker = std::thread([this]{run();});
        } catch (...) {
            return false;
        }
        return true;
    }
    void request(uint64_t batch, uint64_t first_unit, uint8_t* dst, unsigned units) {
        {
            std::unique_lock<std::mutex> guard(lock, std::try_to_lock);
            if (!guard.owns_lock()) return; // Let the GPU handle contention.
            // Any superseded pending job has already missed its deadline.
            next = {batch, first_unit * 32, dst, units * 32};
        }
        wake.notify_one();
    }
    bool take(uint64_t batch) {
        if (done[batch % 3].load(std::memory_order_acquire) == batch) return true;
        skipped.store(batch, std::memory_order_release);
        return false;
    }
    ~Stage() {
        if (!worker.joinable()) return;
        {
            std::lock_guard<std::mutex> guard(lock);
            skipped.store(UINT64_MAX, std::memory_order_release);
        }
        wake.notify_one();
        worker.join();
    }
};
}
