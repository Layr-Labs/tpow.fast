// Form the source words for a contiguous set of K32 instructions. The row interleave in W5 is the
// existing inverse permutation of four bytes in a register source.
template<int Start,int Len>
__device__ __forceinline__ void wake_pack(const uint32_t* c,const uint32_t* bias,
                                           uint32_t (&a)[8][4],const uint2* early) {
    const unsigned t=threadIdx.x&3;
    #pragma unroll
    for(int kc=Start;kc<Start+Len;++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for(int j=0;j<4;++j) {
            uint2 b=kc==0 ? early[j] : *reinterpret_cast<const uint2*>(bias+kc*32+j*8+t*2);
            #pragma unroll
            for(int i=0;i<2;++i) {
                unsigned p=kc*16+j*4+i*2;
                v[i][2*j]=c[p]*tpow::Q_MUL+b.x;
                v[i][2*j+1]=c[p+1]*tpow::Q_MUL+b.y;
            }
        }
        a[kc][0]=pack_top(v[0][0],v[0][1],v[0][2],v[0][3]);
        a[kc][1]=pack_top(v[1][0],v[1][1],v[1][2],v[1][3]);
        a[kc][2]=pack_top(v[0][4],v[0][5],v[0][6],v[0][7]);
        a[kc][3]=pack_top(v[1][4],v[1][5],v[1][6],v[1][7]);
    }
    #pragma unroll
    for(int kc=Start;kc<Start+Len;++kc) {
        #pragma unroll
        for(int j=0;j<4;++j)cute::warpgroup_fence_operand(a[kc][j]);
    }
}

template<int Start,int Len>
__device__ __forceinline__ void wake_apply(const uint32_t (&a)[8][4],unsigned bsm,uint32_t (&h)[16]) {
    #pragma unroll
    for(int kc=Start;kc<Start+Len;++kc) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
            a[kc][0],a[kc][1],a[kc][2],a[kc][3],descriptor(bsm+(kc/4)*4096+(kc%4)*32),
            h[0],h[1],h[2],h[3],h[4],h[5],h[6],h[7],
            h[8],h[9],h[10],h[11],h[12],h[13],h[14],h[15],
            kc?cute::SM90::GMMA::ScaleOut::One:cute::SM90::GMMA::ScaleOut::Zero);
#endif
    }
    cute::warpgroup_commit_batch();
}

__device__ __forceinline__ void wake_reduce(uint32_t* part,unsigned row,unsigned slot) {
    const unsigned tid=threadIdx.x;
    if(!(tid&127)) {
        uint32_t* dst=part+size_t(row*12+(tid>>5))*512;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;"
                     ::"l"(dst),"r"(slot+(tid>>5)*2048):"memory");
    }
}
template<int M,int N>
__device__ __forceinline__ void wake_retire(unsigned release) {
    if(!(threadIdx.x&127))
        asm volatile("cp.async.bulk.wait_group.read 0;":::"memory");
    __syncwarp();
    release_stage<M,N>(release,1);
}

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<unsigned F, int N>
__global__ void __launch_bounds__(384) __cluster_dims__((N==2?1:2) * N, 1, 1)
wake_head(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    constexpr bool HEAD=true;
    static_assert(F<4 && TPOW_HEAD_WGMMA && TPOW_USE_SAT && !TPOW_HEAD_RED);
    (void)y;
    constexpr int M=N==2?1:2;
    static_assert(N==2 || N==4 || N==8);
    constexpr unsigned steps=kTilesPerBlock;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr int consumers = M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < steps) {
            const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
            const auto tile = tile_at<M, N>(bid, it, steps);
            const auto tx = transfer<HEAD>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            // Keep every slot's arrival/empty protocol intact even when a
            // resident operand survives. Each tile advances each parity 8 times.
            if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
            if (tx.x) {
                uint64_t activation;
                if constexpr (TPOW_X_HINT) {
                    if (tile.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    else
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                } else {
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                }
                const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                        "r"(bar), "l"(activation) : "memory");
                    }
                } else {
                    // A 1x2 pair shares one row: rank c sends *all* of X panel c
                    // to mask 3. Larger clusters distribute eight 48-row slices.
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    constexpr unsigned perPanel = N == 2 ? 1 : 4;
                    constexpr unsigned bytes = kXBytes / perPanel;
                    #pragma unroll
                    for (unsigned slice = c; slice < 2 * perPanel; slice += N) {
                        unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset),
                                        "l"(input + half * kActStride + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                    }
                }
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                #pragma unroll
                for (unsigned p = r; p < 2; p += M) {
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                    unsigned b = dst + p * kPanelBytes + kXBytes;
                    if constexpr (M == 1) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                    } else {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3, %4;"
                                     :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c))), "l"(policy) : "memory");
                    }
                }
            }
        }
    };
    issue(0, 0);

    // Prepare the first two row sums. The other iterations refill as old
    // accumulators are consumed. Forms 0 and 1 use constants throughout.
    const unsigned block = blockIdx.x + ((N==4 && gridDim.x<kMainBlocks)? kMainBlocks:0u);
    const auto initial = row_record::load<F>(x, tile_at<M,N>(block,0,steps).row*192);
    uint32_t next[128];
    #pragma unroll
    for (int i=0;i<128;++i) next[i]=(i&2)?initial.y:initial.x;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        // The next row depends on the schedule, including a change of
        // direction on the side blocks. Wrap only the unused final read.
        row_record::Four raw{};
        if constexpr (!mill::ws(F)) {
            const auto after=tile_at<M,N>(bid,(iter+1)%steps,steps);
            raw=row_record::fetch(x,after.row*192);
        }
        row_record::Pair upcoming{mill::offset(F),mill::offset(F)};
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        constexpr int strip=4;
        #pragma unroll strip
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            if(t!=0) issue(iter+(t+1)/16,(t+1)%16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = true;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    shifted_mma<F>((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
                // The upper half of slot zero has no dependency on last
                // tile's projection slab. Launch its pending add here.
                if(i==0 && t==0 && iter!=0) {
                    const auto previous=tile_at<M,N>(bid,iter-1,steps);
                    wake_reduce(part,previous.row,base+kStageBytes);
                }
            }
            if(t==0) {
                // Both t0 panels have been committed. Before issuing t1
                // the three readers have to relinquish the previous X1.
                if(iter!=0) {
                    wake_retire<M,N>(release);
                }
                issue(iter,1);
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // WG0 issues both stages. The other groups may retire an even
            // stage once the immediately following odd stage has been submitted.
            if (wg==2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M,N>(release,0);
            }
#if TPOW_HEAD_WGMMA
            if (t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                // Use the L1-prefetched projection and distribute exactly 8 KiB
                // over the 128 lanes that retired this A slab.
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                asm volatile("cp.async.commit_group;":::"memory");
            }
#endif
            if constexpr (!mill::ws(F)) {
                if(t==15) upcoming=row_record::reduce<F>(raw);
            }
            if (t == 15) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // The projection keeps the last stage until its reduction completes.
            if (t != 15) release_stage<M, N>(release, s);
#if TPOW_W5_PREFETCH
            if (t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        uint32_t a[8][4],h[16]{};
        const unsigned slot=base+kStageBytes;
        const unsigned bsm=slot+kPanelBytes+16384;
        wake_pack<0,4>(c,tile_bias,a,first_bias);
        if(wg==2) {
            asm volatile("cp.async.wait_group 0;" ::: "memory");
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync 3, 128;" ::: "memory");
            if(tid==256)
                asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                             :: "r"(base+kHeadBarOffset) : "memory");
        }
        wait_stage(base+kHeadBarOffset,iter&1);
        #pragma unroll
        for(auto& v:h)cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        wake_apply<0,4>(a,bsm,h);
        wake_pack<4,4>(c,tile_bias,a,first_bias);
        cute::warpgroup_arrive();
        wake_apply<4,4>(a,bsm,h);
        cute::warpgroup_wait<1>();
        #pragma unroll
        for(int j=64;j<128;j++)
            asm volatile("mov.b32 %0, %1;" : "=r"(next[j]) : "r"((j&2)?upcoming.y:upcoming.x));
        cute::warpgroup_wait<0>();
        #pragma unroll
        for(auto& v:h)cute::warpgroup_fence_operand(v);
        const unsigned slab=slot+(tid>>5)*2048;
        #pragma unroll
        for(int j=0;j<4;++j)
            asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                         ::"r"(slab+(j*32+(tid&31))*16),"r"(h[4*j]),"r"(h[4*j+1]),
                           "r"(h[4*j+2]),"r"(h[4*j+3]):"memory");
        asm volatile("fence.proxy.async.shared::cta;":::"memory");
        asm volatile("barrier.sync %0, 128;"::"r"(wg+1):"memory");
        #pragma unroll
        for(int j=0;j<64;j++)
            asm volatile("mov.b32 %0, %1;" : "=r"(next[j]) : "r"((j&2)?upcoming.y:upcoming.x));
    }
    // No more t0 work can cover the final add, so drain it here.
    const auto last=tile_at<M,N>(block,kTilesPerBlock-1,steps);
    wake_reduce(part,last.row,base+kStageBytes);
    wake_retire<M,N>(release);
    if(!(tid&127))asm volatile("cp.async.bulk.wait_group 0;":::"memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;":::"memory");
}
