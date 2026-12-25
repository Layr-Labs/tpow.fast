// Host replay for the two-dimensional 34-sector stride.
#ifdef NDEBUG
#error Run the model with assertions
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <array>
using namespace tpow_schedule;
using L = LocalPair;
static_assert(L::width==68u*256 && L::rows==4096);
static_assert(size_t(L::width)*L::rows*8u==size_t(L::pages)*L::page_size);

static void pages() {
    unsigned used[L::pages]{};
    for (unsigned p=0; p<32; p+=2)
        for (unsigned c=0; c<16; ++c) {
            unsigned i=L::index(p,c);
            assert(i<256 && i==(p/2)*16+c);
            unsigned page=L::page(i);
            assert(page<L::pages && !used[page]);
            ++used[page];
            assert(page==(p/2)*17+c);
        }
    for (unsigned i=0;i<L::pages;++i) assert(used[i]==unsigned(i%17!=16));
}

static unsigned image(unsigned bit) {
    unsigned count=0;
    for (unsigned i=0; i<256; ++i) {
        const unsigned p=2*(i/16), c=i%16;
        const unsigned page=L::page(i);
        const unsigned first=L::first(i,bit);
        assert((first>>16u)==L::y(p,c));
        // Only 128 KiB per page are active. Use sector number
        // inside each of the 16 pairs of sectors for compact tags.
        unsigned tags[16][512]{};
        for (unsigned layer=0; layer<2; ++layer) for (unsigned m=0;m<2;++m)
            for (unsigned v=0;v<2048;++v) {
                unsigned pos=L::vector(p+m,c,layer,first,v);
                assert(pos*16u/L::page_size==page);
                const unsigned sec=(pos/256u)%512u;
                assert(sec==34*(v/128)+(bit^layer));
                assert((unsigned(__builtin_parity(sec&0xabu))^bit)==layer);
                assert(pos%256==128*m+v%128);
                unsigned& tag=tags[sec/34][pos%512];
                assert(!tag);
                tag=1+v+2048*(m+2*layer);
            }
        for (unsigned layer=0;layer<2;++layer) for (unsigned member=0;member<2;++member) {
            unsigned x=L::x(first,member,layer), y=first>>16u;
            assert(x+256u<=L::width && y+16u<=L::rows);
            for (unsigned a=0;a<16;++a) for (unsigned b=0;b<128;++b) {
                unsigned pos=((y+a)*L::width+x)/2+b;
                assert(pos*16u/L::page_size==page);
                assert(tags[a][pos%512]==1+128*a+b+2048*(member+2*layer));
                assert(pos==L::vector(p+member,c,layer,first,128*a+b));
                ++count;
            }
        }
    }
    return count;
}

// Both layouts are active for the whole run. Check the physical
// sector identities separately from the tensor coordinate formulas.
static unsigned joint(unsigned bit) {
    unsigned reads=0;
    for (unsigned i=0; i<256; ++i) {
        const unsigned p=2*(i/16), c=i%16;
        const unsigned page=L::page(i);
        const unsigned first=L::opening(i,bit);
        unsigned owner[512]{};
        for (unsigned layer=0; layer<2; ++layer) {
            for (unsigned j=0; j<16; ++j) {
                unsigned v=L::vector(p,c,layer,L::first(i,bit),j*128);
                assert(v/256u/512u==page);
                auto& slot=owner[v/256u%512u];
                assert(!slot);
                slot=1;
            }
        }
        for (unsigned layer=0;layer<2;++layer) {
            for (unsigned m=0;m<2;++m) {
                const unsigned x=L::x(first,m,layer), y=first>>16u;
                assert(x+256<=L::front_width && y+16<=L::front_rows);
                for (unsigned j=0;j<16;++j) {
                    const unsigned pos=((y+j)*L::front_width+x)/2u;
                    const unsigned sec=(pos/256u)%512u;
                    assert(pos*16u/L::page_size==page && pos%256u==m*128);
                    assert(sec==30u*(j+1)+(bit^layer));
                    assert((unsigned(__builtin_parity(sec&0xabu))^bit)==layer);
                    assert(owner[sec]==(m?2u:0u));
                    owner[sec]=2+m;
                    for (unsigned q=0;q<128;++q) {
                        unsigned idx=L::front_vector(m,layer,first,j*128+q);
                        assert(idx==pos+q && idx*16u/L::page_size==page);
                        ++reads;
                    }
                }
            }
        }
        unsigned front=0, back=0;
        for (unsigned o:owner) {
            front+=o==3;
            back+=o==1;
        }
        assert(front==32 && back==32);
    }
    return reads;
}

int main() {
    std::printf("W1/W2 independent from W3/W4, %u vectors OK\n",joint(0)+joint(1));
    pages();
    unsigned total=image(0)+image(1);
    // Cold and warm variants of both panel walks.
    unsigned seen=0;
    for (unsigned odd=0;odd<2;++odd) for (unsigned head=0;head<2;++head)
        for (unsigned active=0;active<2;++active) {
            unsigned live[2][2]{};
            Tile tile{0,0,0,0,true,active!=0,false,true};
            for (unsigned t=0;t<16;++t) {
                auto tx=head ? transfer<true>(tile,odd,t) : transfer<false>(tile,odd,t);
                unsigned p=tx.panel^(head?30u:0u);
                assert(!(p&1u) && p<32);
                if (!tx.w) {
                    const unsigned prev=transfer<false>(tile,odd^1u,14+t).panel^(head?30u:0u);
                    assert(p==prev);
                }
                for (unsigned a=0;a<2;++a) live[t&1][a]=p+a;
                ++seen;
            }
            assert(live[0][0]+1==live[0][1] && live[1][0]+1==live[1][1]);
        }
    std::printf("W3/W4, 256 pages, %u vectors and %u visits OK\n",total,seen);
}
