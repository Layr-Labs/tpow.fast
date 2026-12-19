// Run from solver root: g++ -std=c++17 -O2 memory/cantilever-check.cc -o check
// Define PARENT when compiling with the Ballastbank schedule instead.
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>
using namespace tpow_schedule;

struct Traffic { uint64_t x=0, w=0; };

template<int M, int N, bool Head>
void grid(std::vector<unsigned>& cells, Traffic& bytes, unsigned steps,
          unsigned blocks, unsigned first) {
    assert(blocks%(M*N)==0);
    for (unsigned b=0; b<blocks; b++) {
        const unsigned rank=b%(M*N), r=rank%M, c=rank/M;
        int x[2]={-1,-1}, w[2]={-1,-1}, bias[2]={-1,-1};
        for (unsigned it=0; it<steps; it++) {
            Tile a=tile_at<M,N>(b+first,it,steps);
#ifndef PARENT
            Tile actual = decode(command(a));
            assert(actual.row==a.row && actual.col==a.col && actual.phase==a.phase);
            assert(actual.bank==a.bank && actual.load_bias==a.load_bias);
            assert(actual.reuse_x==a.reuse_x && actual.reuse_w==a.reuse_w);
            assert(actual.x_evict_first==a.x_evict_first);
            a = actual;
#endif
            assert(a.row<cells.size()/16 && a.col<16 && a.bank<2);
            cells.at(16*a.row+a.col)++;
            unsigned seen=0;
            for (unsigned t=0; t<16; t++) {
                auto tx=transfer<Head>(a,it,t);
                assert(tx.panel<32 && !(tx.panel&1));
                seen |= 1u<<(tx.panel/2);
                unsigned s=t%2;
                if(tx.x) x[s]=32*a.row+tx.panel;
                if(tx.w) w[s]=32*a.col+tx.panel;
                if(tx.bias) bias[a.bank]=a.col;
                assert(x[s]==int(32*a.row+tx.panel) && w[s]==int(32*a.col+tx.panel));
                assert(tx.bytes==2*(tx.x*kXBytes+tx.w*kWBytes)+tx.bias*kBiasBytes);
                // Reconstruct the complete multicast from the source ranks.
                // Every participant must see the same source and transfer decision.
                auto ax=tile_at<M,N>(b+first-rank+r,it,steps);
                auto bw=tile_at<M,N>(b+first-rank+M*c,it,steps);
                auto xt=transfer<Head>(ax,it,t), wt=transfer<Head>(bw,it,t);
                assert(ax.row==a.row && xt.panel==tx.panel && xt.x==tx.x);
                assert(bw.col==a.col && wt.panel==tx.panel && wt.w==tx.w);
                if(c==0 && tx.x) bytes.x+=2*kXBytes;
                if(r==0 && tx.w) bytes.w+=2*kWBytes;
            }
            if(Head) x[1]=-1;  // destroyed by W5 and reduction scratch
            assert(seen==65535 && bias[a.bank]==int(a.col));
        }
    }
}

template<int N, bool Head>
void page(unsigned steps) {
    std::vector<unsigned> cells(steps*132);
    Traffic t;
    grid<2,N,Head>(cells,t,steps,kMainBlocks,0);
    grid<2,4,Head>(cells,t,steps,kMidBlocks,kMainBlocks);
#ifdef PARENT
    grid<1,2,Head>(cells,t,steps,kSideBlocks,0);
#else
    grid<2,1,Head>(cells,t,steps,kSideBlocks,0);
#endif
    for(auto count:cells) assert(count==1);
    if(steps==128) std::printf("N=%d head=%d: X %llu W %llu total %llu KiB\n",
        N,Head,(unsigned long long)t.x/1024,(unsigned long long)t.w/1024,
        (unsigned long long)(t.x+t.w)/1024);
}
int main() {
    for(unsigned s=8;s<=128;s+=8) {
        page<8,false>(s); page<8,true>(s);
        page<4,false>(s); page<4,true>(s);
    }
    puts("PASS: every tile, bias, multicast and retained panel on all 16 grid lengths");
}
