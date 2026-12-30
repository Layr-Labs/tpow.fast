#pragma once
// fasthash.cuh: the two hash kernels of the set-up and of the end of a trial, written for the issue rates of the card.
// They give the same bytes as prg_fill_w14_popc_kernel and head_digest_graph_kernel; only the order of the work differs.
//  - every thread hashes, so 8 or more warps a scheduler hide the latency of the round chain and of the reads;
//  - a digest reads its message in eight steps straight from global memory, one step ahead, without shared memory or barriers.
#include <cuda_runtime.h>
#include <cstdint>
#include "tpow_device.cuh"
#include "schedule.cuh"
namespace tpow_hash {
// Shifts, logic and three-input sums share one pipe of two warps a clock; multiply-adds have another one. A round of SHA-256 is nearly all
// shifts and logic, so the sums, and as many shifts as it takes to balance both pipes, are written as multiply-adds. The factors are kernel
// arguments: a constant 1 or power of two would be turned back into a sum or a shift.
#ifndef TPOW_FH_ROLL
#define TPOW_FH_ROLL 1    // 1: rounds 16..63 are a loop of 16, so that the code of the loop is small; 0: straight code
#endif
#ifndef TPOW_FH_LEAN
#define TPOW_FH_LEAN 0    // digest: 1: every step reads just its own 16 words; 0: a step ahead, with 32 registers for the words in between
#endif
#ifndef TPOW_FH_THREADS
#define TPOW_FH_THREADS 64 // threads a block of the digest; nothing is shared in a block, so small blocks only spread a short digest over more SMs
#endif
// M: 0: as the compiler likes; 1: sums as multiply-adds; 2: also the plain shifts of the schedule; 3: also the rotations of s0; 4: also those of every other s1;
// 5, 6: as 2, but three or two sums of a round are three-input sums on the shift pipe: fewer instructions, less balance
#ifndef TPOW_FH_MAD_DIG
#define TPOW_FH_MAD_DIG 2
#endif
#ifndef TPOW_FH_MAD_PRG
#define TPOW_FH_MAD_PRG 1
#endif
// The round constants travel with them: a constant of the module would move those that the pipe kernels read, and with them their code.
struct FhC { uint32_t one, m29, m22, m25, m14, m15, m13, k[64]; };
constexpr FhC kFh = {1u, 1u << 29, 1u << 22, 1u << 25, 1u << 14, 1u << 15, 1u << 13, TPOW_SHA256_K};
__device__ __forceinline__ uint32_t fh_add(uint32_t a, uint32_t b, const FhC& k) { uint32_t r; asm("mad.lo.u32 %0, %1, %2, %3;" : "=r"(r) : "r"(a), "r"(k.one), "r"(b)); return r; }
__device__ __forceinline__ uint64_t fh_wide(uint32_t a, uint32_t m) { uint64_t r; asm("mul.wide.u32 %0, %1, %2;" : "=l"(r) : "r"(a), "r"(m)); return r; }
__device__ __forceinline__ uint32_t fh_rot(uint32_t x, uint32_t n) { return __funnelshift_r(x, x, n); }
template<int T> __device__ __forceinline__ uint32_t fh_lop(uint32_t a, uint32_t b, uint32_t c) { uint32_t r; asm("lop3.b32 %0, %1, %2, %3, %4;" : "=r"(r) : "r"(a), "r"(b), "r"(c), "n"(T)); return r; }
__device__ __forceinline__ uint32_t fh_S1(uint32_t e) { return fh_lop<0x96>(fh_rot(e, 6), fh_rot(e, 11), fh_rot(e, 25)); }
__device__ __forceinline__ uint32_t fh_S0(uint32_t a) { return fh_lop<0x96>(fh_rot(a, 2), fh_rot(a, 13), fh_rot(a, 22)); }
// x rotated by two amounts and shifted by a third: the halves of x * 2^(32 - n) are x >> n and x << (32 - n).
__device__ __forceinline__ uint32_t fh_three(uint32_t x, uint32_t ma, uint32_t mb, uint32_t mc) {
    const uint64_t p = fh_wide(x, ma), q = fh_wide(x, mb), r = fh_wide(x, mc);
    return fh_lop<0x96>(fh_lop<0x96>(uint32_t(p), uint32_t(p >> 32), uint32_t(q)), uint32_t(q >> 32), uint32_t(r >> 32));
}
template<int M> __device__ __forceinline__ uint32_t fh_s0(uint32_t x, const FhC& k) {
    if constexpr (M == 3 || M == 4) return fh_three(x, k.m25, k.m14, k.m29);
    else if constexpr (M >= 2) return fh_lop<0x96>(fh_rot(x, 7), fh_rot(x, 18), uint32_t(fh_wide(x, k.m29) >> 32));
    else return fh_lop<0x96>(fh_rot(x, 7), fh_rot(x, 18), x >> 3);
}
template<int M> __device__ __forceinline__ uint32_t fh_s1(uint32_t x, const FhC& k, bool wide = false) {
    if (M == 4 && wide) return fh_three(x, k.m15, k.m13, k.m22);
    if constexpr (M >= 2) return fh_lop<0x96>(fh_rot(x, 17), fh_rot(x, 19), uint32_t(fh_wide(x, k.m22) >> 32));
    else return fh_lop<0x96>(fh_rot(x, 17), fh_rot(x, 19), x >> 10);
}
__device__ __forceinline__ uint32_t fh_swap(uint32_t x) { return __byte_perm(x, 0u, 0x0123u); }

struct FhState { uint32_t a, b, c, d, e, f, g, h; };
template<int M = 1> __device__ __forceinline__ void fh_round(FhState& s, uint32_t kw, const FhC& one) {
    if constexpr (M >= 5) {
        const uint32_t t1 = fh_add(s.h + fh_S1(s.e) + fh_lop<0xCA>(s.e, s.f, s.g), kw, one), S0 = fh_S0(s.a), mj = fh_lop<0xE8>(s.a, s.b, s.c);
        s.h = s.g; s.g = s.f; s.f = s.e; s.e = fh_add(s.d, t1, one); s.d = s.c; s.c = s.b; s.b = s.a; s.a = t1 + S0 + mj;
        return;
    }
    const uint32_t t1 = fh_add(fh_add(s.h, kw, one), fh_add(fh_S1(s.e), fh_lop<0xCA>(s.e, s.f, s.g), one), one);
    const uint32_t t2 = fh_add(fh_S0(s.a), fh_lop<0xE8>(s.a, s.b, s.c), one);
    s.h = s.g; s.g = s.f; s.f = s.e; s.e = fh_add(s.d, t1, one); s.d = s.c; s.c = s.b; s.b = s.a; s.a = fh_add(t1, t2, one);
}
// Rounds First..63 on the message m (first word index First), added to st.
template<int First, int M> __device__ __forceinline__ void fh_rounds(FhState& s, uint32_t (&w)[16], const FhC& one) {
#if TPOW_FH_ROLL
    static_assert(First <= 16 || First % 16 == 0);
    #pragma unroll
    for (int i = First; i < 16; ++i) fh_round<M>(s, fh_add(w[i & 15], tpow::sha_k(i), one), one);
    #pragma unroll 1
    for (int o = First < 16 ? 16 : First; o < 64; o += 16) {
        #pragma unroll
        for (int i = 0; i < 16; ++i) {
            if constexpr (M == 5) w[i] = fh_add(w[i] + fh_s0<M>(w[(i + 1) & 15], one) + w[(i + 9) & 15], fh_s1<M>(w[(i + 14) & 15], one), one);
            else w[i] = fh_add(fh_add(w[i], fh_s0<M>(w[(i + 1) & 15], one), one), fh_add(w[(i + 9) & 15], fh_s1<M>(w[(i + 14) & 15], one, i & 1), one), one);
            fh_round<M>(s, fh_add(w[i], one.k[o + i], one), one);
        }
    }
    return;
#endif
    #pragma unroll
    for (int i = First; i < 64; ++i) {
        if (i >= 16) w[i & 15] = fh_add(fh_add(w[i & 15], fh_s0<M>(w[(i - 15) & 15], one), one), fh_add(w[(i - 7) & 15], fh_s1<M>(w[(i - 2) & 15], one, i & 1), one), one);
        fh_round(s, fh_add(w[i & 15], tpow::sha_k(i), one), one);
    }
}

// Units first + 256 b + 0..255 of a bundle. packed: requantised rows (512 B a unit, in the order of head_pair_word) of the units below
// packed_units; the others are int32 sums, found by Raw::at(part, unit, packed_units, quad).
template<class Input, class Raw>
__global__ void __launch_bounds__(TPOW_FH_THREADS)
tail_digest_kernel(const Input* __restrict__ din, uint32_t* __restrict__ part, const uint32_t* __restrict__ b5, uint8_t* __restrict__ out,
                   const uint32_t* __restrict__ packed, uint32_t packed_units, uint32_t first, const __grid_constant__ FhC one,
                   const uint32_t* __restrict__ from, uint32_t* __restrict__ to) {
    const uint32_t u = first + blockIdx.x * uint32_t(TPOW_FH_THREADS) + threadIdx.x;
    if (to != nullptr && u == first) *to = *from;     // the admission word of the closing before
    if (u >= din->valid_b) return;
    constexpr int M = TPOW_FH_MAD_DIG;
    uint64_t pol; asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
    const bool sums = u >= packed_units;
#if TPOW_FH_LEAN
    // Words 8 (2 i + h) + 2 c and the next one, big end first.
    auto two = [&](uint32_t c, uint32_t i, uint32_t h, uint32_t& a, uint32_t& b) {
        if (!sums) {
            asm volatile("ld.global.L2::cache_hint.v2.u32 {%0,%1}, [%2], %3;" : "=r"(a), "=r"(b) : "l"(packed + size_t(u) * 128u + c * 32u + i * 4u + h * 2u), "l"(pol) : "memory");
        } else {
            uint32_t q[2];
            #pragma unroll
            for (uint32_t j = 0; j < 2u; ++j) {
                uint4 s; const uint32_t c0 = c * 8u + j * 4u;
                asm volatile("ld.global.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                             : "=r"(s.x), "=r"(s.y), "=r"(s.z), "=r"(s.w) : "l"(Raw::at(part, u, packed_units, c * 32u + i * 4u + h * 2u + j)), "l"(pol) : "memory");
                const uint4 b4 = __ldg(reinterpret_cast<const uint4*>(b5 + c0));
                const uint32_t x = s.x * tpow::Q_MUL + b4.x, y = s.y * tpow::Q_MUL + b4.y, z = s.z * tpow::Q_MUL + b4.z, w = s.w * tpow::Q_MUL + b4.w;
                q[j] = __byte_perm(__byte_perm(x, y, 0x7373), __byte_perm(z, w, 0x7373), 0x5410);
            }
            a = q[0]; b = q[1];
        }
    };
    uint32_t w[16], st[8];
    {
        const uint64_t unit = din->first + u;
        #pragma unroll
        for (int i = 0; i < 10; ++i) w[i] = din->mid.w[i];
        w[10] = fh_swap(uint32_t(unit)); w[11] = fh_swap(uint32_t(unit >> 32));
        two(0u, 0u, 0u, w[12], w[13]); two(1u, 0u, 0u, w[14], w[15]);
        #pragma unroll
        for (int i = 12; i < 16; ++i) w[i] = fh_swap(w[i]);
        FhState s{din->mid.act[0], din->mid.act[1], din->mid.act[2], din->mid.act[3], din->mid.act[4], din->mid.act[5], din->mid.act[6], din->mid.act[7]};
        fh_rounds<10, M>(s, w, one);
        st[0] = 0x6a09e667u + s.a; st[1] = 0xbb67ae85u + s.b; st[2] = 0x3c6ef372u + s.c; st[3] = 0xa54ff53au + s.d;
        st[4] = 0x510e527fu + s.e; st[5] = 0x9b05688cu + s.f; st[6] = 0x1f83d9abu + s.g; st[7] = 0x5be0cd19u + s.h;
    }
    #pragma unroll 1
    for (uint32_t k = 1u; k <= 8u; ++k) {
        two(2u, k - 1u, 0u, w[0], w[1]); two(3u, k - 1u, 0u, w[2], w[3]);
        #pragma unroll
        for (uint32_t c = 0; c < 4u; ++c) two(c, k - 1u, 1u, w[4 + 2 * c], w[5 + 2 * c]);
        if (k < 8u) { two(0u, k, 0u, w[12], w[13]); two(1u, k, 0u, w[14], w[15]); }
        else { w[12] = 0x80u; w[13] = 0u; w[14] = 0u; w[15] = fh_swap(560u * 8u); }
        #pragma unroll
        for (int i = 0; i < 16; ++i) w[i] = fh_swap(w[i]);
        FhState s{st[0], st[1], st[2], st[3], st[4], st[5], st[6], st[7]};
        fh_rounds<0, M>(s, w, one);
        st[0] += s.a; st[1] += s.b; st[2] += s.c; st[3] += s.d; st[4] += s.e; st[5] += s.f; st[6] += s.g; st[7] += s.h;
    }
#else
    // Rows 2 i and 2 i + 1 of the unit: 16 message words. A quad f = c << 5 | row << 1 | bit holds word 8 row + 2 c + bit.
    auto fetch = [&](uint32_t i, uint4 (&v)[4]) {
        if (!sums) {
            #pragma unroll
            for (uint32_t c = 0; c < 4u; ++c)
                asm volatile("ld.global.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                             : "=r"(v[c].x), "=r"(v[c].y), "=r"(v[c].z), "=r"(v[c].w) : "l"(packed + size_t(u) * 128u + c * 32u + i * 4u), "l"(pol) : "memory");
        } else {
            #pragma unroll
            for (uint32_t c = 0; c < 4u; ++c) {
                uint32_t q[4];
                #pragma unroll
                for (uint32_t j = 0; j < 4u; ++j) {
                    uint4 s; const uint32_t c0 = c * 8u + (j & 1u) * 4u;
                    asm volatile("ld.global.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                                 : "=r"(s.x), "=r"(s.y), "=r"(s.z), "=r"(s.w) : "l"(Raw::at(part, u, packed_units, c * 32u + i * 4u + j)), "l"(pol) : "memory");
                    const uint4 b = __ldg(reinterpret_cast<const uint4*>(b5 + c0));
                    const uint32_t x = s.x * tpow::Q_MUL + b.x, y = s.y * tpow::Q_MUL + b.y, z = s.z * tpow::Q_MUL + b.z, w = s.w * tpow::Q_MUL + b.w;
                    q[j] = __byte_perm(__byte_perm(x, y, 0x7373), __byte_perm(z, w, 0x7373), 0x5410);
                }
                v[c] = make_uint4(q[0], q[1], q[2], q[3]);
            }
        }
    };
    uint4 cur[4], nxt[4];
    fetch(0u, cur); fetch(1u, nxt);
    uint32_t w[16], st[8];
    {
        const uint64_t unit = din->first + u;
        #pragma unroll
        for (int i = 0; i < 10; ++i) w[i] = din->mid.w[i];
        w[10] = fh_swap(uint32_t(unit)); w[11] = fh_swap(uint32_t(unit >> 32));
        w[12] = fh_swap(cur[0].x); w[13] = fh_swap(cur[0].y); w[14] = fh_swap(cur[1].x); w[15] = fh_swap(cur[1].y);
        FhState s{din->mid.act[0], din->mid.act[1], din->mid.act[2], din->mid.act[3], din->mid.act[4], din->mid.act[5], din->mid.act[6], din->mid.act[7]};
        fh_rounds<10, M>(s, w, one);
        st[0] = 0x6a09e667u + s.a; st[1] = 0xbb67ae85u + s.b; st[2] = 0x3c6ef372u + s.c; st[3] = 0xa54ff53au + s.d;
        st[4] = 0x510e527fu + s.e; st[5] = 0x9b05688cu + s.f; st[6] = 0x1f83d9abu + s.g; st[7] = 0x5be0cd19u + s.h;
    }
    #pragma unroll 1
    for (uint32_t k = 1u; k <= 8u; ++k) {
        w[0] = fh_swap(cur[2].x); w[1] = fh_swap(cur[2].y); w[2] = fh_swap(cur[3].x); w[3] = fh_swap(cur[3].y);
        #pragma unroll
        for (int c = 0; c < 4; ++c) { w[4 + 2 * c] = fh_swap(cur[c].z); w[5 + 2 * c] = fh_swap(cur[c].w); }
        if (k < 8u) {
            w[12] = fh_swap(nxt[0].x); w[13] = fh_swap(nxt[0].y); w[14] = fh_swap(nxt[1].x); w[15] = fh_swap(nxt[1].y);
            #pragma unroll
            for (int c = 0; c < 4; ++c) cur[c] = nxt[c];
            if (k < 7u) fetch(k + 1u, nxt);
        } else { w[12] = 0x80000000u; w[13] = 0u; w[14] = 0u; w[15] = 560u * 8u; }
        FhState s{st[0], st[1], st[2], st[3], st[4], st[5], st[6], st[7]};
        fh_rounds<0, M>(s, w, one);
        st[0] += s.a; st[1] += s.b; st[2] += s.c; st[3] += s.d; st[4] += s.e; st[5] += s.f; st[6] += s.g; st[7] += s.h;
    }
#endif
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(reinterpret_cast<uint4*>(out) + u), "r"(fh_swap(st[0])), "r"(fh_swap(st[1])), "r"(fh_swap(st[2])), "r"(fh_swap(st[3])), "l"(pol) : "memory");
}

// W1..W4 with their row counts. A warp hashes a whole row in four turns, so the count needs neither shared memory nor a barrier.
template<class Mid4>
__global__ void __launch_bounds__(256)
prg_rows_kernel(Mid4 mids, int8_t* __restrict__ raw_w, int8_t* __restrict__ masked_w, uint16_t* __restrict__ row_popc, const __grid_constant__ FhC one) {   // 512 blocks a layer
    const uint32_t line = blockIdx.x * 8u + (threadIdx.x >> 5), lane = threadIdx.x & 31u, layer = line >> 12, row = line & 4095u;
    constexpr int M = TPOW_FH_MAD_PRG;
    const auto& f = mids.m[layer];
    uint32_t pc = 0;
    #pragma unroll 1
    for (uint32_t t = 0; t < 4u; ++t) {
        const uint32_t ctr = row * 128u + t * 32u + lane;                      // below 2^19: the high word is zero
        uint32_t w[16];
        FhState s{f.act[0], f.act[1], f.act[2], f.act[3], f.act[4], f.act[5], f.act[6], f.act[7]};
        auto rnd = [&](uint32_t kw) { fh_round(s, kw, one); };
        auto K = [](int i) { return tpow::sha_k(i); };
        w[11] = fh_swap(ctr); w[0] = f.w16; w[1] = f.w17;
        rnd(fh_add(w[11], K(11), one)); rnd(K(12)); rnd(K(13) + 0x80000000u); rnd(K(14)); rnd(K(15) + 416u); rnd(K(16) + f.w16); rnd(K(17) + f.w17);
        w[2] = fh_add(f.c18, w[11], one);                                        rnd(fh_add(w[2], K(18), one));
        w[3] = f.c19;                                                            rnd(K(19) + w[3]);
        w[4] = fh_add(f.c20, fh_s1<M>(w[2], one), one);                                  rnd(fh_add(w[4], K(20), one));
        w[5] = f.c21 + fh_s1<M>(w[3], one);                                              rnd(K(21) + w[5]);
        w[6] = fh_add(f.c22, fh_s1<M>(w[4], one), one);                                  rnd(fh_add(w[6], K(22), one));
        w[7] = f.c23 + fh_s1<M>(w[5], one);                                              rnd(K(23) + w[7]);
        w[8] = fh_add(f.c24, fh_s1<M>(w[6], one), one);                                  rnd(fh_add(w[8], K(24), one));
        w[9] = fh_add(fh_add(f.c25, w[2], one), fh_s1<M>(w[7], one), one);               rnd(fh_add(w[9], K(25), one));
        w[10] = fh_add(fh_add(f.w10 + w[3], fh_s0<M>(w[11], one), one), fh_s1<M>(w[8], one), one); rnd(fh_add(w[10], K(26), one));
        w[11] = fh_add(fh_add(w[11], w[4], one), fh_s1<M>(w[9], one), one);              rnd(fh_add(w[11], K(27), one));
        constexpr uint32_t kS0_80 = (0x80000000u >> 7) ^ (0x80000000u >> 18) ^ (0x80000000u >> 3);
        w[12] = fh_add(kS0_80 + w[5], fh_s1<M>(w[10], one), one);                        rnd(fh_add(w[12], K(28), one));
        w[13] = fh_add(fh_add(w[6], 0x80000000u, one), fh_s1<M>(w[11], one), one);       rnd(fh_add(w[13], K(29), one));
        constexpr uint32_t kS0_416 = ((416u >> 7) | (416u << 25)) ^ ((416u >> 18) | (416u << 14)) ^ (416u >> 3);
        w[14] = fh_add(kS0_416 + w[7], fh_s1<M>(w[12], one), one);                       rnd(fh_add(w[14], K(30), one));
        w[15] = fh_add(fh_add(f.c31, w[8], one), fh_s1<M>(w[13], one), one);             rnd(fh_add(w[15], K(31), one));
        fh_rounds<32, M>(s, w, one);
        const uint32_t o[8] = {0x6a09e667u + s.a, 0xbb67ae85u + s.b, 0x3c6ef372u + s.c, 0xa54ff53au + s.d,
                               0x510e527fu + s.e, 0x9b05688cu + s.f, 0x1f83d9abu + s.g, 0x5be0cd19u + s.h};
        #pragma unroll
        for (int i = 0; i < 8; ++i) pc += __popc(o[i] & 0xaaaaaaaau);
        const size_t woff = size_t(line) * 4096u + (t * 32u + lane) * 32u;
        const uint4 w0 = make_uint4(fh_swap(o[0]), fh_swap(o[1]), fh_swap(o[2]), fh_swap(o[3]));
        const uint4 w1 = make_uint4(fh_swap(o[4]), fh_swap(o[5]), fh_swap(o[6]), fh_swap(o[7]));
        uint4* dst = reinterpret_cast<uint4*>(raw_w + woff);
        dst[0] = w0; dst[1] = w1;
        if (masked_w) {
            uint4* md = reinterpret_cast<uint4*>(masked_w + woff);
            md[0] = make_uint4(w0.x & 0xaaaaaaaau, w0.y & 0xaaaaaaaau, w0.z & 0xaaaaaaaau, w0.w & 0xaaaaaaaau);
            md[1] = make_uint4(w1.x & 0xaaaaaaaau, w1.y & 0xaaaaaaaau, w1.z & 0xaaaaaaaau, w1.w & 0xaaaaaaaau);
        }
    }
    pc = __reduce_add_sync(0xffffffffu, pc);
    if (lane == 0u) row_popc[line] = uint16_t(pc);
}

// The rows from `first` on again, by one small block an SM that stays for all of them, so that the distance tiles can run beside it: the hash
// waits for the ALUs, the tiles for reads. 128 threads of 32 registers are all that a block of the tiles leaves free on an SM.
// ready[l] rises by one for each block that has written its last row of layer l.
// An SM fixes how its memory is split into L1 and shared memory while it is empty. A block that asks for little would keep the tiles away
// until it leaves, so the blocks that run beside them ask for all that a block of the tiles leaves over.
constexpr int kBesideSmem = 56 << 10;
#ifndef TPOW_FH_BESIDE
#define TPOW_FH_BESIDE 3   // 1: at most 32 registers asked for; 2: plain expressions in place of fixed logic instructions
#endif
#if TPOW_FH_BESIDE & 1
#define TPOW_FH_32 __maxnreg__(32)
#else
#define TPOW_FH_32 __launch_bounds__(128)
#endif
template<class Mid4>
__global__ void TPOW_FH_32
prg_beside_kernel(Mid4 mids, int8_t* __restrict__ raw_w, int8_t* __restrict__ masked_w, uint16_t* __restrict__ row_popc, uint32_t* __restrict__ ready, uint32_t first) {
    extern __shared__ __align__(16) uint32_t s_pc[][4];
    constexpr uint32_t K[64] = TPOW_SHA256_K;
#if TPOW_FH_BESIDE & 2
    auto s0 = [](uint32_t x) { return fh_rot(x, 7) ^ fh_rot(x, 18) ^ (x >> 3); };
    auto s1 = [](uint32_t x) { return fh_rot(x, 17) ^ fh_rot(x, 19) ^ (x >> 10); };
#else
    auto s0 = [](uint32_t x) { return fh_lop<0x96>(fh_rot(x, 7), fh_rot(x, 18), x >> 3); };
    auto s1 = [](uint32_t x) { return fh_lop<0x96>(fh_rot(x, 17), fh_rot(x, 19), x >> 10); };
#endif
    #pragma unroll 1
    for (uint32_t line = first + blockIdx.x, turn = 0; line < 16384u; line += gridDim.x, turn ^= 1u) {
        {
            const auto& f = mids.m[line >> 12];
            uint32_t w[16];
            FhState s{f.act[0], f.act[1], f.act[2], f.act[3], f.act[4], f.act[5], f.act[6], f.act[7]};
            auto rnd = [&](uint32_t kw) {
#if TPOW_FH_BESIDE & 2
                const uint32_t S1 = fh_rot(s.e, 6) ^ fh_rot(s.e, 11) ^ fh_rot(s.e, 25), ch = (s.e & s.f) ^ (~s.e & s.g);
                const uint32_t t1 = s.h + S1 + ch + kw, S0 = fh_rot(s.a, 2) ^ fh_rot(s.a, 13) ^ fh_rot(s.a, 22), t2 = S0 + ((s.a & s.b) ^ (s.a & s.c) ^ (s.b & s.c));
#else
                const uint32_t t1 = s.h + fh_S1(s.e) + fh_lop<0xCA>(s.e, s.f, s.g) + kw, t2 = fh_S0(s.a) + fh_lop<0xE8>(s.a, s.b, s.c);
#endif
                s.h = s.g; s.g = s.f; s.f = s.e; s.e = s.d + t1; s.d = s.c; s.c = s.b; s.b = s.a; s.a = t1 + t2;
            };
            w[11] = fh_swap((line & 4095u) * 128u + threadIdx.x); w[0] = f.w16; w[1] = f.w17;
            rnd(K[11] + w[11]); rnd(K[12]); rnd(K[13] + 0x80000000u); rnd(K[14]); rnd(K[15] + 416u); rnd(K[16] + f.w16); rnd(K[17] + f.w17);
            w[2] = f.c18 + w[11]; rnd(K[18] + w[2]);
            w[3] = f.c19; rnd(K[19] + w[3]);
            w[4] = f.c20 + s1(w[2]); rnd(K[20] + w[4]);
            w[5] = f.c21 + s1(w[3]); rnd(K[21] + w[5]);
            w[6] = f.c22 + s1(w[4]); rnd(K[22] + w[6]);
            w[7] = f.c23 + s1(w[5]); rnd(K[23] + w[7]);
            w[8] = f.c24 + s1(w[6]); rnd(K[24] + w[8]);
            w[9] = f.c25 + w[2] + s1(w[7]); rnd(K[25] + w[9]);
            w[10] = f.w10 + s0(w[11]) + w[3] + s1(w[8]); rnd(K[26] + w[10]);
            w[11] = w[11] + w[4] + s1(w[9]); rnd(K[27] + w[11]);
            constexpr uint32_t kS0_80 = (0x80000000u >> 7) ^ (0x80000000u >> 18) ^ (0x80000000u >> 3);
            w[12] = kS0_80 + w[5] + s1(w[10]); rnd(K[28] + w[12]);
            w[13] = 0x80000000u + w[6] + s1(w[11]); rnd(K[29] + w[13]);
            constexpr uint32_t kS0_416 = ((416u >> 7) | (416u << 25)) ^ ((416u >> 18) | (416u << 14)) ^ (416u >> 3);
            w[14] = kS0_416 + w[7] + s1(w[12]); rnd(K[30] + w[14]);
            w[15] = f.c31 + w[8] + s1(w[13]); rnd(K[31] + w[15]);
            w[0] = f.c32 + w[9] + s1(w[14]); rnd(K[32] + w[0]);
            #pragma unroll
            for (int i = 33; i < 64; ++i) {
                w[i & 15] = w[i & 15] + s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + s1(w[(i - 2) & 15]);
                rnd(K[i] + w[i & 15]);
            }
            s.a += 0x6a09e667u; s.b += 0xbb67ae85u; s.c += 0x3c6ef372u; s.d += 0xa54ff53au; s.e += 0x510e527fu; s.f += 0x9b05688cu; s.g += 0x1f83d9abu; s.h += 0x5be0cd19u;
            const uint32_t pc = __reduce_add_sync(0xffffffffu, __popc(s.a & 0xaaaaaaaau) + __popc(s.b & 0xaaaaaaaau) + __popc(s.c & 0xaaaaaaaau) + __popc(s.d & 0xaaaaaaaau) + __popc(s.e & 0xaaaaaaaau) + __popc(s.f & 0xaaaaaaaau) + __popc(s.g & 0xaaaaaaaau) + __popc(s.h & 0xaaaaaaaau));
            const size_t woff = size_t(line) * 4096u + threadIdx.x * 32u;
            const uint4 w0 = make_uint4(fh_swap(s.a), fh_swap(s.b), fh_swap(s.c), fh_swap(s.d));
            const uint4 w1 = make_uint4(fh_swap(s.e), fh_swap(s.f), fh_swap(s.g), fh_swap(s.h));
            uint4* dst = reinterpret_cast<uint4*>(raw_w + woff);
            dst[0] = w0; dst[1] = w1;
            uint4* md = reinterpret_cast<uint4*>(masked_w + woff);
            md[0] = make_uint4(w0.x & 0xaaaaaaaau, w0.y & 0xaaaaaaaau, w0.z & 0xaaaaaaaau, w0.w & 0xaaaaaaaau);
            md[1] = make_uint4(w1.x & 0xaaaaaaaau, w1.y & 0xaaaaaaaau, w1.z & 0xaaaaaaaau, w1.w & 0xaaaaaaaau);
            if ((threadIdx.x & 31u) == 0u) s_pc[turn][threadIdx.x >> 5] = pc;
        }
        __syncthreads();      // one a row: thread 0 has read a slot before anyone writes it again two rows later
        if (threadIdx.x == 0u) {
            row_popc[line] = uint16_t(s_pc[turn][0] + s_pc[turn][1] + s_pc[turn][2] + s_pc[turn][3]);
            if (((line + gridDim.x) >> 12) != (line >> 12))   // the last row of this layer for this block
                asm volatile("fence.acq_rel.gpu;\n{\n.reg .b32 r;\natom.release.gpu.global.add.u32 r, [%0], 1;\n}" :: "l"(ready + (line >> 12)) : "memory");
        }
    }
}

#ifdef TPOW_FH_COLUMNS   // for the stand-alone bench only
// The columns of W1 as rows with their bit counts, as column_rows_kernel, but in blocks small enough to run beside the distance tiles:
// 256 blocks of 16 columns, 256 rows at a time.
__global__ void __launch_bounds__(128)
columns_beside_kernel(const int8_t* __restrict__ src, int8_t* __restrict__ dst, uint16_t* __restrict__ ones) {
    extern __shared__ __align__(16) uint32_t tile[][5];       // 256 rows
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31, first = blockIdx.x * 16, col = first + warp * 4;
    const uint4* in = reinterpret_cast<const uint4*>(src) + (first >> 4);
    uint32_t* out = reinterpret_cast<uint32_t*>(dst);
    uint32_t sum[4] = {0, 0, 0, 0};
    #pragma unroll 1
    for (int base = 0; base < 4096; base += 256) {
        const uint4 v = __ldg(in + size_t(base + tid) * 256u), u = __ldg(in + size_t(base + 128 + tid) * 256u);
        uint32_t* t = tile[tid]; t[0] = v.x; t[1] = v.y; t[2] = v.z; t[3] = v.w;
        t = tile[128 + tid]; t[0] = u.x; t[1] = u.y; t[2] = u.z; t[3] = u.w;
        __syncthreads();
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            const int y = 128 * q + 4 * lane;
            const uint32_t a = tile[y][warp], b = tile[y + 1][warp], c = tile[y + 2][warp], d = tile[y + 3][warp];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint32_t ab = __byte_perm(a, b, 0x40u + uint32_t(j) * 0x11u), cd = __byte_perm(c, d, 0x40u + uint32_t(j) * 0x11u), x = __byte_perm(ab, cd, 0x5410u);
                out[size_t(col + j) * 1024u + (base >> 2) + 32 * q + lane] = x; sum[j] += __popc(x);
            }
        }
        __syncthreads();
    }
    #pragma unroll
    for (int j = 0; j < 4; ++j) { const uint32_t t = __reduce_add_sync(~0u, sum[j]); if (lane == 0) ones[col + j] = uint16_t(t); }
}
#endif
} // namespace tpow_hash
