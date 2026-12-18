// Cut splits only the last K128 in an ordinary product. The head always uses full width.
static_assert(TPOW_W_SWIZZLE==32 && TPOW_STAGGER_T==15);
template<unsigned F,size_t... I>
__device__ __forceinline__ void narrow_mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    if constexpr(F==0)MMA_64x128x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
    else if constexpr(F==1)MMA_64x128x32_S32U8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
    else if constexpr(F==2)MMA_64x128x32_S32S8U8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
    else if constexpr(F==3)MMA_64x128x32_S32U8U8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    if constexpr(F==0)MMA_64x128x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
    else if constexpr(F==1)MMA_64x128x32_S32U8S8_SS_TN::fma(a, b, c[I]..., scale);
    else if constexpr(F==2)MMA_64x128x32_S32S8U8_SS_TN::fma(a, b, c[I]..., scale);
    else if constexpr(F==3)MMA_64x128x32_S32U8U8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

template<unsigned F,int Begin,int End>
__device__ __forceinline__ void strip_store(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched, uint32_t* next, row_record::Pair start, row_record::Sum<F>& sums) {
    constexpr bool Preload=true,Refill=true;
    int tid = threadIdx.x;
    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = Begin; g < End; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && g == 0 && j < 2) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                if constexpr (Refill) {
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "r"(i?start.y:start.x));
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "r"(i?start.y:start.x));
                }
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            if constexpr(!mill::ws(F))sums.push(i,z.x,z.y,z.z,z.w);
            int channel = col + g * 64;
            int8_t* dst = y + (Preload ? act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u : act_offset(channel/128,r&~63))
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
    if constexpr(!mill::ws(F)&& End==4)sums.publish(y,r+(Preload?row*192:0),unsigned(col)>>8);
}

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<unsigned F, int N, bool HEAD,bool Cut=false,bool Prefix=false>
__global__ void __launch_bounds__(384) __cluster_dims__((N==2?1:2) * N, 1, 1)
woven(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    static_assert(!(HEAD&&Cut));
    static_assert(!Prefix || ((N==4 || N==2) && F==0 && !Cut));
    constexpr int M=N==2?1:2;
    static_assert(N==2 || N==4 || N==8);
    constexpr unsigned steps=kTilesPerBlock;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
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
            const auto tile = (Prefix?shoal::residual(N,bid,it):tile_at<M, N>(bid, it, steps));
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
    const auto initial = row_record::load<F>(x, (Prefix?shoal::residual(N,block,0):tile_at<M,N>(block,0,steps)).row*192);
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
        const auto tile = (Prefix?shoal::residual(N,bid,iter):tile_at<M, N>(bid, iter, steps));
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        // The next row depends on the schedule, including a change of
        // direction on the side blocks. Wrap only the unused final read.
        row_record::Four raw{};
        if constexpr (!mill::ws(F)) {
            const auto after=(Prefix?shoal::residual(N,bid,(iter+1)%steps):tile_at<M,N>(bid,(iter+1)%steps,steps));
            raw=row_record::fetch(x,after.row*192);
        }
        row_record::Pair upcoming{mill::offset(F),mill::offset(F)};
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        constexpr int strip=Cut?2:TPOW_K_UNROLL;
        #pragma unroll strip
        for (unsigned t = 0; t < (Cut?15:16); ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    shifted_mma<F>((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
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
            if (HEAD && t == 15 && wg == 2) {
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
                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
#endif
            if constexpr (!mill::ws(F)) {
                if(t==15) upcoming=row_record::reduce<F>(raw);
            }
            if (!HEAD && t == 15) {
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
            if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage<M, N>(release, s);
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1);
            #pragma unroll
            for(int i=0;i<128;++i) next[i]=(i&2)?upcoming.y:upcoming.x;
        } else if constexpr(!Cut) {
            epilogue<true,F>(c,tile.row,col,tile_bias,y,first_bias,next,upcoming);
        } else {
            issue(iter+1,0);
            wait_stage(ready+8,1);
            if(wg==1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for(auto& val:c)cute::warpgroup_fence_operand(val);
            cute::warpgroup_arrive();
            constexpr unsigned lower=kStageBytes/16;
            constexpr unsigned upper=(kStageBytes+kPanelBytes)/16;
            #pragma unroll
            for(unsigned j=0;j<4;++j)
                shifted_mma<F>((2ull<<62|32ull<<32)|(ax+lower+(j/2)*256+(j%2)*2),
                    high|(bw+lower+wire::mma_step<TPOW_W_SWIZZLE>(j)),c,true,
                    std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
            if(wg==2){
                asm volatile("barrier.arrive 4, 256;" ::: "memory");
                cute::warpgroup_wait<1>();
                release_stage<M,N>(release,0);
            }
            if constexpr(!mill::ws(F)) upcoming=row_record::reduce<F>(raw);
            #pragma unroll
            for(int j=0;j<2;++j){
                unsigned src=__cvta_generic_to_shared(tile_bias+j*8+(tid&3)*2);
                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                             : "=r"(first_bias[j].x),"=r"(first_bias[j].y) : "r"(src) : "memory");
            }
            // Only change the accumulator shape after all wide products retire.
            cute::warpgroup_wait<0>();
            #pragma unroll
            for(auto& val:c)cute::warpgroup_fence_operand(val);
            #pragma unroll
            for(auto& val:c)asm volatile("mov.b32 %0, %1;" : "=r"(val) : "r"(val));
            cute::warpgroup_arrive();
            #pragma unroll
            for(unsigned half=0;half<2;++half){
                #pragma unroll
                for(unsigned j=0;j<4;++j)
                    narrow_mma<F>((2ull<<62|32ull<<32)|(ax+upper+(j/2)*256+(j%2)*2),
                        high|(bw+upper+wire::mma_step<32>(j)+half*256),c+half*64,true,
                        std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
            }
            row_record::Sum<F> sums;
            cute::warpgroup_wait<1>();
            #pragma unroll
            for(int i=0;i<64;++i)cute::warpgroup_fence_operand(c[i]);
            strip_store<F,0,2>(c,tile.row,col,tile_bias,y,first_bias,next,upcoming,sums);
            __syncwarp();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for(int i=64;i<128;++i)cute::warpgroup_fence_operand(c[i]);
            release_stage<M,N>(release,1);
            strip_store<F,2,4>(c,tile.row,col,tile_bias,y,first_bias,next,upcoming,sums);
        }
    }
    if constexpr (HEAD) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
