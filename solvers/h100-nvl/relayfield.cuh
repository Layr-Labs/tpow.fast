#pragma once
#include "schedule.cuh"
#ifdef __CUDACC__
#define RELAY_HD __host__ __device__ __forceinline__
#else
#define RELAY_HD inline
#endif

// Two 112 KiB fields. Each has contiguous X0,X1,W0,W1. At either
// end of a sweep, split the last and first stage into two waves, so
// that one whole X pair is dead. Its first 32 KiB holds a FIFTH W
// panel, carried through the seam without register or DSM traffic.
namespace relayfield {
constexpr unsigned waves=18;
constexpr unsigned X=192*128, W=256*128, field=2*(X+W);
static_assert(2*X >= W && field==tpow_schedule::kStageBytes);
struct Wave {
    unsigned x, w; // byte offsets of first fragment, relative to storage
    unsigned first; // logical K128 index before reflection, rotation applied last
    unsigned count, keep; // keep first W fragment(s) on warm turns
};
// Map the reverse turn by exchanging the three pairs of panels at
// the ends. This is an involution: 0<->31, 1<->27, 2:3<->28:29,
// 4<->30, 5<->26. The inner ten pairs simply run backwards.
RELAY_HD constexpr unsigned reverse(unsigned k) {
    if(k==0 || k==31 || k==5 || k==26) return 31-k;
    if(k<6 || k>=26) return k<6 ? k+26 : k-26;
    return k^30u;
}
RELAY_HD constexpr Wave layout(unsigned turn, unsigned t) {
    const unsigned a=(turn&1)*field, b=field-a;
    unsigned k = t<2 ? t : t<16 ? 2*t-2 : t+14;
    if(t==0) return {a,b,k,1,1};                         // fifth W in dead X
    if(t==1) return {a+X,a+2*X+W,k,1,1};                 // old wave 14 high
    if(t==16) return {b,b+2*X,k,1,0};                    // preserve high W
    if(t==17) return {b+X,a,k,1,0};                      // overwrite dead X
    const unsigned f=(t&1) ? a : b;
    return {f,f+2*X,k,2,t==2 ? 2u : t==3 ? 1u : 0u};   // old 15 and 16
}
RELAY_HD constexpr unsigned panel(unsigned turn, unsigned k, unsigned rotation) {
    return ((turn&1 ? reverse(k) : k)+rotation)&31;
}

// The 36 records fit in the unused bias bank of a stationary CTA. Keep
// the per-stage addresses in 32 bits. Only X advances between row tiles.
struct Post {
    unsigned from_x, from_w, to_x, to_w, total;
};
static_assert(2*waves*sizeof(Post)<=tpow_schedule::kBiasBytes);
constexpr unsigned skip=0xffffffffu;
RELAY_HD constexpr Post prepare(unsigned turn, unsigned t, unsigned bid) {
    const auto tile=tpow_schedule::tile_at<2,8>(bid,0);
    const auto wave=layout(turn,t);
    const unsigned r=bid&1, c=(bid/2)&7;
    // Four publishers per X panel; one per W. The two panels of a
    // reflected pair need not be consecutive in the global image.
    const auto xi=panel(turn,wave.first+c/4,tile.phase);
    const auto wi=panel(turn,wave.first+r,tile.phase);
    const auto dx=c%4*(X/4);
    return {c/4<wave.count ? tpow_schedule::act_offset_tile(xi,tile.row)+dx : skip,
            r<wave.count ? (wi*16+tile.col)*W : skip,
            wave.x+c/4*X+dx, wave.w+r*W, wave.count*(X+W)};
}
RELAY_HD constexpr unsigned reused(unsigned it, unsigned t) {
    return it ? layout(it,t).keep : 0;
}
RELAY_HD constexpr unsigned phase(unsigned it, unsigned t) {
    return (it+t/2)&1; // nine lifetimes of EACH slot per turn
}
}

// Check the two-turn seam including the cold load, directions, transaction
// counts and bank hazards in the same functions the kernel compiles.
namespace relayfield {
constexpr bool valid() {
    unsigned tags[2*field/8192]={};
    unsigned prevx=0,prevw=0,prevn=0;
    for(unsigned it=0;it<4;++it) {
        unsigned seen=0, carried=0;
        for(unsigned t=0;t<waves;++t) {
            auto v=layout(it,t);
            auto overlap=[](unsigned a,unsigned n,unsigned b,unsigned m){return a<b+m && b<a+n;};
            unsigned nx=v.count*X, nw=v.count*W, keep=reused(it,t);
            if(v.x+nx>2*field || v.w+nw>2*field || overlap(v.x,nx,v.w,nw)) return false;
            if(prevn && (overlap(v.x,nx,prevx,prevn*X) || overlap(v.x,nx,prevw,prevn*W))) return false;
            for(unsigned i=v.x/8192;i<(v.x+nx)/8192;++i) tags[i]=0;
            for(unsigned i=0;i<v.count;++i) {
                unsigned k=panel(it,v.first+i,0),at=v.w+i*W;
                if(seen&(1u<<k)) return false;
                seen|=1u<<k;
                if(i>=keep && prevn && (overlap(at,W,prevx,prevn*X)||overlap(at,W,prevw,prevn*W))) return false;
                for(unsigned j=at/8192;j<(at+W)/8192;++j) {
                    if(i<keep && tags[j]!=k+1) return false;
                    tags[j]=k+1;
                }
            }
            prevx=v.x;prevw=v.w;prevn=v.count;carried+=keep;
            if(phase(it,t)!=((it*waves+t)/2&1)) return false;
        }
        if(seen!=0xffffffffu || carried!=(it ? 5u : 0u)) return false;
    }
    return true;
}
static_assert(valid(),"aliased relay lease");
}
#undef RELAY_HD

#ifdef __CUDACC__
namespace relayfield {
__device__ __forceinline__ void post(const Post* program, const int8_t* x, const int8_t* w,
                                      unsigned base, unsigned ready, unsigned empty,
                                      unsigned it, unsigned t) {
    if(it>=tpow_schedule::kTilesPerBlock) return;
    const unsigned slot=t&1;
    const auto p=program[(it&1)*waves+t];
    const auto keep=reused(it,t);
    const unsigned bar=ready+8*slot;
    const unsigned rank=blockIdx.x%16;
    if(it || t>=2) wait_empty(empty+8*slot,phase(it,t)^1);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar),"r"(p.total-keep*W) : "memory");
    if(p.from_x!=skip) {
        uint64_t policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
        constexpr unsigned advance=8*192*4096;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], 6144, [%2], %3, %4;"
                     :: "r"(base+p.to_x),"l"(x+(it*advance+p.from_x)),"r"(bar),
                        "h"(uint16_t(0x5555u<<(rank&1))),"l"(policy) : "memory");
    }
    if(p.from_w!=skip && (rank&1)>=keep) {
        uint64_t policy;
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], 32768, [%2], %3, %4;"
                     :: "r"(base+p.to_w),"l"(w+p.from_w),"r"(bar),
                        "h"(uint16_t(3u<<(rank&14))),"l"(policy) : "memory");
    }
}
}
#endif
