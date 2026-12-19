// g++ -O2 -std=c++17 memory/capstan-check.cc -o /tmp/capstan-check
// Verify the complete final-grid map used by all four hidden products.
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace tpow_schedule;
template<int M,int N,bool Head>
void trace(std::vector<unsigned>& counts,unsigned width,unsigned bid,unsigned extent) {
    for(unsigned b=0;b<width;++b) {
        unsigned base=bid+b;
        unsigned loops=active_turns<M,N>(b,extent);
        assert(loops==active_turns<M,N>(b/(M*N)*(M*N),extent));
        unsigned x[2]={},w[2]={},xp[2]={},wp[2]={},bias[2]={};
        for(unsigned it=0;it<loops;++it) {
            auto a=tile_at<M,N>(base,it,extent);
            assert(a.row<counts.size()/16 && a.col<16 && a.bank<2);
            ++counts[16*a.row+a.col];
            unsigned mask=0;
            for(unsigned t=0;t<16;++t) {
                auto tx=transfer<Head>(a,it,t);
                unsigned s=t&1;
                assert(!(tx.panel&1) && tx.panel<32);
                mask|=1u<<(tx.panel/2);
                if(tx.bias) bias[a.bank]=a.col+1;
                if(tx.x) { x[s]=a.row+1; xp[s]=tx.panel; }
                if(tx.w) { w[s]=a.col+1; wp[s]=tx.panel; }
                assert(x[s]==a.row+1 && xp[s]==tx.panel);
                assert(w[s]==a.col+1 && wp[s]==tx.panel);
            }
            assert(mask==65535 && bias[a.bank]==a.col+1);
            if(Head) x[1]=0;
        }
    }
}
template<int N,bool Head> void replay(unsigned q) {
    std::vector<unsigned> seen(16*row_tiles(q));
    trace<2,N,Head>(seen,kMainBlocks,0,q);
    trace<2,4,Head>(seen,kMidBlocks,kMainBlocks,q);
    trace<1,2,Head>(seen,kSideBlocks,0,q);
    for(unsigned n:seen) assert(n==1);
}
int main() {
    // Every possible last bundle, including removal of entire pages
    // by the second snapshot. Adjacent inequalities imply containment
    // for every smaller prefix with the same starting counter.
    constexpr unsigned page=kRows/16;
    assert(bundle_rows(0)==0);
    for(unsigned n=1;n<=8*page;++n) {
        const unsigned span=bundle_rows(n);
        const unsigned pages=(n+page-1)/page;
        const unsigned last=n-(pages-1)*page;
        assert(span>=bundle_rows(n-1) && span<=pages*kRows);
        assert(span>=(pages-1)*kRows+192*row_tiles(drain_turns(last)));
        assert(span%128==0);
    }
    for(unsigned left=1;left<=8*page+65536;++left) {
        const unsigned start=left>8*page ? left-8*page : 0;
        assert(prefix_units(left,start)<=8*page);
        if(start) assert(prefix_units(left,start-1)>8*page);
        for(unsigned done:{start,start+1,65536u}) {
            if(done>65536) continue;
            unsigned prefix=prefix_units(left,done);
            assert(prefix<=prefix_units(left,start));
            assert(prefix+(left<done?left:done)==left);
        }
    }
    for(unsigned n=1;n<=kRows/16;++n) {
        unsigned q=drain_turns(n);
        assert(q && q<=128 && 12*row_tiles(q)>=n && 12*row_tiles(q-1)<n);
        assert(embed_rows(q)>=192*row_tiles(q) && embed_rows(q)%128==0 && embed_rows(q)<=kRows);
        assert(q<=8*((n+791)/792));
    }
    for(unsigned q=1;q<=128;++q) {
        replay<4,true>(q);replay<8,true>(q);replay<4,false>(q);replay<8,false>(q);
    }
    puts("PASS 101376 embedded lengths, 166912 pending counts, 128 grids x 2 cluster modes x 2 epilogues, exact coverage + retained planes");
}
