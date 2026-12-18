// Convert just the first 14 main row tiles of the standalone
// embedding to the two live banks. The third bank starts empty.
__global__ void sill_seed(const int8_t* __restrict__ x,int8_t* __restrict__ d){
    const unsigned bid=blockIdx.x/16,k=blockIdx.x%16;
    const unsigned r=threadIdx.x/2,h=threadIdx.x%2;
    auto v=*reinterpret_cast<const uint4*>(x+sill::src(bid,k,r,h));
    *reinterpret_cast<uint4*>(d+sill::plane(bid,k)+sill::boot(r,h))=v;
}

// L1 on row strip v, L0 on strip v+1. Every X sender reads only its
// own writes or the bootstrap. Keep the first two X steps after a
// column change and the first two W steps after a change of rows.
template<bool WarpOnly>
__global__ void __launch_bounds__(384) __cluster_dims__(16,1,1)
sill_main(int8_t* __restrict__ pages,const int8_t* __restrict__ w,
          const uint32_t* __restrict__ bias,int8_t* __restrict__ y,
          const uint4* __restrict__ compact,const int8_t* __restrict__ bundle){
    using U=unsigned;
    static_assert(TPOW_HOIST_MAPA && TPOW_USE_SAT && TPOW_BLOCK384 && TPOW_W_SWIZZLE==32);
    extern __shared__ __align__(1024) unsigned char storage[];
    const U base=__cvta_generic_to_shared(storage);
    const U ready=base+2*kStageBytes,empty=ready+16,pad=base+slip::sw;
    static_assert(kStages==2 && kStageBytes==114688 && 2*kStageBytes+32<=slip::sw);
    const U tid=threadIdx.x,bid=blockIdx.x,n=bid/2%8;
    if(tid==0){
        #pragma unroll
        for(U j=0;j<2;j++){
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;"::"r"(ready+8*j));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 9;"::"r"(empty+8*j));
        }
        asm volatile("fence.proxy.async.shared::cta;":::"memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;":::"memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;":::"memory");
    U elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }":"=r"(elected));
    const U release=map_peer(empty,tid%16);
    auto* page=pages+bid*(3*sill::bank);
    auto issue=[&](U i,U t){
        if(tid<32 && elected && i<kTilesPerBlock) {
            U s=t&1, r=bid%2;
            U bar=ready+8*s,dst=base+kStageBytes*s;
            bool x=sill::sendx(i,t),b=sill::sendw(i,t);
            if(i||t>=2)wait_empty(empty+8*s,1^((t/2)&1));
            U bytes=(x?49152:0)+(b?65536:0)+slip::size+(t==4?768:0);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"::"r"(bar),"r"(bytes):"memory");
            // Reuse the gaps between the barriers and the two
            // packets. The shared proxy fences and all-warp releases
            // on steps 0 and 1 retire all previous bias reads.
            if(t==4){
                const auto* src=bias+sill::col(bid,i)*256;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 192, [%2];"::"r"(base+229376+64),"l"(src),"r"(bar):"memory");
                src+=48;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 192, [%2];"::"r"(base+229376+1344),"l"(src),"r"(bar):"memory");
                src+=48;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 384, [%2];"::"r"(base+229376+2624),"l"(src),"r"(bar):"memory");
            }
            if(r==s){
                auto* src=bundle+sill::packet(bid,i,t)*slip::size;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                             "[%0], [%1], 1088, [%2], %3;"
                             ::"r"(pad+s*1280),"l"(src),"r"(bar),"h"(uint16_t(3u<<(2*n))):"memory");
            }
            uint64_t hint;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;":"=l"(hint));
            if(x) {
                U dx=dst+(n/4)*kPanelBytes+(n%4)*sill::slice;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 6144, [%2], %3, %4;"
                             ::"r"(dx),"l"(page+sill::in(i,t)),"r"(bar),"h"(uint16_t(0x5555u<<r)),"l"(hint):"memory");
            }
            if(b) {
                U k=sill::step(bid,i,t),c=sill::col(bid,i);
                const int8_t* source=w+((2*k+r)*16+c)*32768;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             ::"r"(dst+r*kPanelBytes+kXBytes),"l"(source),"r"(bar),"h"(uint16_t(3u<<(2*n))),"l"(hint):"memory");
            }
        }
    };
    issue(0,0);
    const U wg=__shfl_sync(0xffffffff,tid/128,0);
    constexpr row_record::Pair initial{mill::offset(0),mill::offset(0)};
    U next[128];
    #pragma unroll
    for(auto& v:next)v=mill::offset(0);
    U low=base/16+(1u<<16),ax=low+wg*128,bw=low+1536;
    constexpr uint64_t high=wire::descriptor_high<32>();
    #pragma unroll 1
    for(U i=0;i<kTilesPerBlock;i++){
        U acc[128];
        #pragma unroll
        for(int j=0;j<128;j++)acc[j]=next[j];
        const U index=sill::row(bid,i+2)*768+(tid/32)*64+(tid&31);
        uint4 a=compact[index],b=compact[index+32];
        U pair[2]{};

        #pragma unroll 2
        for(U t=0;t<16;t++){
            U s=t&1;
            issue(i+(t+1)/16,(t+1)%16);
            wait_stage(ready+8*s,(t/2)&1);
            if(t==15 && wg==1)asm volatile("barrier.sync 4, 256;":::"memory");
            U v[8]{};
            if constexpr(!WarpOnly){
                #pragma unroll
                for(auto& e:v)cute::warpgroup_fence_operand(e);
                cute::warpgroup_fence_operand(a.x);cute::warpgroup_fence_operand(a.y);
                cute::warpgroup_fence_operand(a.z);cute::warpgroup_fence_operand(a.w);
            }
            #pragma unroll
            for(auto& e:acc)cute::warpgroup_fence_operand(e);
            cute::warpgroup_arrive();
            if constexpr(!WarpOnly)slip_expand(v,pad+s*1280,a);
            #pragma unroll
            for(U h=0;h<2;h++){
                U slab=(s*2+h)*(kPanelBytes/16);
                #pragma unroll
                for(U j=0;j<4;j++){
                    shifted_mma<0>(high|(ax+slab+j*384),high|(bw+slab+j*512),acc,true,std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if(t==15 && wg==2)asm volatile("barrier.arrive 4, 256;":::"memory");
            if constexpr(WarpOnly){
                if(wg==2 && s) {
                    cute::warpgroup_wait<2>();
                    slip_release<2,8>(release,0);
                }
                #pragma unroll
                for(U j=0;j<2;j++){
                    U pos=slip::sw+s*1280+(j*32+(tid&31))*8;
                    uint2 lo=*reinterpret_cast<const uint2*>(storage+pos);
                    uint2 hi=*reinterpret_cast<const uint2*>(storage+pos+512);
                    mma16832(v+4*j,a.x,a.y,a.z,a.w,lo);
                    mma16832(v+4*j,b.x,b.y,b.z,b.w,hi);
                }
            }else{
                cute::warpgroup_wait<2>();
                #pragma unroll
                for(auto& e:v)cute::warpgroup_fence_operand(e);
                if(wg==2 && s)slip_release<2,8>(release,0);
                #pragma unroll
                for(U j=0;j<2;j++){
                    U pos=slip::sw+s*1280+512+(j*32+(tid&31))*8;
                    uint2 d=*reinterpret_cast<const uint2*>(storage+pos);
                    mma16832(v+4*j,b.x,b.y,b.z,b.w,d);
                }
            }
            const auto* z=reinterpret_cast<const uint2*>(storage+slip::sw+s*1280+1024)+(tid&3);
            uint2 z0=z[0],z1=z[4];
            #pragma unroll
            for(U j=0;j<2;j++){
                U q=pack_top(v[2*j]*tpow::Q_MUL+z0.x,v[2*j+1]*tpow::Q_MUL+z0.y,
                             v[2*j+4]*tpow::Q_MUL+z1.x,v[2*j+5]*tpow::Q_MUL+z1.y);
                if(!s)pair[j]=q;
                else {
                    // In the second sweep the last request for this
                    // plane was t/2. For t=1 it was retained from
                    // step 14 of the first sweep. Otherwise t/2<=t-2.
                    // Acquiring this slot orders all eight destinations.
                    auto* d=page+sill::out(i,t)+sill::lane(tid)+j*256;
                    uint64_t keep;
                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;":"=l"(keep));
                    asm volatile("st.global.L2::cache_hint.v2.u32 [%0], {%1,%2}, %3;"::"l"(d),"r"(pair[j]),"r"(q),"l"(keep):"memory");
                }
            }
            // Publish every warp's preceding sweep before this slot
            // is released. The early issue of the next sweep reads
            // the half generated two sweeps earlier.
            if(t==1)asm volatile("fence.proxy.async.global;":::"memory");
            if(t==12 && tid>=6 && tid<8) {
                const auto* p=reinterpret_cast<const int8_t*>(bias+256*sill::col(bid,i))+128*tid;
                asm volatile("prefetch.global.L1 [%0];"::"l"(p));
            }
            if(wg==2&&!s)continue;
            cute::warpgroup_wait<0>();
            #pragma unroll
            for(auto& e:acc)cute::warpgroup_fence_operand(e);
            slip_release<2,8>(release,s);
        }
        {
            const auto start=initial;
            int row=sill::row(bid,i),col=256*sill::col(bid,i);
            const auto* tbl=bias+col;
            auto* c=acc;
            int r = tid / 32 * 16 + (tid & 31) / 4;
            int lane = tid & 3;

            #pragma unroll
            for (int g = 0; g < 4; ++g) {
                uint32_t v[2][16];
                #pragma unroll
                for (int j = 0; j < 8; ++j) {
                    unsigned chunk=g*8+j;
                    unsigned index=chunk<6?229376+64+chunk*32:
                                  chunk<12?229376+1344+(chunk-6)*32:229376+2624+(chunk-12)*32;
                    uint2 b=chunk<24?*reinterpret_cast<const uint2*>(storage+index+8*lane):
                        *reinterpret_cast<const uint2*>(tbl+8*chunk+lane*2);
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        int a = g * 32 + j * 4 + i * 2;
                        v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                        v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                        {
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
                    int channel = col + g * 64;
                    int8_t* dst = y + act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u
                        + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
                }
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;":::"memory");
}
