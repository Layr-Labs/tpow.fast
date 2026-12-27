// Online L2 only. Included inside the solver namespace after the control body.
#pragma once

template<unsigned Bytes>
__device__ __forceinline__ void edge_copy(unsigned dst, const int8_t* src, unsigned bar,
                                          uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1], %5, [%2], %3, %4;"
                 :: "r"(dst), "l"(src), "r"(bar), "h"(mask), "l"(policy), "n"(Bytes) : "memory");
}

template<bool Rot, bool Mid>
__device__ __forceinline__ void edge_post(unsigned base, unsigned bar, const FrontWeightMaps* maps,
                                         unsigned b, unsigned visit, unsigned t) {
    const auto a = mixed_edge::tile(b);
    const Tile tile = {0, 0, 0, 0, false, visit != 0, false, true};
    const auto tx = transfer<false>(tile, visit, t);
    constexpr unsigned xbytes = Rot ? 32768 : 24576, wbytes = kPanelBytes-xbytes;
    const unsigned dst = base + (t&1)*kStageBytes;
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(2*xbytes + (tx.w ? 2*wbytes : 0)) : "memory");
    uint64_t xp, wp;
    asm(TPOW_POLICY(TPOW_HX2) : "=l"(xp));
    asm(TPOW_POLICY(TPOW_HW2) : "=l"(wp));
    if constexpr (Rot) {
        // B spans all 256 rows, so gather each K64 plane separately.
        // A single issuer owns one (middle) or two (lower pair) 64-row strips.
        #pragma unroll
        for (unsigned j=0; j<(Mid ? 1u : 2u); ++j) {
            unsigned i=a.first+j, r=a.r+i;
            unsigned sector = r%3 == 2 ? y1_tail(r/3, visit, tx.panel/2)
                                       : y1_base(r/3, visit, tx.panel/2);
            #pragma unroll
            for (unsigned h=0; h<4; ++h) {
                unsigned src=sector + mixed_edge::x_sector(r,h/2,h%2);
                edge_copy<4096>(dst + mixed_edge::x_dst(i,h/2,h%2),
                                c_x1_origin + src*4096u, bar, a.xmask, xp);
            }
        }
        if (tx.w) {
            #pragma unroll
            for (unsigned j=0; j<(Mid ? 1u : 2u); ++j) {
                unsigned p=a.first_w+j;
                edge_copy<wbytes>(dst+2*xbytes+p*wbytes,
                    c_pipe.mixed_w2 + mixed_edge::weight(tx.panel+p,a.c), bar, a.wmask, wp);
            }
        }
    } else {
        // Each vertical pair reads different rows and shares both W panels.
        #pragma unroll
        for (unsigned p=0; p<2; ++p) {
            load_y1_tiles(&maps->y1r[0], y1_base(a.lo(),visit,tx.panel/2)+64*p,
                          dst+p*xbytes,bar,a.xmask,xp);
            load_y1_tiles(&maps->y1r[1], y1_tail(a.lo(),visit,tx.panel/2)+64*p,
                          dst+p*xbytes+16384,bar,a.xmask,xp);
        }
        if (tx.w) edge_copy<wbytes>(dst+2*xbytes+a.first_w*wbytes,
            c_pipe.w2 + wire::panel_origin(tx.panel+a.first_w,3840), bar, a.wmask, wp);
    }
}

__device__ __forceinline__ int8_t* edge_sector(unsigned visit, unsigned r, unsigned c) {
    const unsigned line = home_group(visit) + home_line(visit, 24+c/2, r/3);
    return c_pipe.act0 + size_t(line)*128 + mixed_edge::handle(r,c)*kHomeStride;
}

template<bool Rot>
__device__ __forceinline__ void edge_store(unsigned b, unsigned visit, unsigned char* scratch,
                                          uint32_t (&c)[8][16], const uint32_t* bias) {
    unsigned tid=threadIdx.x, group=tid/128, warp=tid/32%4, lane=tid%32;
    // Keep home lines and 64-bit page distances out of the accumulator loop.
    asm volatile("" : "+r"(b));
    auto a=mixed_edge::tile(b);
    if constexpr (Rot) {
        unsigned ch=wire::logical(group*64 + warp*16 + 2*(lane/4));
        uint32_t b0=bias[ch ^ TPOW_RF_BANK_SWAP], b1=bias[(ch+1) ^ TPOW_RF_BANK_SWAP];
        #pragma unroll
        for (unsigned g=0; g<8; ++g) {
            uint32_t p[4];
            #pragma unroll
            for (unsigned j=0; j<4; ++j) {
                unsigned i=4*j;
                p[j]=pack_top(c[g][i]*tpow::Q_MUL+b0, c[g][i+2]*tpow::Q_MUL+b1,
                              c[g][i+1]*tpow::Q_MUL+b0, c[g][i+3]*tpow::Q_MUL+b1);
            }
            unsigned addr=__cvta_generic_to_shared(scratch + mixed_edge::scratch(group,32*g+lane,warp));
            asm volatile("stmatrix.sync.aligned.x4.trans.m8n8.shared.b16 [%0], {%1,%2,%3,%4};"
                         :: "r"(addr),"r"(p[0]),"r"(p[1]),"r"(p[2]),"r"(p[3]) : "memory");
        }
        __syncthreads();
        #pragma unroll
        for (unsigned i=0; i<4; ++i) {
            int8_t* dst=edge_sector(visit,a.r+i,a.c+group);
            #pragma unroll
            for (unsigned j=0; j<2; ++j) {
                unsigned off=(tid%128+128*j)*16;
                *reinterpret_cast<uint4*>(dst+off)=
                    *reinterpret_cast<const uint4*>(scratch+group*16384+i*4096+off);
            }
        }
    } else {
        #pragma unroll
        for (unsigned g=0; g<4; ++g) {
            uint32_t p[2][16];
            #pragma unroll
            for (unsigned j=0; j<8; ++j) {
                unsigned n=64*g+8*j+2*(lane%4);
                #pragma unroll
                for (unsigned i=0; i<2; ++i) {
                    unsigned f=g*32+4*j+2*i;
                    p[i][2*j]=c[f/16][f%16]*tpow::Q_MUL+bias[n ^ TPOW_RF_BANK_SWAP];
                    p[i][2*j+1]=c[f/16][f%16+1]*tpow::Q_MUL+bias[(n+1) ^ TPOW_RF_BANK_SWAP];
                }
            }
            #pragma unroll
            for (unsigned i=0; i<2; ++i) {
                uint32_t* v=p[i];
                uint4 z=make_uint4(pack_top(v[0],v[1],v[2],v[3]),pack_top(v[4],v[5],v[6],v[7]),
                                   pack_top(v[8],v[9],v[10],v[11]),pack_top(v[12],v[13],v[14],v[15]));
                unsigned off=wire::xvec<64>(16*warp+lane/4+8*i,lane%4);
                *reinterpret_cast<uint4*>(edge_sector(visit,a.r+group,a.c+g)+off)=z;
            }
        }
    }
}

template<size_t... I>
__device__ __forceinline__ void edge_mma(uint64_t a, uint64_t b, uint32_t (&c)[8][16],
                                        std::index_sequence<I...>) {
    using namespace cute::SM90::GMMA;
    MMA_64x256x32_S32S8S8_SS_TN::fma(a,b,c[I/16][I%16]...,ScaleOut::One);
}

template<bool Rot, bool Mid>
__device__ __forceinline__ void mixed_pipe(unsigned steps, unsigned b, const FrontWeightMaps* maps) {
    static_assert(kStages == 2 && kStageBytes == 114688 && kY1Prefix == 10);
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base=__cvta_generic_to_shared(storage), ready=base+2*kStageBytes;
    const unsigned tid=threadIdx.x;
    auto* bias=reinterpret_cast<uint32_t*>(storage+kBiasOffset);
    if (tid < (Rot ? 192u : 256u)) bias[tid]=c_pipe.b2[3072+64*mixed_edge::tile(b).c+tid];
    if (!tid) {
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1; mbarrier.init.shared::cta.b64 [%1], 1;"
                     :: "r"(ready),"r"(ready+8) : "memory");
        asm volatile("fence.proxy.async.shared::cta; fence.mbarrier_init.release.cluster;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    #pragma unroll 1
    for (unsigned visit=0; visit<steps; ++visit) {
        if (!tid) {
            const auto a=mixed_edge::tile(b);
            y1_epoch_wait<true>(a.lo(),visit);
            if (a.hi()!=a.lo()) y1_epoch_wait<true>(a.hi(),visit);
            edge_post<Rot,Mid>(base,ready,maps,b,visit,0);
        }
        uint32_t c[8][16];
        #pragma unroll
        for (auto& chunk:c) for (auto& v:chunk) v=kOffset;
        #pragma unroll 1
        for (unsigned t=0; t<16; ++t) {
            if (!tid && t<15) edge_post<Rot,Mid>(base,ready+8*((t+1)&1),maps,b,visit,t+1);
            wait_stage(ready+8*(t&1),(t/2)&1);
            #pragma unroll
            for (auto& chunk:c) for (auto& v:chunk) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            unsigned low=(1u<<16) + (base+(t&1)*kStageBytes)/16;
            #pragma unroll
            for (unsigned p=0; p<2; ++p) {
                #pragma unroll
                for (unsigned j=0; j<4; ++j) {
                    uint64_t x=wire::descriptor_high<64>() | (low + mixed_edge::x_step<Rot>(tid/128,p,j));
                    uint64_t w=wire::descriptor_high<32>() | (low + mixed_edge::w_step<Rot>(tid/128,p,j));
                    edge_mma(Rot ? w : x,Rot ? x : w,c,std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& chunk:c) for (auto& v:chunk) cute::warpgroup_fence_operand(v);
            // All peers have retired t before anyone can multicast t+2.
            asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
            if (!tid && t+1==kY1Prefix) {
                const auto a=mixed_edge::tile(b);
                for (unsigned q=a.lo(); q<=a.hi(); ++q)
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                 :: "l"(c_pipe.prod_done + kY3CounterStride*q) : "memory");
            }
        }
        // Alias only stage 1's retired X. Both W slots survive XOR-14 reuse.
        edge_store<Rot>(b,visit,storage+kStageBytes,c,bias);
        if constexpr (Rot) asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}
