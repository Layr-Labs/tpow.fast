#pragma once
#include "shoal_plan.cuh"
#include "wire_layout.h"
#include <stdint.h>
#ifdef __CUDACC__
#define WR_HD __host__ __device__ __forceinline__
#else
#define WR_HD inline
#endif
namespace weir {
using U=unsigned;
using namespace tpow_schedule;
template<U M,U R>struct Plan {
    static_assert((M==2&&(R==1||R==2))||(M==4&&R==1));
    static constexpr U N=16/M,visits=2*kTilesPerBlock,slice=192*256/N;
    static constexpr U low=1u<<16,per=M*R;
    WR_HD static constexpr U band(U i){
        return i%R^((i/R&1)?R-1:0u);
    }
    WR_HD static constexpr U page(U i,U bid){
        return (bid*R+band(i))*16*slice;
    }
    WR_HD static constexpr U full(U i,U bid){
        return 160+7*M*((i/(per*2))*R+band(i))+M*(bid/16)+bid%M;
    }
    WR_HD static constexpr U column(U i,U bid){
        return bid/M%N+N*(i/R%M);
    }
    WR_HD static constexpr bool back(U i){return bool(i&per);}
    WR_HD static constexpr U kpart(U i,U bid,U t){
        return t^(i%2?14u:0u)^((bid/16%(8/M))*2);
    }
    WR_HD static constexpr bool keepX(U i,U t){
        return i%per!=0 && i%R==0 && t<2;
    }
    WR_HD static constexpr bool keepW(U i,U t){return i%R!=0&&t<2;}
    // n supplies one contiguous plane of 256/N channels in each K256.
    WR_HD static constexpr U original(U k){
        return (k/(N*256))*(N*256)+(k/(256/N)%N)*256+(k/256%N)*(256/N)+k%(256/N);
    }
    WR_HD static constexpr U a_plane(U tid){
        U r=tid/32*16+tid%32/4;
        U v=(r*(256/N)+(tid%(16/N))*16);
        return (tid%4/(16/N))*slice+(v^((v>>3)&(256/N-16)));
    }
    WR_HD static constexpr U a_piece(U i,U g,U y){
        return (i/R%M*N+g*N/4)*slice+y*(2048/N);
    }
    WR_HD static constexpr U b_plane(U tid){
        U r=tid/32*16+tid%32/4;
        return (r/64)*8192+wire::xvec<64>(r%64,tid%4);
    }
    WR_HD static constexpr U b_piece(U g,U y){
        return (g/2)*kActStride+(g%2)*4096+y*512;
    }
};
WR_HD constexpr U weight_plane(U k,U n){
    return (k/128*16+n)*4+(k/32%4);
}
}
#undef WR_HD
