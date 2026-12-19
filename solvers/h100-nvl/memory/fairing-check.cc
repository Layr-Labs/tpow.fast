// Check the two-face writer and split descriptors against the production
// unsplit wire format, including all full-grid stationary destinations.
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdio>
using namespace tpow_schedule;
int main() {
    static_assert(kStageBytes==114688 && kPanelBytes==57344);
    static_assert(TPOW_X_SWIZZLE==64 && TPOW_W_SWIZZLE==32);
    for(unsigned f=0;f<2;++f) for(unsigned j=0;j<4;++j)
        for(unsigned n=0;n<128;++n) for(unsigned k=0;k<32;++k) {
            unsigned base=(wire::mma_step<32>(j)+f*256)*16;
            assert(wire::panel_byte<32>(128*f+n,32*j+k)==base+wire::panel_byte<32>(n,k));
        }
    unsigned char hit[2][192*128]{};
    for(unsigned tid=0;tid<384;++tid) for(unsigned f=0;f<2;++f)
        for(unsigned g=0;g<2;++g) for(unsigned i=0;i<2;++i) {
            unsigned r=tid/32*16+tid%32/4, lane=tid%4;
            unsigned off=(r&~63u)*128+wire::xvec<64>(r%64,4*g+lane)+i*512;
            for(unsigned j=0;j<8;++j) for(unsigned l=0;l<2;++l) {
                unsigned dst=off+j*2+l;
                assert(dst<sizeof hit[0] && !hit[f][dst]++);
                assert(dst==wire::xvec<64>(r+i*8,(4*g+lane))+j*2+l);
                unsigned n=128*f+64*g+8*j+2*lane+l;
                assert(wire::packed(n)==f*128+64*g+lane*16+j*2+l);
                assert(f*64+g*32+j*4+i*2+l==(n/8)*4+i*2+l);
            }
        }
    for(auto& half:hit) for(auto x:half) assert(x==1);
    unsigned tiles=0;
    for(unsigned b=0;b<kMainBlocks;++b) {
        unsigned w[2]={32,32},phase[2]={}; auto first=tile_at<2,8>(b,0);
        for(unsigned it=0;it<kTilesPerBlock;++it) {
            auto a=tile_at<2,8>(b,it); auto p=tile_at<2,4>(b,it);
            assert(a.col==first.col && !a.bank && a.row==p.row && a.col==p.col);
            for(unsigned f=0;f<2;++f) assert(act_offset_tile(2*a.col+f,a.row)==act_offset(2*a.col+f,a.row*192));
            unsigned seen=0;
            for(unsigned t=0;t<16;++t) {
                auto tx=transfer<false>(a,it,t); unsigned s=t%2;
                assert(tx.panel==transfer<false>(first,it%2,t).panel);
                assert((phase[s]++&1)==((t/2)&1));
                if(!it||t>=2) w[s]=tx.panel;
                assert(w[s]==tx.panel && !(seen&(3u<<w[s])));
                seen|=3u<<w[s];
            }
            assert(seen==~0u); ++tiles;
        }
    }
    std::printf("PASS: %u tiles, SW32 descriptors, 49152 unique output bytes, packed bias lanes, slot phase and W reuse\n",tiles);
}
