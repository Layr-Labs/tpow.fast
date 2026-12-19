// Production schedule and wire-format equivalence for full hidden pages.
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdio>
using namespace tpow_schedule;

template<unsigned N>
void check(unsigned start,unsigned blocks) {
    static_assert(kStageBytes==114688 && kPanelBytes==57344);
    unsigned stages=0, reloads=0;
    for(unsigned bid=start;bid<start+blocks;++bid) {
        const unsigned c=(bid/2)%N, r=bid%2, cluster=bid-bid%(2*N);
        const auto first=tile_at<2,N>(bid,0);
        unsigned resident[2]={32,32}, write[2]={},read[2]={};
        const unsigned mask=((1u<<(2*N))-1)/3;
        for(unsigned it=0;it<kTilesPerBlock;++it) {
            const auto ref=tile_at<2,N>(bid,it);
            assert(ref.row==first.row+8*it && ref.col==first.col && !ref.bank);
            unsigned seen=0;
            for(unsigned pair=0;pair<8;++pair) for(unsigned s=0;s<2;++s) {
                const auto tx=transfer<false>(ref,it,2*pair+s);
                const unsigned panel=(first.phase+4*(pair^((it&1)?7:0))+2*s)&31;
                assert(panel==tx.panel && !(panel&1) && tx.x && tx.w==(!it||pair));
                assert(write[s]==read[s] && (write[s]&1)==(pair&1));
                assert(!(seen&(3u<<panel))); seen|=3u<<panel;
                if(tx.w) { resident[s]=panel; ++reloads; }
                assert(resident[s]==panel);
                unsigned xmask=0,wmask=0,credits=0;
                for(unsigned l=0;l<2*N;++l) {
                    unsigned row=l%2,col=l/2;
                    const auto pub=tile_at<2,N>(cluster+l,it);
                    bool a=((mask<<row)>>(bid-cluster))&1;
                    bool b=((3u<<(2*col))>>(bid-cluster))&1;
                    credits+=a||b;
                    if(a) for(unsigned i=col;i<8;i+=N) {
                        assert(!(xmask&(1u<<i)));xmask|=1u<<i;
                        unsigned off=(i%4)*6144;
                        unsigned global=act_offset_tile(panel,pub.row)+(i/4)*kActStride+off;
                        assert(global==act_offset(panel+i/4,ref.row*192)+off);
                        assert(global+6144<=kRows*4096);
                    }
                    if(b) {
                        assert(!(wmask&(1u<<row)));wmask|=1u<<row;
                        assert((panel+row)*524288+pub.col*kWBytes==wire::address<32>(ref.col*256,(panel+row)*128));
                    }
                }
                assert(xmask==255 && wmask==3 && credits==N+1 && r==bid%2 && c<N);
                ++write[s]; ++stages;
                // The older of the last two stages is the only one retired.
                if(pair||s) ++read[1-s];
                assert(read[s]+1==write[s] && write[1-s]==read[1-s]);
            }
            ++read[1]; assert(seen==~0u);
        }
        assert(read[0]==1024 && read[1]==1024);
    }
    std::printf("2x%u grid %u+%u: %u slot phases, %u W reloads\n",N,start,blocks,stages,reloads);
}
int main() {
    for(unsigned half=0;half<2;++half) for(unsigned j=0;j<4;++j)
        for(unsigned n=0;n<128;++n) for(unsigned k=0;k<32;++k) {
            unsigned base=(wire::mma_step<32>(j)+half*256)*16;
            assert(wire::panel_byte<32>(128*half+n,32*j+k)==base+wire::panel_byte<32>(n,k));
        }
    check<8>(0,kMainBlocks); check<4>(0,kMainBlocks); check<4>(kMainBlocks,kMidBlocks);
    std::puts("PASS: full-page ownership, transport parity, W carry, X/W masks and N128 split");
}
