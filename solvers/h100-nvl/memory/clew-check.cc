// Check the actual rank masks, dispatch and credit counts against the
// stationary product. No seed or model data is required to check routing.
#include "../schedule.cuh"
#include "../clew.cuh"
#include <cassert>
#include <cstdio>
using namespace tpow_schedule;
int main() {
    static_assert(kPanelBytes == 57344 && kXBytes == 4 * 6144 && kWBytes == 32768);
    unsigned tiles=0, returns=0;
    for (unsigned cluster=0;cluster<kMainBlocks;cluster+=16) {
        unsigned resident[16][4]={}, phase[16][4]={}, tape[16][32];
        for (unsigned b=0;b<16;++b) for(unsigned i=0;i<32;++i)
            tape[b][i]=transfer<false>(tile_at<2,8>(cluster+b,0),i>>4,i&15).panel;
        for (unsigned it=0;it<kTilesPerBlock;++it) {
            unsigned seen[16]={};
            for (unsigned p=0;p<32;++p) {
                const unsigned k=32*it+p, slot=k&3;
                const bool fetch=k<32 || p>=4;
                for(unsigned r=0;r<16;++r) {
                    auto tile=tile_at<2,8>(cluster+r,it);
                    auto alt=tile_at<2,4>(cluster+r,it);
                    assert(tile.row==alt.row && tile.col==alt.col && !tile.bank);
                    auto tx=transfer<false>(tile,it,p>>1);
                    unsigned panel=tx.panel+(p&1);
                    assert(panel<32 && !(seen[r]&(1u<<panel)) && fetch==tx.w && tx.x);
                    seen[r]|=1u<<panel;
                    assert((phase[r][slot]++&1)==((p>>2)&1));
                    unsigned slices=0, weights=0, bytes=0, votes=0;
                    for(unsigned q=0;q<16;++q) {
                        bool active=clew::half(q)==(p&1);
                        bool x=active && (clew::xmask(q)&(1u<<r));
                        bool w=active && (clew::wmask(q)&(1u<<r));
                        assert(clew::release(r,q,slot)==(x||w));
                        votes+=clew::release(q,r,slot);
                        auto src=tile_at<2,8>(cluster+q,0);
                        auto sent=tape[q][(k>>1)&31]+(k&1);
                        if(x) {
                            assert(clew::slice(q)<4 && !(slices&(1u<<clew::slice(q))));
                            slices|=1u<<clew::slice(q);
                            assert(act_offset_tile(sent,src.row+8*it)==act_offset(panel,tile.row*192));
                            bytes+=6144;
                        }
                        if(w && fetch) {
                            assert(src.col==tile.col && sent==panel);
                            ++weights; resident[r][slot]=sent; bytes+=32768;
                        }
                    }
                    assert(slices==15 && weights==unsigned(fetch) && resident[r][slot]==panel);
                    assert(bytes==(fetch?kPanelBytes:kXBytes));
                    assert(votes==(clew::half(r)==(p&1)?9u:0u));
                    returns+=votes;
                }
            }
            for(auto mask:seen) {assert(mask==~0u); ++tiles;}
        }
    }
    assert(tiles==14336 && returns==tiles*16*9);
    std::printf("PASS: %u tiles, %u remote credits, X slices, W reuse, phase and portable coordinates\n",tiles,returns);
}
