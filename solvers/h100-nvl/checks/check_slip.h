// Independent W0 packet layouts for register-source and warp-only
// multiplication. Check every byte in both, including scaled biases.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../sill.h"
#include <cstring>
#include <algorithm>
#include <cassert>
#include <cstdio>
namespace m=slip;
using U=unsigned;
constexpr U records=256;
constexpr U N=256*m::size;
alignas(64) static U check[N],wordSeen[N];
constexpr U ref(U p) {return p/64*64+(p/2%8)*8+2*(p/16%4)+p%2;}
void weight(bool warp){
    std::memset(wordSeen,0,sizeof(wordSeen));
    for(U i=0;i<16384;i++){
        U row=m::source(i/4),p=warp?sill::warp_offset(i):m::address(i);
        assert(row<4096 && p%16==0 && p<N);
        for(U j=0;j<16;j++){
            U col=warp||(i&2) ? 16*(i&2)+8*(i&1)+16*(j/4%2)+4*(j/8)+(j%4) : 16*(i&1)+j;
            assert(col<64 && !wordSeen[p+j]++);
            check[p+j]=row*64+col;
        }
        if(i<4096){
            U a=m::bid(i);assert(a%4==0 && a<N);
            for(U j=0;j<4;j++){
                assert(!wordSeen[a+j]++);
                check[a+j]=4096*64+4*m::source(i)+j;
            }
        }
    }
    for(U i=0;i<N;i++)assert(wordSeen[i]==1);
    for(U j=0;j<records;j++)for(U p=0;p<16;p++){
        U packed=32*(j/2)+8*(p%8/2)+4*(j%2)+2*(p/8)+p%2;
        U row=ref(packed);assert(m::source(j*16+p)==row);
        for(U k=0;k<64;k++) {
            U a=p*32+(k%32);
            U o=k<32&&!warp ? (a^(a/128%2*16)) : 512*(k/32)+8*(p*4+(k%16)/4)+4*(k%32/16)+k%4;
            assert(check[j*1088+o]==64*row+k);
        }
        for(U k=0;k<4;k++)assert(check[j*1088+1024+p*4+k]==4096*64+4*row+k);
    }
}
void source(){
    U raw[1024]{},seen[1024]{};
    for(U q=0;q<128;q++)for(U i=0;i<8;i++){
        U p=m::sm(m::pack(q,i));
        assert(p<1024 && !seen[p]++);
        raw[p]=8*q+i;
    }
    for(U t=0;t<4;t++)for(U j=0;j<2;j++)for(U lane=0;lane<32;lane++)for(U i=0;i<4;i++){
        U row=t*16+lane/4+(i&1)*8;
        U p=t*256+j*128+lane*4+i;
        assert(raw[m::sm(p)]==16*row+8*j+lane%4+4*(i/2));
    }
}
int main(){
    weight(false);weight(true);source();
    for(U n=0;n<=m::chunk;n++)assert(m::grids(n)==n/12672+(n%12672!=0));
    // All slices of reserved storage beyond the K256 panels are
    // disjoint. The final 64 bytes of the allowance are unused.
    U pad[3072]{};
    auto occupy=[&](U offset,U count){
        assert(offset%16==0&&count%16==0&&offset+count<=sill::smem-229376);
        for(U i=0;i<count;i++)assert(!pad[offset+i]++);
    };
    occupy(0,32);
    occupy(m::sw-229376,1088);
    occupy(m::sw+1280-229376,1088);
    occupy(64,192);occupy(1344,192);occupy(2624,384);
    printf("PASS %u packet bytes, 1024 PRG words, %u lengths and %u shared bytes\n",2*N,m::chunk+1,sill::smem);
}
