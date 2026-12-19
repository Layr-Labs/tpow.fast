#pragma once
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>
#include <cute/arch/mma_sm90_gmma_ext.hpp>
#include <utility>
#include "wire_layout.h"
#include "tpow_device.cuh"
#include "schedule.cuh"
#include "layout.cuh"

// Full hidden stack for M x 4 blocks. Two consumers each compute
// 64 x 1024 outputs per layer. A third warpgroup keeps three slots
// of weights in flight and lets the consumers take its registers.
namespace tpow_dsm {
struct Model {
    int8_t* w[4];
    const uint32_t* b[4];
    // Null when this launch consumes the ordinary full embedding.
    const int8_t* w0;
    const uint32_t* b0;
    bool reflect;
};
constexpr uint32_t offset = 1376256;
constexpr unsigned w_ready = mbar, w_empty = mbar + 32, input_ready = mbar + 72;
static_assert(input_ready + 8 <= bias_off);
__device__ __forceinline__ void rendezvous() {
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
__device__ __forceinline__ unsigned peer(unsigned a, unsigned rank) {
    unsigned src;
    asm volatile("mapa.shared::cluster.u32 %0,%1,%2;" : "=r"(src) : "r"(a), "r"(rank));
    return src;
}
__device__ __forceinline__ void wait(unsigned a, unsigned parity) {
    asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.shared::cta.b64 p,[%0],%1,10000000; @!p "
                 "bra again; }" ::"r"(a),
                 "r"(parity)
                 : "memory");
}
template <int M> __device__ __forceinline__ void initialize(unsigned base, unsigned rank, unsigned tid, bool reflect) {
    if (!tid) {
        #pragma unroll
        for (unsigned s = 0; s < 3; s++) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" ::"r"(base + w_ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" ::"r"(base + w_empty + s * 8), "n"(M * 2));
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + input_ready));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    if (tid < 32) {
        unsigned src = physical_rank(rank % 4, source_column(rank / 4, tid, reflect));
        const unsigned addr = peer(base + turn(tid / 8, (tid / 4) & 1) * slot_bytes, src);
        asm volatile("st.shared.u32 [%0],%1;" ::"r"(base + route_off + tid * 4), "r"(addr) : "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
}
struct Pair {
    uint4 x, y;
};
__device__ __forceinline__ Pair fetch(unsigned base, unsigned l, unsigned k, unsigned lane) {
    Pair z;
    unsigned s, t;
    const unsigned key = base + route_off + l * 32 + ((k & 32u) >> 1) + (k & 1u) * 8;
    const unsigned addr = lane * 16 + ((k >> 1) & 15) * stripe;
    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(s), "=r"(t) : "r"(key) : "memory");
    asm volatile("ld.shared::cluster.v4.u32 {%0,%1,%2,%3}, [%4];"
                 : "=r"(z.x.x), "=r"(z.x.y), "=r"(z.x.z), "=r"(z.x.w)
                 : "r"(s + addr)
                 : "memory");
    asm volatile("ld.shared::cluster.v4.u32 {%0,%1,%2,%3}, [%4];"
                 : "=r"(z.y.x), "=r"(z.y.y), "=r"(z.y.z), "=r"(z.y.w)
                 : "r"(t + addr)
                 : "memory");
    return z;
}
// Every block arms its own ready barrier, after observing the previous
// phase. Only the sending blocks must also wait for all consumers to
// release the old slot. A late local arrival can follow transaction
// completion. Its pending count prevents ready from advancing early.
__device__ __forceinline__ void multicast(unsigned dst, const int8_t* src, unsigned bar, unsigned sz,
                                          uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster."
                 "L2::cache_hint [%0],[%1],%5,[%2],%3,%4;" ::"r"(dst),
                 "l"(src), "r"(bar), "h"(mask), "l"(policy), "r"(sz)
                 : "memory");
}
template <int M>
__device__ __forceinline__ void lead(unsigned base, unsigned rank, Senders group, const int8_t* matrix,
                                     const uint32_t* bias, unsigned pass, unsigned step, unsigned layer,
                                     uint64_t policy) {
    const bool owner = group.includes(rank % 4);
    // Exact unsigned division by three over the 64 possible steps.
    const unsigned turn_id = (171u * step) >> 9;
    const unsigned s = step - 3 * turn_id;
    const unsigned off = rank / 4 * 1024 + begin(pass);
    const unsigned n = width(pass);
    const unsigned bar = base + w_ready + s * 8;
    if (layer || pass || step >= 3) {
        const unsigned prior = owner ? base + w_empty + s * 8 : bar;
        wait(prior, 1 ^ ((turn_id ^ (s ? pass + layer : 0)) & 1));
    }
    // Bias storage is still live at the start of the next pass.
    // Step three can refill it only after everyone has retired step zero.
    const unsigned request = 64 * n + (step == 3 ? 4 * n : 0);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _,[%0],%1;" ::"r"(bar), "r"(request) : "memory");
    if (owner) {
        const uint16_t mask = uint16_t(destination_mask<M>(rank / 4));
        const unsigned span = group.span();
        const unsigned i = (rank % 4 - group.first) * span;
        const int8_t* src = matrix + off * 4096 + (4 * step + i) * 16 * n;
        const unsigned f = region(pass, layer, s, i >> 1, i & 1);
        // Only slot one can cross from the high area to the free bank.
        const unsigned cut = s == 1 && pass ? 2 * pass - 1 : 4;
        const unsigned count = i < cut && i + span > cut ? cut - i : span;
        multicast(base + f, src, bar, count * 16 * n, mask, policy);
        if (count != span) {
            const unsigned pos = region(pass, layer, s, cut >> 1, cut & 1);
            multicast(base + pos, src + count * 16 * n, bar, (span - count) * 16 * n, mask, policy);
        }
        if (!i && step == 3)
            multicast(base + bias_off, reinterpret_cast<const int8_t*>(bias + off), bar, n * 4, mask, policy);
    }
}
template <int W, size_t... I>
__device__ __forceinline__ void madd(uint4 x, uint64_t w, uint32_t* c, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    static_assert(W == 192 || W == 176 || W == 144);
    if constexpr (W == 192)
        MMA_64x192x32_S32S8S8_RS_TN_SATURATE::fma(x.x, x.y, x.z, x.w, w, c[I]..., ScaleOut::One);
    else if constexpr (W == 176)
        MMA_64x176x32_S32S8S8_RS_TN_SATURATE::fma(x.x, x.y, x.z, x.w, w, c[I]..., ScaleOut::One);
    else if constexpr (W == 144)
        MMA_64x144x32_S32S8S8_RS_TN_SATURATE::fma(x.x, x.y, x.z, x.w, w, c[I]..., ScaleOut::One);
#endif
}
__device__ __forceinline__ void pin(Pair& v) {
    asm volatile(""
                 : "+r"(v.x.x), "+r"(v.x.y), "+r"(v.x.z), "+r"(v.x.w), "+r"(v.y.x), "+r"(v.y.y), "+r"(v.y.z),
                   "+r"(v.y.w));
}
// Slots cycle modulo three and parity flips at every wrap. Specialize
// that six-step period so the wait address, descriptor offsets and
// parity calculation do not need a dynamic quotient or remainder.
template <unsigned Pass, unsigned J, bool Last = false>
__device__ __forceinline__ void issue_one(unsigned base, unsigned tid, unsigned l, unsigned ack, unsigned k,
                                          Pair& a, uint32_t* acc, bool notify) {
    constexpr unsigned regs = width(Pass) / 2, half = regs;
    static_assert(J < 6);
    constexpr unsigned group = J / 3, s = J % 3;
    const unsigned p = (group ^ (s ? Pass + l : 0u)) & 1;
    // Queue the following activation before opening the current
    // WGMMA group. Both fragments of a stay live until wait_group.
    Pair f{};
    if constexpr (!Last) f = fetch(base, l, k + J + 1, tid);
    wait(base + w_ready + s * 8, p);
    pin(a);
    #pragma unroll
    for (int i = 0; i < regs; i++)
        cute::warpgroup_fence_operand(acc[i]);
    constexpr uint64_t top = wire::descriptor_high<32>() | (1u << 16);
    const unsigned a0 = (base + region(Pass, l, s, 0, false)) >> 4;
    const unsigned b0 = (base + region(Pass, l, s, 0, true)) >> 4;
    const unsigned a1 = (base + region(Pass, l, s, 1, false)) >> 4;
    const unsigned b1 = (base + region(Pass, l, s, 1, true)) >> 4;
    cute::warpgroup_arrive();
    madd<half>(a.x, top | a0, acc, std::make_index_sequence<half / 2>{});
    madd<half>(a.x, top | b0, acc + half / 2, std::make_index_sequence<half / 2>{});
    madd<half>(a.y, top | a1, acc, std::make_index_sequence<half / 2>{});
    madd<half>(a.y, top | b1, acc + half / 2, std::make_index_sequence<half / 2>{});
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    pin(a);
    #pragma unroll
    for (int i = 0; i < regs; i++)
        cute::warpgroup_fence_operand(acc[i]);
    // Every consumer warpgroup acknowledges each actual sender once.
    // The rank of the notified peer is the participating lane number.
    if (notify) asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" ::"r"(ack + s * 8) : "memory");
    if constexpr (!Last) a = f;
}
template <int M, unsigned Pass>
__device__ __forceinline__ void multiply(unsigned base, unsigned rank, unsigned tid, unsigned l,
                                         uint32_t* acc, bool notify) {
    constexpr unsigned regs = width(Pass) / 2;
    const unsigned ack = peer(base + w_empty, physical_rank(tid & (M - 1), rank / 4));
    Pair a = fetch(base, l, 0, tid);
    #pragma unroll
    for (int i = 0; i < regs; i++)
        acc[i] = offset;

    #pragma unroll 1
    for (unsigned k = 0; k < 60; k += 6) {
        issue_one<Pass, 0>(base, tid, l, ack, k, a, acc, notify);
        issue_one<Pass, 1>(base, tid, l, ack, k, a, acc, notify);
        issue_one<Pass, 2>(base, tid, l, ack, k, a, acc, notify);
        issue_one<Pass, 3>(base, tid, l, ack, k, a, acc, notify);
        issue_one<Pass, 4>(base, tid, l, ack, k, a, acc, notify);
        issue_one<Pass, 5>(base, tid, l, ack, k, a, acc, notify);
    }
    issue_one<Pass, 0>(base, tid, l, ack, 60, a, acc, notify);
    issue_one<Pass, 1>(base, tid, l, ack, 60, a, acc, notify);
    issue_one<Pass, 2>(base, tid, l, ack, 60, a, acc, notify);
    issue_one<Pass, 3, true>(base, tid, l, ack, 60, a, acc, notify);
}
__device__ __forceinline__ uint32_t bytes(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}
__device__ __forceinline__ uint4 quant(const uint32_t* c, unsigned addr) {
    uint32_t z[2][8];
    #pragma unroll
    for (int v = 0; v < 2; v++) {
        uint4 b;
        asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(b.x), "=r"(b.y), "=r"(b.z), "=r"(b.w)
                     : "r"(addr + v * 64)
                     : "memory");
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            z[i][v * 4] = c[v * 8 + i * 2] * tpow::Q_MUL + b.x;
            z[i][v * 4 + 1] = c[v * 8 + i * 2 + 1] * tpow::Q_MUL + b.y;
            z[i][v * 4 + 2] = c[v * 8 + i * 2 + 4] * tpow::Q_MUL + b.z;
            z[i][v * 4 + 3] = c[v * 8 + i * 2 + 5] * tpow::Q_MUL + b.w;
        }
    }
    return make_uint4(bytes(z[0][0], z[0][1], z[0][2], z[0][3]), bytes(z[1][0], z[1][1], z[1][2], z[1][3]),
                      bytes(z[0][4], z[0][5], z[0][6], z[0][7]), bytes(z[1][4], z[1][5], z[1][6], z[1][7]));
}
__device__ __forceinline__ void store(unsigned addr, uint4 z) {
    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};" ::"r"(addr), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w)
                 : "memory");
}
template <size_t... I>
__device__ __forceinline__ void first_mma(uint64_t a, uint64_t b, uint32_t* c, bool add,
                                          std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., add ? ScaleOut::One : ScaleOut::Zero);
#endif
}
// Consume the existing prepared SW64 rows and W0 pack. At the start of
// each strip the last 96 KiB holds no live hidden operands. Stage a
// 128-by-64 input, 1024-by-64 weights and their folded bias there.
template <bool Global, unsigned M = 0>
__device__ __forceinline__ void prime(unsigned base, unsigned tid, unsigned row, unsigned column,
                                      const int8_t* input, const Model& params, int8_t* workspace) {
    constexpr unsigned bo = 2 * slot_bytes, ao = hi, co = hi + 8192;
    static_assert(co + 4096 <= mbar);
    const int8_t* w = params.w0 + column * 65536;
    const int8_t* x = input + row * 64;
    const auto* b = params.b0 + column * 1024;
    if constexpr (Global) {
        // The side pairs write to separate rows of the activation workspace.
        #pragma unroll 1
        for (unsigned i = tid * 16; i < 65536; i += 4096)
            store(base + bo + i, *reinterpret_cast<const uint4*>(w + i));
        #pragma unroll
        for (unsigned i = 0; i < 2; ++i)
            store(base + ao + i * 4096 + tid * 16, *reinterpret_cast<const uint4*>(x + i * 4096 + tid * 16));
        store(base + co + tid * 16, reinterpret_cast<const uint4*>(b)[tid]);
        asm volatile("fence.proxy.async.shared::cta; barrier.sync 5,256;" ::: "memory");
    } else {
        // The preceding strip finishes with a cluster rendezvous. These
        // regions cannot be reused until every reader of W5 has retired.
        constexpr unsigned bytes = PrimeTile<M>::total;
        const unsigned bar = base + input_ready;
        const auto tile = PrimeTile<M>::make(row, column);
        if (!tid) {
            uint64_t cold, hot;
            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0,1.0;" : "=l"(cold));
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0,1.0;" : "=l"(hot));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _,[%0],%1;"
                         :: "r"(bar), "n"(bytes) : "memory");
            multicast(base + bo + tile.w, w + tile.w, bar, tile.w_bytes, tile.weight_mask, hot);
            multicast(base + ao + tile.x, x + tile.x, bar, tile.x_bytes, tile.row_mask, cold);
            multicast(base + co + tile.b, reinterpret_cast<const int8_t*>(b) + tile.b,
                      bar, tile.b_bytes, tile.weight_mask, hot);
        }
        wait(bar, tile.phase);
    }
    constexpr uint64_t top = wire::descriptor_high<64>() | (1u << 16);
    const uint64_t da = top | ((base + ao + (tid / 128) * 4096) >> 4);
    #pragma unroll 1
    for (unsigned p = 0; p < 4; p++) {
        const uint64_t db = top | ((base + bo + p * 16384) >> 4);
        uint32_t acc[128]{};
        #pragma unroll
        for (auto& c : acc)
            cute::warpgroup_fence_operand(c);
        cute::warpgroup_arrive();
        first_mma(da, db, acc, false, std::make_index_sequence<128>{});
        // Both SW64 descriptors start at a 1 KiB boundary. A K32
        // advance sets bit one in units of 16 bytes, with no carry.
        first_mma(da | 2, db | 2, acc, true, std::make_index_sequence<128>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& c : acc)
            cute::warpgroup_fence_operand(c);
        #pragma unroll
        for (unsigned j = 0; j < 8; j++) {
            const uint4 z = quant(acc + 16 * j, base + co + p * 1024 + 128 * j + (tid & 3) * 16);
            const unsigned pos = (p * 8 + j) * stripe + tid * 16;
            if constexpr (Global)
                *reinterpret_cast<uint4*>(workspace + row * 4096 + column * 131072 + pos) = z;
            else
                store(base + pos, z);
        }
    }
    if constexpr (Global) asm volatile("fence.proxy.async.shared::cta; barrier.sync 5,256;" ::: "memory");
}
template <int M>
__device__ __forceinline__ void consume(unsigned base, unsigned rank, unsigned tid, unsigned l, bool notify) {
    // Place panels 0..5 and 12..15 at the two ends of the bank.
    // Panels 6..11 and 16..22 remain live in registers until the old
    // activation has no remote readers.
    uint4 carry[13];
    {
        uint32_t x[192];
        multiply<M, 0>(base, rank, tid, l, x, notify);
        unsigned self;
        asm volatile("mov.u32 %0,%%tid.x;" : "=r"(self));
        const unsigned r = self * 16;
        const unsigned dest = base + turn(l, 2) * slot_bytes + r;
        const unsigned b = base + bias_off + (self & 3) * 16;
        asm volatile("fence.proxy.async.shared::cta; barrier.sync 4,256;" ::: "memory");
        #pragma unroll
        for (int i = 0; i < 12; i++) {
            const uint4 z = quant(x + 16 * i, b + 128 * i);
            if (i < 6)
                store(dest + i * stripe, z);
            else
                carry[i - 6] = z;
        }
        asm volatile("fence.proxy.async.shared::cta; barrier.sync %0,128;" ::"r"(1 + tid / 128) : "memory");
    }
    {
        uint32_t x[176];
        multiply<M, 1>(base, rank, tid, l, x, notify);
        unsigned self;
        asm volatile("mov.u32 %0,%%tid.x;" : "=r"(self));
        const unsigned r = self * 16;
        const unsigned dest = base + turn(l, 2) * slot_bytes + r;
        const unsigned b = base + bias_off + (self & 3) * 16;
        asm volatile("fence.proxy.async.shared::cta; barrier.sync 4,256;" ::: "memory");
        #pragma unroll
        for (int i = 0; i < 11; i++) {
            const uint4 z = quant(x + 16 * i, b + 128 * i);
            if (i < 4)
                store(dest + (i + 12) * stripe, z);
            else
                carry[i + 2] = z;
        }
        asm volatile("fence.proxy.async.shared::cta; barrier.sync %0,128;" ::"r"(1 + tid / 128) : "memory");
    }
    {
        uint32_t x[144];
        multiply<M, 2>(base, rank, tid, l, x, notify);
        unsigned self;
        asm volatile("mov.u32 %0,%%tid.x;" : "=r"(self));
        const unsigned r = self * 16;
        const unsigned dest = base + turn(l, 2) * slot_bytes + r;
        const unsigned b = base + bias_off + (self & 3) * 16;
        rendezvous();
        const unsigned out = base + turn(l, 0) * slot_bytes + r;
        #pragma unroll
        for (int i = 0; i < 6; i++)
            store(dest + (i + 6) * stripe, carry[i]);
        #pragma unroll
        for (int i = 0; i < 7; i++)
            store(out + i * stripe, carry[i + 6]);
        #pragma unroll
        for (int i = 0; i < 9; i++)
            store(out + (i + 7) * stripe, quant(x + 16 * i, b + 128 * i));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
}
template <int M>
__device__ __forceinline__ void expand_input(unsigned base, unsigned rank, unsigned tid, const int8_t* input,
                                             unsigned strip) {
    // Each CTA takes a 128-row by 1,024-channel slice of the embedding.
    const unsigned lane = tid & 127, group = lane / 32 * 16 + (lane & 31) / 4;
    #pragma unroll 1
    for (unsigned i = tid; i < 4096; i += 384) {
        unsigned p = i / 2048, j = (i % 2048) / 128;
        unsigned r = j / 8, e = j % 8;
        unsigned row = strip * (128 * M) + (rank % 4) * 128 + r * 64;
        unsigned c = rank / 4 * 8 + p * 4 + e / 2;
        const int8_t* src = input + tpow_schedule::act_offset(c, row) +
                            wire::xvec<TPOW_X_SWIZZLE>(group, (e & 1) * 4 + (lane & 3));
        const uint4 a = *reinterpret_cast<const uint4*>(src);
        const uint4 b = *reinterpret_cast<const uint4*>(src + 8 * TPOW_X_SWIZZLE);
        const unsigned dst = base + p * slot_bytes + 2 * e * stripe + r * panel_bytes + lane * 16;
        store(dst, make_uint4(a.x, b.x, a.y, b.y));
        store(dst + stripe, make_uint4(a.z, b.z, a.w, b.w));
    }
}
template <int M>
__device__ __forceinline__ void head(unsigned base, unsigned rank, unsigned tid, unsigned strip,
                                     uint32_t* partial) {
    const unsigned lane = tid & 127, wg = tid / 128;
    uint4 a[32];
    #pragma unroll
    for (int k = 0; k < 32; k++) {
        const unsigned x = base + turn(4, k / 16) * slot_bytes + (k % 16) * stripe + tid * 16;
        asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3},[%4];"
                     : "=r"(a[k].x), "=r"(a[k].y), "=r"(a[k].z), "=r"(a[k].w)
                     : "r"(x)
                     : "memory");
    }
    uint32_t v[16]{};
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int k = 0; k < 32; k++) {
        const unsigned address = base + hi + (k / 4) * 4096 + (k % 4) * 32;
        const uint64_t desc = wire::descriptor_high<128>() | (1u << 16) | (address >> 4);
        using namespace cute::SM90::GMMA;
        MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(a[k].x, a[k].y, a[k].z, a[k].w, desc, v[0], v[1], v[2], v[3],
                                                 v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11], v[12],
                                                 v[13], v[14], v[15], k ? ScaleOut::One : ScaleOut::Zero);
        if (k == 15) cute::warpgroup_commit_batch();
    }
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& c : v)
        cute::warpgroup_fence_operand(c);
    // Keep the four projection addresses out of the hidden loops.
    unsigned at_head;
    asm volatile("mov.u32 %0,%%tid.x;" : "=r"(at_head));
    const unsigned dst = base + slot_bytes + wg * 8192;
    #pragma unroll
    for (int i = 0; i < 4; i++)
        store(dst + 16 * projection_index(at_head & 127, i),
              make_uint4(v[4 * i], v[4 * i + 1], v[4 * i + 2], v[4 * i + 3]));
    asm volatile("fence.proxy.async.shared::cta; barrier.sync %0,128;" ::"r"(wg + 1) : "memory");
    if (!lane) {
        uint32_t* target = partial + (strip * (2 * M) + 2 * (rank % 4) + wg) * 2048u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0],[%1],8192; "
                     "cp.async.bulk.commit_group; cp.async.bulk.wait_group 0;" ::"l"(target),
                     "r"(dst)
                     : "memory");
    }
}
// Only the first warp of the producer group calls this function.
// Its operands are uniform, so any single elected lane may submit them.
__device__ __forceinline__ bool elect_issuer() {
    unsigned selected;
    asm volatile("{ .reg .pred p; elect.sync _|p,0xffffffff; selp.u32 %0,1,0,p; }" : "=r"(selected));
    return selected != 0;
}
template <int M, bool Producer>
__device__ __forceinline__ void work(unsigned base, unsigned rank, unsigned tid, const Model& params,
                                     const int8_t* input, const uint8_t* w5p, uint32_t* partial,
                                     unsigned rows, unsigned requested) {
    // This group stays fixed through all four layers. The first M
    // lanes of either consumer warpgroup address the M candidate rows.
    const auto group = senders<M>(rank, requested);
    #pragma unroll 1
    for (unsigned strip = blockIdx.x / (4 * M); strip < rows;
         strip += (M == 4 ? tpow_schedule::kMainBlocks / 16 : 1)) {
        // Only complete, prepared grids can prime directly. Otherwise
        // read the ordinary embedding, including a partial final grid.
        if (params.w0) {
            if constexpr (!Producer)
                prime<false, M>(base, tid, (strip * M + rank % 4) * 128, rank / 4, input, params, nullptr);
        } else
            expand_input<M>(base, rank, tid, input, strip);
        // Avoid keeping a strip index live across the three accumulator
        // arrays. The existing barrier publishes the word for the head.
        if (tid == 256) asm volatile("st.shared.u32 [%0],%1;" ::"r"(base + mbar + 64), "r"(strip) : "memory");
        rendezvous();
        #pragma unroll 1
        for (unsigned l = 0; l < 4; ++l) {
            if constexpr (Producer) {
                const bool owner = group.includes(rank % 4);
                if (tid < 288 && elect_issuer()) {
                    // Limit the higher-priority weight set to 13.5 MiB.
                    uint64_t keep, normal;
                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(keep));
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(normal));
                    #pragma unroll 3
                    for (unsigned pass = 0; pass < 3; pass++) {
                        const uint64_t p = (pass == 2 && l < 3) ? keep : normal;
                        #pragma unroll 1
                        for (unsigned k = 0; k < 64; k++)
                            lead<M>(base, rank, group, params.w[l], params.b[l], pass, k, l, p);
                    }
                    // Every slot has an even number of phases in a strip.
                    // Observe the last phase before the next strip uses empty[].
                    if (l == 3 && owner) {
                        #pragma unroll
                        for (unsigned i = 0; i < 3; i++)
                            wait(base + w_empty + 8 * i, 1);
                    }
                }
                rendezvous();
            } else
                consume<M>(base, rank, tid, l, group.includes(tid & 127));
            rendezvous();
        }
        #pragma unroll 1
        for (unsigned k = tid * 16; k < 32768; k += 384 * 16) {
            uint4 q = *reinterpret_cast<const uint4*>(w5p + (rank / 4) * 32768 + k);
            store(base + hi + k, q);
        }
        asm volatile("fence.proxy.async.shared::cta; barrier.sync 9,384;" ::: "memory");
        if constexpr (!Producer) {
            asm volatile("ld.shared.u32 %0,[%1];" : "=r"(strip) : "r"(base + mbar + 64) : "memory");
            head<M>(base, rank, tid, strip, partial);
        }
        rendezvous();
    }
}

template <int M>
__global__ void __launch_bounds__(384) __cluster_dims__(4 * M, 1, 1)
    cluster_gemm(const __grid_constant__ Model params, const int8_t* __restrict__ input,
                 const uint8_t* __restrict__ w5p, uint32_t* __restrict__ partial, unsigned strips,
                 unsigned requested) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned rank = virtual_rank<M>(blockIdx.x);
    const unsigned tid = threadIdx.x;
    initialize<M>(base, rank, tid, params.reflect);
    rendezvous();
    if (tid >= 256) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        asm volatile("setmaxnreg.dec.sync.aligned.u32 24;" ::: "memory");
#endif
        work<M, true>(base, rank, tid, params, input, w5p, partial, strips, requested);
    } else {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        asm volatile("setmaxnreg.inc.sync.aligned.u32 240;" ::: "memory");
#endif
        work<M, false>(base, rank, tid, params, input, w5p, partial, strips, requested);
    }
}

__global__ void __launch_bounds__(256)
    pack(const __grid_constant__ Model model, const int8_t* raw, const uint16_t* perm) {
    __shared__ __align__(16) int8_t row[4096];
    const unsigned l = blockIdx.y, t = blockIdx.x, tid = threadIdx.x;
    const unsigned source = perm[l * 4096 + t];
    reinterpret_cast<uint4*>(row)[tid] =
        reinterpret_cast<const uint4*>(raw + (l * 4096 + source) * 4096u)[tid];
    __syncthreads();
    const unsigned tick = tid / 2, half = tid & 1u;
    const unsigned panel = k32(t / 1024, tick, model.reflect) * 32;
    uint4 data;
    int8_t* bytes = reinterpret_cast<int8_t*>(&data);
    #pragma unroll
    for (unsigned i = 0; i < 16; ++i) {
        unsigned x = panel + member(half * 16 + i);
        const unsigned k = l ? perm[(l - 1) * 4096 + x] : x;
        bytes[i] = row[k];
    }
    const unsigned idx = waddr(t, tick, half * 16);
    *reinterpret_cast<uint4*>(model.w[l] + idx) = data;
}
} // namespace tpow_dsm
