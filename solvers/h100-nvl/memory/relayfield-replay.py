"""CPU replay of the new native transport and full solver KATs; no GPU timing."""
from pathlib import Path
import subprocess, tempfile

solver = Path(__file__).resolve().parents[1]
root = solver.parents[1]
source = (root/'tools/cuda-host-test/host_test.cu').read_text()
check = r'''
#include "relayfield.cuh"
#include "wire_layout.h"
#include "ballast.cuh"
#include <cassert>

// Replay actual CTA posts, matching every 2 KiB interval to its original
// global address on the receiving CTA, even when a weight is NOT posted.
static int seq[112][2][32];
static void replay() {
    using namespace relayfield;
    constexpr unsigned granule = 2048;
    struct Tag { unsigned offset; bool weight; } memory[2*field/granule];
    uint64_t deposits=0;
    for(unsigned bid=0;bid<112;++bid) {
        for(auto& v:memory) v={skip,false};
        for(unsigned it=0;it<128;++it) {
            const auto tile=tpow_schedule::tile_at<2,8>(bid,it);
            unsigned seen=0,n=0;
            for(unsigned t=0;t<waves;++t) {
                bool written[2*field/granule]={};
                unsigned bytes=0;
                auto send=[&](unsigned src,unsigned dst,unsigned count,bool weight) {
                    assert(src%granule==0 && dst%granule==0 && dst+count<=2*field);
                    for(unsigned k=0;k<count;k+=granule) {
                        auto j=(dst+k)/granule;
                        assert(!written[j]); written[j]=true;
                        memory[j]={src+k,weight};
                    }
                    bytes+=count;
                };
                const auto local=prepare(it&1,t,bid);
                const auto keep=reused(it,t);
                for(unsigned peer=bid&~15u;peer<(bid&~15u)+16;++peer) {
                    const auto post=prepare(it&1,t,peer);
                    if(post.from_x!=skip && peer%2==bid%2)
                        send(post.from_x+it*8*192*4096,post.to_x,6144,false);
                    if(post.from_w!=skip && peer/2==bid/2 && peer%2>=keep) {
                        send(post.from_w,post.to_w,32768,true); ++deposits;
                    }
                }
                assert(bytes==local.total-keep*W);
                auto v=layout(it,t);
                for(unsigned i=0;i<v.count;++i) {
                    unsigned x=v.x+i*X, w=v.w+i*W;
                    unsigned panel=memory[w/granule].offset/(16*W);
                    assert(panel<32 && !(seen&(1u<<panel)));
                    seen|=1u<<panel;
                    for(unsigned k=0;k<W;k+=granule) {
                        auto tag=memory[(w+k)/granule];
                        assert(tag.weight && tag.offset==(panel*16+tile.col)*W+k);
                    }
                    for(unsigned k=0;k<X;k+=granule) {
                        auto tag=memory[(x+k)/granule];
                        assert(!tag.weight && tag.offset==tpow_schedule::act_offset(panel,tile.row*192)+k);
                    }
                    seq[bid][it&1][n++]=panel;
                }
            }
            assert(n==32 && seen==0xffffffffu);
        }
    }
    const uint64_t prior=112ull*(32+127*28);
    assert(deposits==112ull*(32+127*27));
    printf("Native 112x128 full turns, W deposits %llu -> %llu; saved %llu multicast-source bytes per page per layer\n",
           (unsigned long long)prior,(unsigned long long)deposits,(prior-deposits)*16384ull);
}
static void relay_gemm(const tpow::GemmArgs& g, const int8_t* w, const int8_t* x, int32_t* c) {
    assert(g.k==4096 && g.transa && !g.transb);
    for(int j=0;j<g.n;++j) for(int i=0;i<g.m;++i) {
        int sum=ballast::hidden_origin, ref=0;
        for(auto panel:seq[(j/2)%112][j&1]) {
            for(unsigned k=0;k<128;++k) {
                auto p=panel*128+wire::logical(k);
                sum+=w[i*g.lda+p]*x[j*g.ldb+p];
            }
        }
        for(int k=0;k<g.k;++k) ref+=w[i*g.lda+k]*x[j*g.ldb+k];
        assert(sum-int(ballast::hidden_origin)==ref);
        c[i+j*g.ldc]=ref;
    }
}
'''
a=source.index('int main(')
source=source[:a]+check+source[a:]
a=source.index('{',source.index('int main('))+1
source=source[:a]+'\n    replay();'+source[a:]
old='blas_gemm_i8(g, W[l].data(), x.data(), C.data());'
assert source.count(old)==1
source=source.replace(old,'(l>=1 && l<=3 ? relay_gemm : blas_gemm_i8)(g, W[l].data(), x.data(), C.data());')
with tempfile.TemporaryDirectory() as d:
    exe=Path(d)/'relay-test'
    subprocess.run(['g++','-O3','-march=native','-std=c++17','-I'+str(solver),'-x','c++','-','-o',exe],input=source,text=True,check=True)
    subprocess.run([exe,root/'tests/vectors/tpow-v1.json','8'],check=True)
