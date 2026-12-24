// Host replay of the rank-three weight copy, including all 4 KiB
// sectors of each preswizzled panel and both choices on each page.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>
#include <algorithm>
using namespace tpow_schedule;
using W = WeightFan;

static void check(unsigned swap, unsigned pattern) {
    std::vector<unsigned> storage(W::bytes/16u);
    uint16_t starts[W::blocks]{};
    unsigned order[64]{};
    for (unsigned q=0; q<64; ++q)
        order[q] = pattern<2 ? pattern : (__builtin_parity(q) ^ (pattern & 1u));
    for (unsigned i=0; i<W::blocks; ++i) {
        const unsigned p = (i >> 4) & 31u, c = i & 15u;
        const unsigned consumer = swap ^ (i >> 9u);
        assert(W::page(p,c)==(i&511u)/8);
        const unsigned b = W::origin(p,c,consumer,order[W::page(p,c)]);
        assert(b < 32768);
        starts[i]=uint16_t(b);
    }
    // Replay the scatter kernel, with a different tag for every vector
    // of both matrices. No overlapping cache sectors or holes inside a tile.
    for (unsigned k=0;k<8192*256;++k) {
        const unsigned word = W::vector(starts[k>>11],k&2047u);
        assert(word<storage.size() && storage[word]==0);
        storage[word]=k+1;
    }
    // In the descriptor the two rows have 256 uint64_t each. Independent
    // address and byte count from strides, box dimensions and steps.
    for (unsigned m=0;m<2;++m)
        for (unsigned p=0;p<32;++p)
            for (unsigned c=0;c<16;++c) {
                unsigned b = starts[m*512+p*16+c];
                unsigned y=W::y(b), z=W::z(b);
                const unsigned height=W::period==40 ? 16u : 4u;
                assert(y+1<height && z+35<65536u/height);
                unsigned count=0;
                for (unsigned t=0;t<40;t+=5) for (unsigned r=0;r<2;++r) {
                    const unsigned offset=(z+t)*(height*2048u)+(y+r)*2048u;
                    const unsigned page=offset>>21;
                    assert(page==W::page(p,c));
                    unsigned half = order[page]^__builtin_parity(offset & 0x0ab000u);
                    assert(half==(swap^m));
                    for(unsigned u=0;u<256;u+=2) {
                        unsigned i=offset/16u+u/2;
                        unsigned source = ((m*32u+p)*4096u+c*256u)*8u+count;
                        assert(i<storage.size() && storage[i]==source+1);
                        ++count;
                    }
                }
                assert(16*count==kWBytes);
            }
    // At the turn L4 continues to take two halves from the ordinary
    // panel-major matrix. At each step verify the same split order.
    for (unsigned iter=0;iter<2;++iter)
        for (unsigned t=0;t<16;++t) {
            Tile tile={0,0,0,0,true,false,false,true};
            const unsigned p=transfer<true>(tile,iter,t).panel;
            assert(!(p&1u) && p+1<32);
            for (unsigned c=0;c<16;++c)
                for(unsigned sub=0;sub<2;++sub)
                    for (unsigned half=0;half<2;++half) {
                        unsigned base=starts[512+(p+sub)*16+c];
                        unsigned ref=((p+sub)*4096+c*256)*128+half*16384;
                        for(unsigned u=0;u<1024;++u) {
                            unsigned idx=W::vector(base,1024*half+u);
                            assert(storage[idx] == (1u<<20)+ref/16+u+1);
                        }
                    }
        }
}

int main() {
    static_assert(W::bytes==size_t(128)<<20);
    for(unsigned swap=0;swap<2;++swap)
        for (unsigned pattern=0;pattern<4;++pattern) check(swap,pattern);
    for(unsigned gap=0;gap<WeightPool::page;++gap) {
        const size_t pad=WeightPool::align_pad(gap);
        assert((gap+pad)%WeightPool::page==0);
        assert(pad+W::bytes<=W::bytes+WeightPool::page-1);
    }
    std::printf("Closing weights, 8 placements, 16777216 vectors, 2097152 alignment residues OK\n");
}
