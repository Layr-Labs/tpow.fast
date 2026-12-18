#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../geometry.cuh"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace weft;
namespace {
long long transfers=0, releases=0, cuts=0, bytes=0;
template<unsigned C> void check(){
    using D=Distribution<C>;
    std::vector<unsigned char> seen((kRows/64)*64);
    for(unsigned b=0;b<120;++b) {
        unsigned rank=b%C, n=D::fan(b);
        unsigned zeros=0;
        for(unsigned p=0;p<32;++p){
            unsigned z=b-rank+p;
            assert(D::peer(b,p)==(p<C && (blockrow(b)==blockrow(z) || b/2==z/2)));
            if(D::peer(b,p))++zeros;
        }
        assert(zeros==n+1);
        unsigned last[2][2]{};
        for(unsigned seq=0;seq<2048;++seq) {
            unsigned it=seq/16,t=seq%16;
            assert(fresh(seq)==(it==0 || t>=2));
            auto cur=tile(b,it);
            if(t==0){
                for(unsigned i=0;i<4;++i)for(unsigned j=0;j<3;++j)
                    assert(seen[(cur.row/64+i)*64+cur.col/64+j]++==0);
            }
            unsigned shift=b<96?10*(b/32):10*((b-96)/8);
            unsigned panel=(shift+2*(t^(it%2*14)))%32;
            unsigned c=word(b,seq%32);
            assert(input(c,seq)==act_offset(panel,cur.row));
            unsigned offset=0, cov=0, wh=0;
            for(unsigned p=0;p<C;++p){
                unsigned z=b-rank+p;auto other=tile(z,it);
                if(other.row==cur.row){
                    assert((D::mask(z)>>rank)&1);
                    unsigned j=D::start(z), len=D::length(z);
                    unsigned chunk=D::which(z)/8192;
                    assert(j<2 && (len==8192 || len==16384) && chunk+len/8192<=4);
                    unsigned bits=((1u<<(len/8192))-1)<<(j*4+chunk);
                    assert(!(bits&cov)); cov|=bits;
                    auto real=input(word(z,seq%32),seq)+j*kActStride+D::which(z);
                    assert(real==act_offset(panel+j,cur.row+chunk*64));
                    offset+=len;++transfers;
                } else assert(!((D::mask(z)>>rank)&1));
                if(b/2==z/2){assert(other.col==cur.col);
                    unsigned j=z&1;
                    unsigned expected=plane*(panel+j)+cur.col*128;
                    assert(expected==weight(word(z,seq%32)));
                    if(!fresh(seq)){assert(last[t%2][j]==expected);++cuts;}
                    else {last[t%2][j]=expected;offset+=wbytes;++transfers;}
                    wh|=1u<<j;
                }
            }
            assert(wh==3 && cov==255);
            assert(offset+(seq==0?768:0)==credit(seq));
            bytes+=credit(seq);releases+=zeros;
        }
    }
    for(unsigned r=0;r<kRows/64;++r)for(unsigned c=0;c<64;++c)
        assert(seen[64*r+c]==(r<3072 && c<60));
}
}
int main(){
    check<8>();check<16>();
    std::printf("PASS %lld X and W deliveries, %lld releases, %lld retained slots, %lld bytes\n",
        transfers,releases,cuts,bytes);
}
