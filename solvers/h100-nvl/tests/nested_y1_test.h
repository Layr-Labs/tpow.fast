// Host-only check of the first seven placement bits, the input
// pages and both possible layouts of the uncompressed sums.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <array>
#include <cstdio>
using namespace tpow_schedule;
using Plan=NestedY1;

static void pages(unsigned mask) {
    unsigned char home[12]{};
    for (unsigned j=0;j<12;j++) home[j]=(mask>>j)&1u;
    std::array<unsigned,12*512> owner{};
    auto put=[&](unsigned q,unsigned label) {
        assert(q<owner.size() && !owner[q]);
        assert(__builtin_parity(q&0xab)==int(home[q/512]));
        owner[q]=label;
    };
    for (unsigned k=0;k<64;k++) {
        unsigned j=x1_slot(k),page=3u+j/8u;
        unsigned s=3*512u+x1_start(j,home[page]);
        for (auto off:{0u,256u}) for (unsigned i=0;i<6;i++) {
            assert((s+off+3*i)/512u==page);
            put(s+off+3*i,1);
        }
    }
    for (unsigned j=0;j<8;j++) {
        unsigned p=HeadSlots::page(j);
        // Verify both possible layouts against the opening buffers.
        unsigned fallback=HeadSlots::start(j,home[3+p]);
        unsigned aligned=HeadSlots::reserve_base(j,home[11]);
        for (unsigned u=0;u<48;u+=2) {
            unsigned a=3*512u+((fallback^HeadSlots::relative(u))>>12u);
            unsigned b=3*512u+((aligned^HeadSlots::reserve_delta(u))>>12u);
            assert(a/512u==3+p && b/512u==11);
            put(a,2);
            put(b,2);
        }
    }
    unsigned occupied[7]{};
    for (unsigned k=0;k<88;k++) {
        const unsigned code=Plan::pack(k,home);
        for (unsigned w=0;w<3;w++) for (unsigned g=0;g<4;g++) {
            const unsigned v=Plan::store_sector(code,w)+256u*(g/2u)+4u*(g&1u);
            assert(v/512u==(w==2 ? 3u+k/22u : (4u*(k%22u)+k/22u)/32u));
            ++occupied[v/512u];
            put(v,16*(k+1)+6*(g>>1)+2*w+(g&1u));
        }
    }
    for (unsigned i=0;i<7;i++) assert(occupied[i]==(i<2?256u:i==2?192u:88u));
    for (unsigned k=0;k<88;k++) {
        unsigned code=Plan::pack(k,home);
        // Each square sender issues a single box. With two senders
        // each issues two boxes using exactly the same coordinates.
        for (unsigned n:{2u,4u}) {
            unsigned bytes=0;
            for (unsigned r=0;r<n;r++) for (unsigned u=0;u<4u/n;u++) {
                unsigned c=(4u/n)*r+u, base=Plan::slice(code,c);
                const unsigned groups=(c&1u)?1u:2u;
                for (unsigned i=0;i<groups;i++) for (unsigned z=0;z<5;z+=4) {
                    const unsigned q=base+16*i+z;
                    assert(q<7*512 && q/512==base/512);
                    const unsigned tag=owner.at(q);
                    assert(tag/16==k+1);
                    const unsigned dst=(tag%16)/6*kPanelBytes+(tag%16)%6*4096u;
                    assert(Plan::dest(c)+8192u*i+1024u*z==dst);
                    bytes+=4096;
                }
            }
            assert(bytes==2*kXBytes);
        }
    }
}

// Follow a whole 192 x 256 tile from stores into the two panels.
// Decode the store's 16-byte vector and compare to the logical row.
static unsigned vectors(unsigned side) {
    unsigned char home[12]{};
    for (auto& h:home) h=side;
    unsigned count=0;
    for (unsigned k=0;k<88;k++) {
        const unsigned code=Plan::pack(k,home);
        std::array<unsigned,3072> seen{};
        for (unsigned tid=0;tid<384;tid++) for (unsigned g=0;g<4;g++)
            for (unsigned i=0;i<2;i++) {
                const unsigned w=tid/128u;
                const unsigned row=(tid%128u)/32u*16u+(tid%32u)/4u;
                const unsigned local=wire::xvec<64>(row,tid&3u)+i*512u;
                assert(local<4096u && !(local&15u));
                unsigned addr=Plan::store_sector(code,w)*4096u+local+
                              1048576u*(g/2u)+16384u*(g&1u);
                const unsigned col=(g&2u)+(w==2);
                const unsigned src=Plan::slice(code,col)*4096u+local+
                                   65536u*(w==1)+16384u*(g&1u);
                assert(addr==src);
                const unsigned off=Plan::dest(col)+8192u*(w==1)+4096u*(g&1u)+local;
                const unsigned expected=(g/2u)*kPanelBytes+
                    wire::xvec<64>(w*64u+row+i*8u,4u*(g&1u)+(tid&3u));
                assert(off==expected);
                ++seen.at((off/kPanelBytes)*1536u+(off%kPanelBytes)/16u);
                ++count;
            }
        for (auto s:seen) assert(s==1);
    }
    return count;
}
int main() {
    static_assert(kY1Pitch==22 && kX1Banks==1 && Plan::prefix==3 && Plan::rows==4);
    for (unsigned mask=0;mask<4096;mask++) pages(mask);
    unsigned n=vectors(0)+vectors(1);
    assert(n==540672u);
    std::printf("Nested Y1, 4096 placements, %u vectors and both TMA widths OK\n",n);
}
