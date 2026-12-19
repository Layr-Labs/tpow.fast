// Host replay of the fused solver address schedule. Compile as C++17.
#include "../cistern.cuh"
#include <cassert>
#include <cstdio>
#include <vector>
#include <set>
using namespace tpow_schedule;
struct Replay {
    std::set<unsigned> slots;
    std::vector<unsigned> visits;
    unsigned steps, rows;
    unsigned long long x=0,w=0;
    explicit Replay(unsigned steps):steps(steps),rows(steps*132/16) { visits.resize(rows*32); }
    template<unsigned M,unsigned N>
    void run(unsigned base,unsigned limit) {
        for(unsigned cluster=base;cluster<limit;cluster+=M*N){
            unsigned contents[M][16]={};
            unsigned xcache[M*N][2]={};
            for(unsigned it=0;it<steps*2;++it){
                unsigned xf[M][16]={},wf[N][16]={};
                for(unsigned id=0;id<M*N;++id){
                    auto turn=cistern::turn<M,N>(cluster+id,it,steps);
                    auto tile=turn.tile();
                    unsigned r=id%M,c=id/M;
                    assert(turn.row<rows && turn.col<16 && turn.slot<cistern::portable_rows);
                    if(it==0 && !c) assert(slots.insert(turn.slot).second);
                    assert(turn.first==(it%(16/N)==0) && tile.bank==it%2);
                    assert(turn.consume==(it/(16/N)%2!=0));
                    assert(++visits[turn.row*32+turn.col+turn.consume*16]==1);
                    if(turn.consume) {
                        for(auto a:contents[r]) assert(a==turn.row+1);
                        assert(turn.input()==turn.slot && turn.output()==turn.row);
                    } else {
                        contents[r][turn.col]=turn.row+1;
                        assert(turn.input()==turn.row && turn.output()==turn.slot);
                    }
                    unsigned seen=0;
                    for(unsigned t=0;t<16;++t){
                        auto tx=transfer<false>(tile,it,t);
                        assert(tx.w && tx.bias==(t==2) && tx.panel%2==0 && tx.panel<32);
                        auto& k=xcache[id][t%2];
                        unsigned addr=act_offset_tile(tx.panel,tile.row);
                        assert(addr==act_offset(tx.panel,tile.row*192));
                        if(tx.x) {k=addr; x+=2*kXBytes/N;} else assert(k==addr && !turn.first && t<2);
                        w+=2*kWBytes/M;
                        assert(tx.bytes==2*kWBytes+2*kXBytes*tx.x+kBiasBytes*tx.bias);
                        unsigned a=1+addr,b=1+turn.col*32+tx.panel;
                        if(c) assert(xf[r][t]==a);
                        if(r) assert(wf[c][t]==b);
                        xf[r][t]=a; wf[c][t]=b;
                        seen|=3u<<tx.panel;
                    }
                    assert(seen==~0u);
                }
            }
        }
    }
    void check(bool portable) {
        if(portable)run<2,4>(0,112);else run<2,8>(0,112);
        run<2,4>(112,120);run<1,2>(0,12);
        for(unsigned i:visits)assert(i==1);
        assert(slots.size()==(portable ? cistern::portable_rows : cistern::live_rows));
        if(steps==128)printf("%s: %u tiles, %zu live strips, %llu X and %llu W source bytes\n",portable?"portable":"native",(unsigned)visits.size(),slots.size(),x,w);
    }
};
int main() {
    for(unsigned s=8;s<=kTilesPerBlock;s+=8)for(bool p:{false,true})Replay(s).check(p);
    puts("Cistern row, channel, handoff and transfer coverage OK");
}
