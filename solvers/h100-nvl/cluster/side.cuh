#pragma once
#include "dsm.cuh"
#include "path.cuh"
// Two adjacent blocks own separate complete 128-row intervals and
// multicast each weight group. Their activation workspace is global.
// Only one repacking of the four hidden matrices is used on full grids.
namespace tpow_dsm {
namespace edge {
// Share the first 128 KiB between W5 and one activation column.
// Reserve 16 KiB for the two projections and three 24 KiB weight slots.
constexpr unsigned head_h = 128 * 1024;
constexpr unsigned wbase = head_h + 16384;
static_assert(wbase + 3 * 24576 <= mbar);
constexpr unsigned stripe = 4096, column_bytes = 32 * stripe;
constexpr unsigned tile_bytes = 4 * column_bytes;
__device__ __forceinline__ void expand(const int8_t* src, int8_t* dst, unsigned row, unsigned tid) {
    const unsigned lane = tid & 127, group = lane / 32 * 16 + (lane & 31) / 4;
    #pragma unroll 1
    for (unsigned i = tid; i < 16384; i += 384) {
        unsigned j = i / 128;
        unsigned r = j / 64, e = j % 64;
        unsigned slab = tpow_schedule::act_offset(e / 2, row + r * 64);
        const int8_t* p = src + slab + wire::xvec<TPOW_X_SWIZZLE>(group, (e & 1) * 4 + (lane & 3));
        const uint4 a = *reinterpret_cast<const uint4*>(p);
        const uint4 b = *reinterpret_cast<const uint4*>(p + 8 * TPOW_X_SWIZZLE);
        const unsigned off = row * 4096 + (2 * e) * stripe + r * panel_bytes + lane * 16;
        *reinterpret_cast<uint4*>(dst + off) = make_uint4(a.x, b.x, a.y, b.y);
        *reinterpret_cast<uint4*>(dst + off + stripe) = make_uint4(a.z, b.z, a.w, b.w);
    }
}
// Eight pairs indexed by the output quadrant and K64 parity. The
// next two words are the activation and logit destinations.
constexpr unsigned table = wbase + 3 * 24576;
static_assert(table + 144 <= mbar);
__device__ __forceinline__ Pair load(unsigned base, unsigned tid, unsigned group, unsigned k) {
    const unsigned pos = (k / 2) * stripe + tid * 16;
    const unsigned s = 2 * group + (k & 1u);
    uint64_t ax, ay;
    Pair z;
    asm volatile("ld.shared.v2.u64 {%0,%1},[%2];"
                 : "=l"(ax), "=l"(ay)
                 : "r"(base + table + s * 16)
                 : "memory");
    asm volatile("ld.v4.u32 {%0,%1,%2,%3},[%4];"
                 : "=r"(z.x.x), "=r"(z.x.y), "=r"(z.x.z), "=r"(z.x.w)
                 : "l"(ax + pos)
                 : "memory");
    asm volatile("ld.v4.u32 {%0,%1,%2,%3},[%4];"
                 : "=r"(z.y.x), "=r"(z.y.y), "=r"(z.y.z), "=r"(z.y.w)
                 : "l"(ay + pos)
                 : "memory");
    return z;
}
__device__ __forceinline__ void issue(unsigned base, unsigned rank, const int8_t* mat, const uint32_t* b,
                                      unsigned group, unsigned pass, unsigned step, bool start,
                                      uint64_t policy) {
    const unsigned s = step % 3;
    const unsigned col = group * 1024 + begin(pass);
    const unsigned bar = base + w_ready + s * 8;
    if (!start || step >= 3) wait(base + w_empty + s * 8, 1 ^ parity(pass, group, step));
    const unsigned n = width(pass);
    const unsigned bytes = n * 64 + (step == 3 ? n * 4 : 0);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" ::"r"(bar), "r"(bytes) : "memory");
    if (step == 3) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];" ::"r"(base + bias_off),
                     "l"(b + col), "r"(bar), "r"(n * 4)
                     : "memory");
    }
    const unsigned sz = n * 32;
    const int8_t* src = mat + col * 4096 + (step * 2 + rank) * sz;
    const unsigned dst = base + wbase + s * 24576 + rank * sz;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster."
                 "L2::cache_hint "
                 "[%0], [%1], %5, [%2], %3, %4;" ::"r"(dst),
                 "l"(src), "r"(bar), "h"(uint16_t(3)), "l"(policy), "r"(sz)
                 : "memory");
}
// All K32 weights now occupy a single interval per sender. The two
// halves of the output advance together in one committed group.
template <unsigned Pass, bool Last = false>
__device__ __forceinline__ void advance(unsigned base, unsigned tid, unsigned g, unsigned k, unsigned q,
                                        unsigned s, unsigned ack, Pair& a, uint32_t* acc) {
    constexpr unsigned regs = width(Pass) / 2, half = regs;
    // Queue the following activation before opening the current
    // WGMMA group. Both fragments of a stay live until wait_group.
    Pair f{};
    if constexpr (Pass == 0) {
        if (k < 63) f = load(base, tid, g, k + 1);
    } else if constexpr (!Last)
        f = load(base, tid, g, k + 1);
    wait(base + w_ready + s * 8, (q ^ (s ? g + Pass : 0u)) & 1);
    pin(a);
    #pragma unroll
    for (int i = 0; i < regs; i++)
        cute::warpgroup_fence_operand(acc[i]);
    const unsigned hb = ((base + wbase + s * 24576) >> 4) + (1u << 16);
    const unsigned lb = hb + half * 2;
    cute::warpgroup_arrive();
    madd<half>(a.x, wire::descriptor_high<32>() | lb, acc + half / 2, std::make_index_sequence<half / 2>{});
    madd<half>(a.x, wire::descriptor_high<32>() | hb, acc, std::make_index_sequence<half / 2>{});
    madd<half>(a.y, wire::descriptor_high<32>() | (lb + half * 4), acc + half / 2,
               std::make_index_sequence<half / 2>{});
    madd<half>(a.y, wire::descriptor_high<32>() | (hb + half * 4), acc, std::make_index_sequence<half / 2>{});
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    pin(a);
    #pragma unroll
    for (int i = 0; i < regs; i++)
        cute::warpgroup_fence_operand(acc[i]);
    if ((tid & 127) < 2)
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" ::"r"(ack + s * 8) : "memory");
    if constexpr (!Last) a = f;
}
template <unsigned Pass>
__device__ __forceinline__ void layer(unsigned base, unsigned tid, unsigned g, bool terminal) {
    constexpr unsigned regs = width(Pass) / 2, terms = width(Pass) / 32;
    const unsigned ack = peer(base + w_empty, tid & 1);
    Pair a = load(base, tid, g, 0);
    uint32_t acc[regs];
    #pragma unroll
    for (int i = 0; i < regs; i++)
        acc[i] = offset;
    // The full 384-column pass needs 192 accumulator registers.
    // Keep its single-step loop. Specialize the six-step slot
    // and parity cycle on the two narrower passes, which have room for it.
    if constexpr (Pass == 0) {
        #pragma unroll 1
        for (unsigned k = 0; k < 64; ++k) {
            const unsigned q = (171u * k) >> 9;
            advance<Pass>(base, tid, g, k, q, k - 3 * q, ack, a, acc);
        }
    } else {
        #pragma unroll 1
        for (unsigned k = 0; k < 60; k += 6) {
            advance<Pass>(base, tid, g, k + 0, 0, 0, ack, a, acc);
            advance<Pass>(base, tid, g, k + 1, 0, 1, ack, a, acc);
            advance<Pass>(base, tid, g, k + 2, 0, 2, ack, a, acc);
            advance<Pass>(base, tid, g, k + 3, 1, 0, ack, a, acc);
            advance<Pass>(base, tid, g, k + 4, 1, 1, ack, a, acc);
            advance<Pass>(base, tid, g, k + 5, 1, 2, ack, a, acc);
        }
        advance<Pass>(base, tid, g, 60, 0, 0, ack, a, acc);
        advance<Pass>(base, tid, g, 61, 0, 1, ack, a, acc);
        advance<Pass>(base, tid, g, 62, 0, 2, ack, a, acc);
        advance<Pass, true>(base, tid, g, 63, 1, 0, ack, a, acc);
    }
    const unsigned b = base + bias_off + (tid & 3) * 16;
    constexpr unsigned first = begin(Pass) / 32;
    if (!terminal) {
        uint64_t out;
        asm volatile("ld.shared.u64 %0,[%1];" : "=l"(out) : "r"(base + table + 128) : "memory");
        int8_t* y = reinterpret_cast<int8_t*>(out) + tid * 16;
        #pragma unroll
        for (int i = 0; i < terms; i++) {
            const uint4 z = quant(acc + i * 16, b + i * 128);
            const unsigned p = first + i;
            auto* target = y + (g * 32 + p) * stripe;
            asm volatile("st.global.wb.v4.u32 [%0], {%1,%2,%3,%4};" ::"l"(target), "r"(z.x), "r"(z.y),
                         "r"(z.z), "r"(z.w)
                         : "memory");
        }
    } else {
        uint4 reg[terms];
        #pragma unroll
        for (int i = 0; i < terms; i++)
            reg[i] = quant(acc + i * 16, b + i * 128);
        // Each side CTA owns all output channels of its rows. Carry
        // private logits across twelve pieces, then store one complete
        // unit at a time in the same format as the main reductions.
        uint32_t h[16]{};
        const unsigned p = base + head_h + (tid / 128) * 8192 + (tid & 127) * 16;
        if (g || Pass) {
            #pragma unroll
            for (int i = 0; i < 4; i++)
                asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3},[%4];"
                             : "=r"(h[i * 4]), "=r"(h[i * 4 + 1]), "=r"(h[i * 4 + 2]), "=r"(h[i * 4 + 3])
                             : "r"(p + i * 2048)
                             : "memory");
        }
        cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        #pragma unroll
        for (int k = 0; k < terms; k++) {
            const unsigned i = first + k;
            const unsigned address = base + g * 32768 + (i / 4) * 4096 + (i % 4) * 32;
            const uint64_t desc = wire::descriptor_high<128>() | (1u << 16) | (address >> 4);
            using namespace cute::SM90::GMMA;
            MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(reg[k].x, reg[k].y, reg[k].z, reg[k].w, desc, h[0], h[1],
                                                     h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10],
                                                     h[11], h[12], h[13], h[14], h[15], ScaleOut::One);
        }
#endif
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& c : h)
            cute::warpgroup_fence_operand(c);
        #pragma unroll
        for (int i = 0; i < 4; i++) {
            uint4 v = make_uint4(h[i * 4], h[i * 4 + 1], h[i * 4 + 2], h[i * 4 + 3]);
            if (Pass == 2 && g == 3) {
                // Re-read the lane here to avoid holding four destination
                // pointers across the entire reduction.
                uint64_t p64;
                asm volatile("ld.shared.u64 %0,[%1];" : "=l"(p64) : "r"(base + table + 136) : "memory");
                auto* part = reinterpret_cast<uint32_t*>(p64) + (tid / 128) * 2048;
                unsigned vector_id;
                asm volatile("mov.u32 %0,%%tid.x;" : "=r"(vector_id));
                *reinterpret_cast<uint4*>(part + 4 * projection_index(vector_id & 127, i)) = v;
            } else
                store(p + i * 2048, v);
        }
    }
    asm volatile("fence.proxy.async.shared::cta; barrier.sync %0,128;" ::"r"(1 + tid / 128) : "memory");
}
template <bool Producer>
__device__ __forceinline__ void run(unsigned base, unsigned tid, const Model& params, const int8_t* source,
                                    int8_t* workspace, const uint8_t* w5p, uint32_t* partial,
                                    unsigned tiles) {
    // All embedded rows stay intact. Each tile has two private 512 KiB
    // activation panels inside the otherwise idle second image.
    // Keeping them out of the embedding allocation prevents one pair
    // from erasing rows that another pair has yet to unpack.
    int8_t* a1 = workspace;
    int8_t* a0 = workspace + size_t(tiles) * tile_bytes;
    #pragma unroll 1
    for (unsigned tile = blockIdx.x; tile < tiles; tile += tpow_schedule::kSideBlocks) {
        unsigned row = tile * 128;
        // Unlike the main blocks each pair owns every column of its
        // rows. Transform its four groups into the private workspace.
        if (params.w0) {
            if constexpr (!Producer) {
                #pragma unroll 1
                for (unsigned group = 0; group < 4; group++)
                    prime<true>(base, tid, row, group, source, params, a1);
            }
            // Both partners may now overwrite the temporary W0 area
            // with their first hidden-layer multicast.
            rendezvous();
        } else {
            expand(source, a1, row, tid);
            asm volatile("barrier.sync 9,384;" ::: "memory");
        }
        #pragma unroll 1
        for (unsigned l = 0; l < 4; l++) {
            // The first three layers reuse the first 1,024 X channels
            // in twelve passes. On the final layer the same region holds W5.
            const uint8_t* panels = reinterpret_cast<const uint8_t*>((l & 1 ? a0 : a1) + row * 4096);
            const uint8_t* first = (l == 3 ? w5p : panels);
            #pragma unroll 1
            for (unsigned i = tid * 16; i < column_bytes; i += 384 * 16)
                store(base + i, *reinterpret_cast<const uint4*>(first + i));
            if (tid < 8) {
                uint64_t sm = base;
                asm volatile("cvta.shared.u64 %0,%1;" : "=l"(sm) : "l"(sm));
                const uint64_t base0 = uint64_t(panels);
                const unsigned tick = (tid & 1) * 2;
                const unsigned i = source_column(tid / 2, tick, params.reflect);
                const unsigned j = source_column(tid / 2, tick + 1, params.reflect);
                const uint64_t a = (!i && l != 3) ? sm : base0 + i * column_bytes;
                const uint64_t b = (!j && l != 3) ? sm : base0 + j * column_bytes;
                store(base + table + tid * 16,
                      make_uint4(uint32_t(a), uint32_t(a >> 32), uint32_t(b), uint32_t(b >> 32)));
            }
            if (!tid) {
                const uint64_t a = uint64_t(((l & 1) ? a1 : a0) + row * 4096);
                const uint64_t b = uint64_t(partial + row * 32);
                store(base + table + 128,
                      make_uint4(uint32_t(a), uint32_t(a >> 32), uint32_t(b), uint32_t(b >> 32)));
            }
            asm volatile("fence.proxy.async.shared::cta; barrier.sync 9,384;" ::: "memory");
            if constexpr (Producer) {
                if (tid < 288 && elect_issuer()) {
                    uint64_t keep, normal;
                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0,1.0;" : "=l"(keep));
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0,1.0;" : "=l"(normal));
                    #pragma unroll 1
                    for (unsigned g = 0; g < 4; g++) {
                        const bool start = tile == blockIdx.x && !l && !g;
                        #pragma unroll 3
                        for (unsigned pass = 0; pass < 3; pass++) {
                            const uint64_t perf = (pass == 2 && l < 3) ? keep : normal;
                            #pragma unroll 1
                            for (unsigned k = 0; k < 64; k++)
                                issue(base, blockIdx.x & 1, params.w[l], params.b[l], g, pass, k,
                                      start && !pass, perf);
                        }
                    }
                }
            } else {
                #pragma unroll 1
                for (unsigned g = 0; g < 4; g++) {
                    layer<0>(base, tid, g, l == 3);
                    layer<1>(base, tid, g, l == 3);
                    layer<2>(base, tid, g, l == 3);
                }
            }
            asm volatile("barrier.sync 9,384;" ::: "memory");
        }
    }
}
__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
    side_gemm(const __grid_constant__ Model params, const int8_t* source, int8_t* workspace,
              const uint8_t* __restrict__ w5p, uint32_t* __restrict__ partial, unsigned tiles) {
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned tid = threadIdx.x;
    if (!tid) {
        #pragma unroll
        for (unsigned s = 0; s < 3; s++) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0],1;" ::"r"(base + w_ready + 8 * s));
            asm volatile("mbarrier.init.shared::cta.b64 [%0],4;" ::"r"(base + w_empty + 8 * s));
        }
    }
    asm volatile("fence.proxy.async.shared::cta; fence.mbarrier_init.release.cluster;" ::: "memory");
    rendezvous();
    if (tid >= 256) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        asm volatile("setmaxnreg.dec.sync.aligned.u32 40;" ::: "memory");
#endif
        run<true>(base, tid, params, source, workspace, w5p, partial, tiles);
    } else {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        asm volatile("setmaxnreg.inc.sync.aligned.u32 232;" ::: "memory");
#endif
        run<false>(base, tid, params, source, workspace, w5p, partial, tiles);
    }
    rendezvous();
}
} // namespace edge
} // namespace tpow_dsm
