#pragma once

// One cluster owns all sixteen columns of each of its rows. Two passes
// publish SW32 panels to scratch. Two publish the register-A layout locally.
constexpr unsigned kHalfSmem = 225 * 1024 + 128;
constexpr unsigned kHalfView = 30 * 8 * 49152;
constexpr unsigned kHalfReady = 225 * 1024;

__device__ __forceinline__ unsigned halfstrip_xoff(unsigned w, unsigned r, unsigned j, unsigned n) {
    return 6144 * j + 512 * w + 16 * ((4 * r + n) ^ ((r >> 1) & 1) ^ ((j & 1) << 1));
}

#include "halfstrip_embed.cuh"
#include "halfstrip_head.cuh"

template<size_t... I>
__device__ __forceinline__ void halfstrip_rs(uint4 a, uint64_t b, uint32_t* c, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_RS_TN_SATURATE::fma(a.x, a.y, a.z, a.w, b, c[I]..., ScaleOut::One);
#else
    MMA_64x256x32_S32S8S8_RS_TN::fma(a.x, a.y, a.z, a.w, b, c[I]..., ScaleOut::One);
#endif
#endif
}

__device__ __forceinline__ void halfstrip_publish() {
    asm volatile("fence.proxy.async.global; fence.proxy.async.shared::cta;"
                 "barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// The next allocation can be written by TMA after remote register reads.
// This also orders terminal empty arrivals for peers with no fresh X copy.
__device__ __forceinline__ void halfstrip_retire() {
    asm volatile("fence.proxy.async.shared::cluster;"
                 "barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

template<int M, bool Narrow>
__device__ __forceinline__ void halfstrip_sweep(
    uint32_t* c, const int8_t* x, const int8_t* w, const uint32_t* bias,
    const uint2* w5p, unsigned line, unsigned base, unsigned step, unsigned elected) {
    constexpr unsigned width = Narrow ? 1 : 2;
    constexpr unsigned stages = 4 / width;
    constexpr unsigned bytes = 16384 * width / M;
    const unsigned rank = blockIdx.x % (M * 4), row = rank % M, col = rank / M;
    const unsigned tid = threadIdx.x, wg = tid / 128;
    const unsigned ready = base + kHalfReady, empty = ready + 16;
    const unsigned rel = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * 4)) : empty;
    const unsigned pass = step & 3, layer = (step >> 2) & 3;
    const bool head = layer == 3, late = !head && pass == 3;
    const unsigned old = (layer & 1) ? 96 : 48;
    const unsigned index = 16 * layer + 4 * (pass ^ (pass >> 1)) + col;
    const unsigned begin = !Narrow && late ? 8 : 0;
    auto wslot = [&](unsigned s) {
        if constexpr (Narrow) return 192 + 16 * s;
        return s ? 192 : (late ? 0 : 144 - old);
    };
    // All passes and both halves of the tight pass span multiples of eight
    // stages. Only the first two issues of the entire kernel have no prior use.
    auto issue = [&](unsigned t) {
        if (tid >= 32 || !elected || t >= 32) return;
        const unsigned s = t & 1, i = t / stages, bar = ready + s * 8;
        if (step || t >= 2) wait_empty(empty + 8 * ((t + 2) & 3), ((t + 6) >> 2) & 1);
        const bool send = (t % stages == 0) && (pass == 0 || i >= 2);
        const bool start = t == 0;
        const unsigned count = 16384 * width + (send ? 24576 : 0) + (start ? (head ? 9216 : 1024) : 0);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(count) : "memory");
        if (start) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], 1024, [%2];" :: "r"(base + 224 * 1024),
                         "l"(bias + index * 256), "r"(bar) : "memory");
            if (head)
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 8192, [%2];" :: "r"(base + 80 * 1024),
                             "l"(w5p + (index & 15) * 1024), "r"(bar) : "memory");
        }
        if (send) {
            const unsigned packet = (line * 16 + (i ^ ((pass & 1) ? 14 : 0))) * 24576;
            constexpr unsigned mask = ((1u << (4 * M)) - 1) / ((1u << M) - 1);
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                         "[%0], [%1], 6144, [%2], %3;"
                         :: "r"(base + 144 * 1024 + (i & 1) * 24576 + 6144 * col),
                            "l"(x + packet + 6144 * col), "r"(bar), "h"(uint16_t(mask << row)) : "memory");
        }
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                     "[%0], [%1], %2, [%3], %4;"
                     :: "r"(base + wslot(s) * 1024 + row * bytes),
                        "l"(w + index * 1048576 + t * (bytes * M) + row * bytes),
                        "r"(bytes), "r"(bar), "h"(uint16_t(((1u << M) - 1) << (M * col))) : "memory");
    };
    issue(begin * stages);
    #pragma unroll 1
    for (unsigned i = begin; i < 32 / stages; ++i) {
        const unsigned owner = row + M * ((col + i) & 3);
        #pragma unroll
        for (unsigned h = 0; h < stages; ++h) {
            const unsigned t = stages * i + h, s = h & 1;
            uint4 frag[width];
            #pragma unroll
            for (unsigned j = 0; j < width; ++j) {
                const unsigned off = halfstrip_xoff(tid / 32, (tid / 4) % 8, ((i >> 2) & 1) * 4 + width * h + j, tid % 4);
                unsigned f = map_peer(base + (i >> 3) * old * 1024 + off, owner);
                uint4& a = frag[j];
                asm volatile("ld.shared::cluster.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(a.x), "=r"(a.y), "=r"(a.z), "=r"(a.w) : "r"(f) : "memory");
            }
            issue(t + 1);
            wait_stage(ready + s * 8, (t >> 1) & 1);
            constexpr uint64_t high = wire::descriptor_high<32>();
            const unsigned low = (base >> 4) + 65536;
            const unsigned ax = low + (144 + 24 * (i & 1)) * 64 + 128 * wg;
            const unsigned bw = low + wslot(s) * 64;
            #pragma unroll
            for (int z=0;z<128;++z) cute::warpgroup_fence_operand(c[z]);
            cute::warpgroup_arrive();
            #pragma unroll
            for (unsigned j = 0; j < width; ++j)
                mma(high | (ax + 384 * (width * h + j)), high | (bw + 512 * j),
                    c, true, std::make_index_sequence<128>{});
            #pragma unroll
            for (unsigned j = 0; j < width; ++j)
                halfstrip_rs(frag[j], high | (bw + 512 * (j + width)), c, std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& a : frag)
                asm volatile("" :: "r"(a.x), "r"(a.y), "r"(a.z), "r"(a.w) : "memory");
            #pragma unroll
            for (int z=0;z<128;++z) cute::warpgroup_fence_operand(c[z]);
            if (t == 31) halfstrip_retire();
            release_stage<M, 4>(rel + 8 * (t & 2), s);
        }
    }
}

// Scratch uses SW32. Local planes put both output rows of each lane
// next to each other so one 16-byte load supplies a register-A fragment.
__device__ __forceinline__ void halfstrip_output(
    uint32_t* c, const uint32_t* bias, unsigned base, int8_t* y, unsigned step) {
    const unsigned tid = threadIdx.x, wr = tid / 32, l = tid % 4, r = tid % 32 / 4;
    const unsigned pass = step & 3;
    const unsigned output = base + (pass == 3 ? 0 : ((step & 4) ? 48 : 96) * 1024);
    const uint2* pair = reinterpret_cast<const uint2*>(bias);
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        unsigned k = g * 2 + l / 2;
        uint32_t z[2][4];
        #pragma unroll
        for (int n = 0; n < 4; ++n) {
            const uint2 b0 = pair[32 * g + 8 * n + l], b1 = pair[32 * g + 8 * n + 4 + l];
            #pragma unroll
            for (int a = 0; a < 2; ++a) {
                auto v = c + 32 * g + 8 * n + 2 * a;
                z[a][n] = pack_top(v[0] * tpow::Q_MUL + b0.x, v[1] * tpow::Q_MUL + b0.y,
                                   v[4] * tpow::Q_MUL + b1.x, v[5] * tpow::Q_MUL + b1.y);
            }
        }
        if (pass >= 2) {
            #pragma unroll
            for (int n = 0; n < 4; ++n)
                asm volatile("st.shared.v2.u32 [%0], {%1,%2};"
                             :: "r"(output + halfstrip_xoff(wr, r, k, n) + 8 * (l % 2)),
                                "r"(z[0][n]), "r"(z[1][n]) : "memory");
        } else {
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned a = k * 6144 + (16 * wr + r + i * 8) * 32 + (l % 2) * 16;
                asm volatile("st.global.wb.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(y + (a ^ ((a >> 3) & 16))),
                                "r"(z[i][0]), "r"(z[i][1]), "r"(z[i][2]), "r"(z[i][3]) : "memory");
            }
        }
    }
}

template<int M>
__global__ void __launch_bounds__(384) __cluster_dims__(M * 4, 1, 1)
halfstrip(const int8_t* raw, const int8_t* w0, const uint32_t* b0, int8_t* scratch,
          const int8_t* weights, const uint32_t* bias, const uint2* w5p, uint32_t* part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage), tid = threadIdx.x;
    const unsigned ready = base + kHalfReady, empty = ready + 16;
    const unsigned line = (M == 4 ? (blockIdx.x / 16) * 4 : 28) + blockIdx.x % M;
    const unsigned col = blockIdx.x / M % 4;
    if (!tid) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            if (i < 2) asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + 8 * i));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + 8 * i), "r"(M + 3));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;"
                 "barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    unsigned elected;
    asm volatile("{.reg .pred p; elect.sync _|p,0xffffffff; selp.b32 %0, 1, 0, p;}" : "=r"(elected));
    const auto tile_bias = reinterpret_cast<const uint32_t*>(storage + 224 * 1024);
    #pragma unroll 1
    for (unsigned step = 0; step < 512; ++step) {
        const unsigned tile_row = (step >> 4) * 30 + line;
        if (!(step & 15)) {
            halfstrip_embed(raw, w0, b0, scratch, tile_row, line, col, base);
            halfstrip_publish();
        }
        const unsigned layer = (step >> 2) & 3;
        const int8_t* x = scratch + (layer & 1) * kHalfView;
        uint32_t c[128];
        #pragma unroll
        for (auto& z : c) z = kOffset;
        if (layer != 3 && (step & 3) == 3)
            halfstrip_sweep<M, true>(c, x, weights, bias, w5p, line, base, step, elected);
        halfstrip_sweep<M, false>(c, x, weights, bias, w5p, line, base, step, elected);
        if (layer == 3) {
            halfstrip_head(c, tile_bias, tile_row, part, base);
        } else {
            auto y = scratch + ((layer + 1) & 1) * kHalfView + (line * 8 + 4 * (step & 1) + col) * 49152;
            halfstrip_output(c, tile_bias, base, y, step);
        }
        halfstrip_publish();
    }
    // The same three leaders now wait for the outstanding global reductions.
    if ((tid & 127) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
