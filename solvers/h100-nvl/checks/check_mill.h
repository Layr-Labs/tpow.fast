// Compile independently as C++17. Check arithmetic, shuffle grouping,
// packed row records and both main cluster geometries.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../row_record.cuh"
#include "../window.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <random>
#include <limits>
#include <vector>
using namespace row_record;
using namespace tpow_schedule;
using L=int64_t;
constexpr U Q=0x9e3779b1u;
namespace {
U test_wire(){
    // 128-row input tiles and 192-row hidden tiles must publish to
    // exactly the same layout, regardless of the physical order.
    constexpr U n=storage/4;
    std::vector<int> who(n,-1);
    U words=0;
    for(U h:{128u,192u}){
        std::fill(who.begin(),who.end(),-1);
        for(U b=0;b<kRows;b+=h)for(U t=0;t<16;t++)for(U j=0;j<2*h;j+=4){
            U r=b+j/32*16+(j%32)/4;
            U i=address(r,t);
            assert(i<n&&who[i]==-1&&i%8==r%8);
            who[i]=int(16*r+t);++words;
        }
        for(int i:who)assert(i>=0);
        for(U b=0;b<kRows;b+=192)for(U warp=0;warp<12;warp++)for(U j=0;j<4;j++){
            U begin=address(b+16*warp,0)+32*j;
            assert(begin%32==0);
            unsigned mask=0;
            for(U l=0;l<32;l++) {
                U r=b+16*warp+l/4, t=4*j+l%4;
                U slot=address(r,l&3)+32*j;
                assert(slot>=begin&&slot<begin+32);
                mask|=1u<<(slot-begin);
                assert(int(16*r+t)==who.at(slot));
            }
            assert(mask==~0u);
        }
    }
    return words;
}
U check_forms(){
    unsigned count=0;
    std::mt19937 rng(92741);
    for(U f=0;f<4;++f) {
        const int dx=(f&1)?128:0,dw=(f&2)?128:0;
        for(int a=-128;a<128;++a)for(int w=-128;w<128;++w) {
            U src=U(uint8_t(w))*0x01010101u;
            assert(mill::encode(f,src)==U(uint8_t(w+dw))*0x01010101u);
            U v=mill::init(f,U(a*4096));
            v+=U((a+dx)*(w+dw)*4096);
            assert(v-mill::fix(f,U(w*4096))-mill::offset(f)==U(a*w*4096));
            ++count;
        }
        for(int a:{-128,127})for(int w:{-128,127})for(U steps=0;steps<=4096;++steps){
            L v=L(mill::offset(f))-L(dw)*4096*a+L(steps)*(a+dx)*(w+dw);
            assert(v>=INT32_MIN&&v<=INT32_MAX);
        }
        for(U trial=0;trial<2048;trial++){
            int sumx=0,sumw=0;L dot=0,enc=0;
            for(U k=0;k<4096;k++){
                I x=I(rng()%256)-128,w=I(rng()%256)-128;
                sumx+=x;sumw+=w;
                dot+=x*w;enc+=(x+dx)*(w+dw);
            }
            U b=rng();
            for(U l=0;l<6;l++) {
                bool inner=(l>0&&l<5);
                U v=mill::base(f,b,l);
                if(inner)v-=mill::fix(f,U(sumw))*Q;
                v+=(inner?mill::init(f,U(sumx))+U(enc):U(dot))*Q;
                U ref=(U(dot)+b)*Q;
                if(dx&&l<4)ref^=0x80000000u;
                assert(v==ref);++count;
            }
        }
    }
    return count;
}
U check_choice(){
    U tests=0,order[4][4]{},pairs[4][4]{};
    for(U r=0;r<4;++r){
        U seen=0;
        for(U j=0;j<4;j++){
            U i=8*r+j,f=mill::order(i);
            assert(f<4&&f==mill::order(8*r+7-j)); ++order[j][f];seen|=1u<<f;
            if(j)++pairs[mill::order(i-1)][f];
        }
        assert(seen==15);
    }
    for(U i=0;i<4;i++)for(U j=0;j<4;j++){
        assert(order[i][j]==1 && pairs[i][j]==U(i!=j));
    }
    auto example=[](U win,U wins,double gain,double tilt) {
        mill::Times t;
        for(U i=0;i<32;i++) {
            U f=mill::order(i),mask=mill::pattern(i);
            assert((mask==5||mask==2) && (mask^mill::pattern(i^7))==7);
            t.part[i][0]=0.24f; t.part[i][4]=5.21f;
            for(U j=0;j<3;j++){
                U m=f+4*((mask>>j)&1u);
                double work=5.+0.03*j+tilt*(int(i)*5+int(j));
                if(m==win && i/8<wins)work-=gain;
                t.part[i][j+1]=float(work);
            }
        }
        return t;
    };
    for(U win=0;win<8;win++)for(int slope=-3;slope<=3;slope++) {
        auto t=example(win,4,.1,.001*slope);
        assert(mill::choose(t,0)==win);++tests;
        for(U j=0;j<32;j++) {
            assert(mill::choose(t,1u<<j)==0);++tests;
            for(int k=0;k<5;k++) {
                for(float f:{-1.f,0.f,1001.f,std::numeric_limits<float>::quiet_NaN(),std::numeric_limits<float>::infinity()}) {
                    auto v=t;v.part[j][k]=f;assert(mill::choose(v,0)==0);++tests;
                }
                auto v=t;v.part[j][k]+=1.5f;
                assert(mill::choose(v,0)==win);++tests;
            }
        }
    }
    for(U win=1;win<8;win++)for(U wins=0;wins<=4;wins++) {
        assert(mill::choose(example(win,wins,.2,0.),0)==(wins>=3?win:0));++tests;
        assert(mill::choose(example(win,wins,.008,0.),0)==0);++tests;
    }
    return tests;
}
void check_roll(){
    unsigned histogram[4][2][2]{},tests=0;
    int shift[4]{};
    for(U i=0;i<32;i++){
        const U f=mill::order(i);
        bool on=mill::alternate(i);
        histogram[f][on][mill::outer(i)]++;
        assert(mill::order(i^7)==f&&on!=mill::alternate(i^7));
        assert(mill::outer(i)!=mill::outer(i^7));
        shift[f]+=on?int(i):-int(i);
    }
    for(U f=0;f<4;f++){
        assert(!shift[f]);
        for(U a=0;a<2;a++)for(U b=0;b<2;b++)assert(histogram[f][a][b]==2);
        for(U w=0;w<4;w++)for(int slope=-2;slope<=2;slope++){
            mill::Times t;
            for(U i=0;i<32;i++){
                for(auto& y:t.part[i])y=1.f;
                const float delta=(mill::order(i)==w?-.012f:.012f);
                t.part[i][4]=5.f*(1.f+.0001f*slope*i+(mill::alternate(i)?delta:0));
            }
            assert(mill::roll(t,0,f)==(w==f));++tests;
            for(U i=0;i<32;i++){
                assert(!mill::roll(t,1u<<i,f));++tests;
                for(int j=0;j<5;j++){
                    for(float x:{0.f,-1.f,1000.f,std::numeric_limits<float>::infinity(),std::numeric_limits<float>::quiet_NaN()}){
                        auto p=t;p.part[i][j]=x;
                        assert(!mill::roll(p,0,f));++tests;
                    }
                }
            }
        }
    }
    printf("PASS %u head comparisons and all 16 joint assignment counts\n",tests);
}
U padding(){
    unsigned tests=0;
    constexpr uint64_t limit=uint64_t(1)<<59;
    constexpr U span=kRows/16;
    for(U n=1;n<=4*span;++n){
        const uint64_t first=(limit-n)*32;
        U grids=(n+span-1)/span;
        assert(grids>=1&&grids<=4);
        U valid=n*32, padded=grids*span*32;
        assert(valid<=padded && padded<=4*span*32);
        for(U g=0;g<grids;g++) {
            U begin=g*kRows*2;
            assert(begin<valid && begin+2*kRows<=padded);
            for(U i:{begin,std::min(valid,begin+2*kRows)-1,begin+2*kRows-1}){
                if(i<valid) {
                    assert(first+i>=first);
                    if(i==valid-1)assert(first+i==UINT64_MAX);
                }else assert(g+1==grids);
            }
            ++tests;
        }
    }
    return tests;
}
}
int main(){
    check_roll();
    auto words=test_wire(),forms=check_forms(),cases=check_choice(),tails=padding();
    std::printf("PASS %u record words, %u arithmetic cases, %u selection tests, %u grid intervals\n",words,forms,cases,tails);
}
