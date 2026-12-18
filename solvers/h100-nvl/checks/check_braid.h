// Offline C++17 test of the selector on exact choices, drift and faults.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../braid.h"
#include <cmath>
#include <cstdio>
#include <cassert>
#include <limits>
using namespace braid;
void expect(Route v,Mode x,Mode h,bool bridge) {
    assert(v.inner==x && v.last==h && v.bridge==bridge);
}
int main() {
    unsigned count[3][3]{}, follows[3][3]{}, positions[3]{};
    for(unsigned r=0;r<rounds;r++) {
        unsigned seen=0, mask=0;
        for(unsigned j=0;j<3;j++){
            auto m=stage(r,j);
            assert(m<=Mixed);
            seen|=1u<<m; count[j][m]++;
            mask|=1u<<edge((r/3)*3+j);
        }
        assert(seen==7 && edge(r)<3 && mask==7);
        ++follows[stage(r,2)][edge(r)];
        positions[edge(r)]+=r;
        expect(plan(r),Basic,edge(r)?Early:Basic,edge(r)==2);
    }
    for(auto& row:count) for(auto c:row) assert(c==3);
    for(auto& row:follows) for(auto c:row) assert(c==1);
    for(auto c:positions) assert(c==12);
    unsigned cases=0;
    constexpr float nan=std::numeric_limits<float>::quiet_NaN();
    constexpr float inf=std::numeric_limits<float>::infinity();
    for(Mode x:{Basic,Early,Mixed}) for(Mode h:{Basic,Early}) for(bool b:{true,false}) {
        for(int drift=-10;drift<=10;drift++) {
            Times t;
            for(unsigned r=0;r<rounds;r++) for(unsigned j=0;j<4;j++){
                float base=5.f+0.0002f*float(drift)*float(4*r+j);
                float speed=j==3 ? (edge(r)==2?(b?0.16f:0.f):(edge(r)==h?0.08f:0.f))
                                 : (stage(r,j)==x?0.08f:0.f);
                t.ms[r][j]=base-speed;
            }
            expect(choose(t,0),x,h,b); cases++;
            for(unsigned i=1;i<512;i++) {expect(choose(t,i),Basic,Basic,false); cases++;}
            for(unsigned r=0;r<rounds;r++) for(unsigned j=0;j<4;j++) {
                for(float bad:{0.f,-1.f,nan,inf,1000.f}) {
                    auto u=t; u.ms[r][j]=bad;
                    expect(choose(u,0),Basic,Basic,false); cases++;
                }
                for(float outlier:{1.f,80.f}) {
                    auto u=t; u.ms[r][j]=outlier;
                    expect(choose(u,0),x,h,b); cases++;
                }
            }
        }
    }
    for(int i=0;i<56;i++) {
        Times t;
        for(unsigned r=0;r<rounds;r++) for(unsigned j=0;j<4;j++)
            t.ms[r][j]=5.f-((j==3?edge(r)==2:stage(r,j)==Early)?0.0005f*float(i):0.f);
        if(i!=20&&i!=50) { expect(choose(t,0),i>20?Early:Basic,Basic,i>50); cases++; }
    }
    std::printf("PASS %u selector cases, Latin orders, all outcomes, faults and outliers\n",cases);
}
