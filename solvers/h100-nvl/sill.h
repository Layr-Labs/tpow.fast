#pragma once
#include "shoal_plan.cuh"
#include "slip_plan.h"
#ifdef __CUDACC__
#define SILL_HD __host__ __device__ __forceinline__
#else
#define SILL_HD inline
#endif
namespace sill {
using namespace tpow_schedule;
using U=unsigned;
constexpr U rows=192, span=14, count=64, prefix=shoal::prefix_tiles;
constexpr U seed=(prefix+span)*rows, slice=6144, bank=8*slice;
constexpr U capacity=kMainBlocks*3*bank;
static_assert(seed%128==0 && seed==33408 && (prefix+span*count)*rows==kRows);
static_assert(kTilesPerBlock==2*count && capacity<=(kRows-seed)*4096);
SILL_HD constexpr U row(U bid,U i) {
    return prefix+(i/2%count)*span+2*(bid/16)+bid%2;
}
SILL_HD constexpr U col(U bid,U i){return bid/2%8+8*((i^(i/2))&1);}
SILL_HD constexpr U step(U bid,U i,U t){return t^((bid/16%4)*2)^((i&1)*14);}
SILL_HD constexpr U warp_offset(U i){
    return i/64*slip::size+(i%4/2)*512+(i/4%16)*32+(i%2)*16;
}
SILL_HD constexpr U packet(U bid,U i,U t){
    return step(bid,i,t/2)*16+(bid&14)+(t&1);
}
// Each block uses three banks. The upper eight K256s have one fixed
// bank. The lower eight alternate. The first eight steps of each
// sweep visit their bank in increasing address order.
SILL_HD constexpr U in(U i,U t){
    U b=((i&1)^(t/8))?2:(i/2&1);
    return b*bank+((t&7)^(t>=8?6:0))*slice;
}
SILL_HD constexpr U out(U i,U t){
    return ((i&1)?2:((i/2+1)&1))*bank+(t/2)*slice;
}
SILL_HD constexpr U plane(U bid,U k) {
    return bid*3*bank+in(0,step(bid,0,k));
}
SILL_HD constexpr U lane(U tid){
    U r=(tid/32)*16+(tid%32)/4;
    U x=r*32+(tid&3)*8;
    return x^((x>>3)&16);
}
SILL_HD constexpr U src(U bid,U k,U r,U half) {
    U c=bid/2%8;
    return act_offset_tile(2*k+c/4,row(bid,0))+wire::xvec<64>(r,(c&3)*2+half);
}
SILL_HD constexpr U boot(U r,U half){
    U x=r*32+half*16;
    return x^((x>>3)&16);
}
SILL_HD constexpr bool sendx(U i,U t) {return !(i&1)||t>=2;}
SILL_HD constexpr bool sendw(U i,U t) {return (i&1)||!i||t>=2;}
}
#undef SILL_HD
namespace sill {
constexpr U smem=224*1024+2624+384;
static_assert(smem<=227*1024 && slip::sw+1280+slip::size==224*1024+2624);
constexpr U alternate=512*1024;
constexpr U bytes=256*slip::size;
static_assert(bytes<=alternate && bytes+alternate<=1u<<24);
struct Times {float ms[8][4][3]{};};
struct Route {U start=0,middle=0;bool late=false;};
constexpr U first(U j,U g){return j^g;}
constexpr U second(U j,U g){return g^((2*j)^(j>=2?7u:0u));}
inline double gap(double a,double b){return 2.*(a-b)/(a+b);}
inline double robust(double* v) {
    for(U i=1;i<4;i++)for(U j=0;j<i;j++)if(v[j]>v[i]){
        double tmp=v[i];v[i]=v[j];v[j]=tmp;
    }
    return v[2]<0.0 ? 0.5*(v[1]+v[2]) : 0.0;
}
inline Route choose(const Times& t,U starts,U middles){
    if((starts!=2&&starts!=4)||(middles!=1&&middles!=4))return {};
    double totals[3][4][4]{};
    for(U i=0;i<8;i++){
        U j=i/2;
        for(U g=0;g<4;g++) {
            const auto& a=t.ms[i][g];
            for(float v:a)if(!(v>0&&v<2000))return {};
            totals[0][j][first(j,g)%starts]+=a[0];
            totals[1][j][second(j,g)%middles]+=a[1];
            totals[2][j][slip::alt(i)]+=a[2];
        }
    }
    auto best=[&](U l,U count){
        double limit=-.003;
        U win=0;
        for(U test=1;test<count;test++){
            double values[4];
            for(U j=0;j<4;j++)
                values[j]=gap(totals[l][j][test],totals[l][j][0]);
            double v=robust(values);
            if(v<limit){limit=v;win=test;}
        }
        return win;
    };
    return {best(0,starts),best(1,middles),best(2,2)!=0};
}
}
