// g++ -std=c++17 -O3 memory/lintel-check.cc -o check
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
    constexpr uint64_t page=uint64_t(kRows)*4096;
    auto address=[](unsigned row, unsigned panel) {
        return uint64_t(row/384)*384*4096 + uint64_t(panel)*384*128 + (row%384)*128;
    };
    for (unsigned b=0; b<blocks; b++) {
        const unsigned rank=b%(M*N), r=rank%M, c=rank/M;
        const unsigned base=first_row(band_of<M>(b+first),steps);
        assert(base%384==0 && base==first_row(band_of<M>(b+first-rank),steps));
        int x[2]={-1,-1}, w[2]={-1,-1}, bias[2]={-1,-1};
        for (unsigned it=0; it<steps; it++) {
            Tile a=tile_at<M,N>(b+first,it,steps);
            assert(a.row<cells.size()/16 && a.col<16 && a.bank<2);
            unsigned row=base+192*a.row;
            cells.at(16*(row/192)+a.col)++;
            assert(base/16*512+12*a.row*512==row*32);
            assert((row/16+12)<=steps*99);
            for (unsigned p=0;p<32;p++) {
                uint64_t pos=uint64_t(base)*4096+act_offset_tile(p,a.row);
                assert(pos==address(row,p) && pos+192*128<=page*kPages);
                for (unsigned g=0;g<3;g++) {
                    unsigned r=row+64*g;
                    assert(pos+g*8192==page*(r/kRows)+act_offset(p,r%kRows));
                }
            }
            unsigned seen=0;
            for (unsigned t=0; t<16; t++) {
                auto tx=transfer<Head>(a,it,t);
                assert(tx.panel<32 && !(tx.panel&1));
                seen |= 1u<<(tx.panel/2);
                unsigned s=t%2;
                if(tx.x) x[s]=32*a.row+tx.panel;
                if(tx.w) w[s]=32*a.col+tx.panel;
                if(steps==kTurns && M==2) {
                    Tile firstTile=tile_at<M,N>(b+first,0,steps);
                    assert(firstTile.col==a.col && a.bank==0);
                    bias[0]=firstTile.col;
                    assert(tx.panel==transfer<Head>(firstTile,it&1,t).panel);
                    assert(tx.x && tx.w==(!it || t>=2));
                } else if(tx.bias) bias[a.bank]=a.col;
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
void image(unsigned steps) {
    std::vector<unsigned> cells(steps*132);
    Traffic t;
    grid<2,N,Head>(cells,t,steps,kMainBlocks,0);
    grid<2,4,Head>(cells,t,steps,kMidBlocks,kMainBlocks);
    grid<1,2,Head>(cells,t,steps,kSideBlocks,0);
    for(auto count:cells) assert(count==1);
    if(steps==kTurns) std::printf("N=%d head=%d tiles=%zu X %llu W %llu KiB\n",
        N,Head,cells.size(),(unsigned long long)t.x/1024,(unsigned long long)t.w/1024);
}
int main() {
    for(unsigned u=1;u<=kPages*kRows/16;u++) {
        auto s=turns(u);
        assert(s>0 && s<=kTurns && !(s%8) && u<=s*99 && u+792>s*99);
    }
    for(unsigned s=8;s<=kTurns;s+=8) {
        image<8,false>(s); image<4,false>(s);
        image<8,true>(s); image<4,true>(s);
    }
    puts("PASS 128 lengths: native and portable coverage, address, tape, bias, reuse and multicast");
}
