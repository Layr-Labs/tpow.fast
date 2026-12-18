#pragma once
#include <stdint.h>
#include <initializer_list>
#ifdef __CUDACC__
#define ML_HD __host__ __device__ __forceinline__
#else
#define ML_HD inline
#endif
namespace mill {
using U=uint32_t;
ML_HD constexpr bool xs(U f){return !(f&1);}
ML_HD constexpr bool ws(U f){return !(f&2);}
// The origin precedes the signed row correction. The extra constant
// 4096*128*128 of mode three belongs to the scaled bias via fix().
ML_HD constexpr U offset(U f){
    return f==0?1376256u:f==1?0x55d000u:f==2?0x2a8000u:0x3f41000u;
}
ML_HD constexpr U init(U f,U sx) {
    return offset(f)-(ws(f)?0u:128u*sx);
}
ML_HD constexpr U fix(U f,U sw) {
    return (xs(f)?0u:128u*sw)+(f==3?(1u<<26):0u);
}
ML_HD constexpr U encode(U f,U w) {return ws(f)?w:w^0x80808080u;}
ML_HD constexpr U base(U f,U v,unsigned layer) {
    U off=layer>0&&layer<5?offset(f):0;
    return ((v-off)*0x9e3779b1u) + ((!xs(f)&&layer<4)?0x80000000u:0);
}
static_assert((uint64_t(1)<<26)+4096ull*255*255+4096ull*128*128 < (1ull<<31));

// Four Williams rows. Repeat each row in reverse immediately, pairing
// measurements equidistant from its center to remove local linear drift.
constexpr U rounds=32;
constexpr U order(U i) {
    U j=i%8;
    if(j>=4)j=7-j;
    return ((i/8)+(j<2?j:5-j))%4;
}
struct Times {float part[rounds][5]{};};
// At the mirrored position the two paths trade the outside layers
// for the middle layer. Reverse the starting order after two rounds.
constexpr bool outer(U i) {return ((i%8<4) != bool((i/16)&1));}
constexpr unsigned pattern(U i) {return outer(i)?5u:2u;}
inline void sort_pair(double &x,double &y) {
    if(x>y){double v=x;x=y;y=v;}
}
// The signed time displacements in a group sum to -7 + 5 + 3 - 1.
// For a given format, each absolute displacement occurs once as well.
constexpr bool alternate(U i) {
    return (0x69u>>(i&7))&1;
}
inline double middle(double* q) {
    sort_pair(q[0],q[1]); sort_pair(q[2],q[3]);
    sort_pair(q[0],q[2]); sort_pair(q[1],q[3]);
    sort_pair(q[1],q[2]);
    return .5*(q[1]+q[2]);
}
// Ask for a strong head win on the chosen arithmetic alone, or
// consistent evidence across the four arithmetic choices.
inline bool roll(const Times& t,U mismatch,U f) {
    if(mismatch || f>=4)return false;
    double local[4]{},pool[4]{};
    for(U r=0;r<4;r++){
        for(U k=0;k<4;k++) {
            U i=8*r+k;
            for(U j:{i,i^7})for(float x:t.part[j])if(!(x>0 && x<1000))return false;
            U m=alternate(i)?i:(i^7);
            double a=t.part[m][4],b=t.part[m^7][4];
            double change=2*(a-b)/(a+b);
            pool[r]+=change*.25;
            if(order(i)==f)local[r]=change;
        }
    }
    double own=middle(local),all=middle(pool);
    return (local[2]<0 && own<-.005) ||
           (local[1]<0 && own<-.001 && pool[2]<0 && all<-.0025);
}
// Low two bits specify the arithmetic, bit two the split update.
inline U choose(const Times& t,U mismatch) {
    if(mismatch)return 0;
    double delta[8][4]{};
    for(U r=0;r<4;r++) {
        double total[8]{},mean=0.;
        for(U j=0;j<8;j++){
            U i=8*r+j,f=order(i);
            const auto v=t.part[i];
            for(U k=0;k<5;k++)if(!(v[k]>0.f && v[k]<1000.f))return 0;
            double fixed=double(v[0])+v[4];
            double ends=fixed+1.5*(double(v[1])+v[3]);
            double inner=fixed+3.*v[2];
            total[f+4*outer(i)] += ends*0.5;
            total[f+4*!outer(i)] += inner*0.5;
            mean+=(ends+inner)/16.;
        }
        for(U m=1;m<8;m++)delta[m][r]=(total[m]-total[0])/mean;
    }
    double best=-.003;
    U win=0;
    for(U m=1;m<8;m++){
        auto q=delta[m];
        sort_pair(q[0],q[1]); sort_pair(q[2],q[3]);
        sort_pair(q[0],q[2]); sort_pair(q[1],q[3]);
        sort_pair(q[1],q[2]);
        double central=(q[1]+q[2])*0.5;
        if(q[2]<0. && central<best) {win=m;best=central;}
    }
    return win;
}
}
#undef ML_HD
