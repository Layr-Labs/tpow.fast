// Check the activation and accumulator layouts for the register-sourced
// projection, the inverse panel packing and all reduction destinations.
// CHECK_CUTE also validates the formulas with CUTLASS 3.9.2.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../window.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#ifdef CHECK_CUTE
#include <cute/tensor.hpp>
#include <cute/atom/mma_traits_sm90_gmma.hpp>
using RS=cute::MMA_Traits<cute::SM90_64x32x32_S32S8S8_RS_TN_SATURATE>;
using SS=cute::MMA_Traits<cute::SM90_64x256x32_S32S8S8_SS_TN_SATURATE>;
#endif

namespace {
namespace v=window;
using namespace tpow_schedule;
unsigned long long positions=0,products=0,outputs=0,groups=0;
void matrix() {
    bool seen[64][32]{};
    bool c[64][32]{};
    bool packed[16*8192]{};
    for(unsigned tid=0;tid<128;++tid) {
        unsigned warp=tid/32,lane=tid%32;
        for(unsigned e=0;e<16;++e) {
            unsigned reg=e/4, byte=e%4;
            unsigned row=warp*16+lane/4+(reg%2)*8;
            unsigned vk=(reg/2)*16+lane%4*4+byte;
            unsigned n=(reg/2)*16+byte/2*8+lane%4*2+byte%2;
            assert(!seen[row][vk]); seen[row][vk]=true;
#ifdef CHECK_CUTE
            assert(unsigned(RS::ALayout{}(tid,e))==row+64*vk);
#endif
            for(unsigned kc=0;kc<8;++kc) {
#ifdef CHECK_CUTE
                unsigned jj=reg/2*2+byte/2;
                unsigned hidden_reg=kc*16+4*jj+2*(reg%2)+byte%2;
                assert(unsigned(SS::CLayout{}(tid,hidden_reg))==row+64*(32*kc+n));
#endif
                for(unsigned col=0;col<32;++col) {
                    const unsigned raw=(kc/4)*4096+col*128+(kc%4)*32+vk;
                    unsigned off=raw^((raw>>3)&112);
                    assert(off<8192 && off/128%32==col);
                    unsigned sm=v::projection()+raw;
                    assert(((sm^((sm>>3)&112))-v::projection())==off);
                    if(row==0) {
                        for(unsigned tile=0;tile<16;++tile) {
                            unsigned idx=tile*8192+off;
                            assert(!packed[idx]); packed[idx]=true;
                            assert(v::channel(idx)==tile*256+kc*32+n);
                            ++positions;
                        }
                    }
                    ++products;
                }
            }
        }
        for(unsigned a=0;a<16;++a) {
            unsigned row=warp*16+lane/4+(a/2%2)*8, col=a/4*8+(lane%4)*2+a%2;
            assert(!c[row][col]); c[row][col]=true;
#ifdef CHECK_CUTE
            assert(unsigned(RS::CLayout{}(tid,a))==row+64*col);
#endif
        }
    }
    assert(positions==16*8192);
}
void reduction() {
    bool used[192*32]{};
    bool target[kStageBytes]{};
    for(unsigned wg=0;wg<3;++wg) {
        unsigned start=v::projection();
        assert(start==kStageBytes+kPanelBytes+16384 && start%1024==0);
        assert(start+8192==kStageBytes+kPanelBytes+kXBytes);
        for(unsigned b=start;b<start+8192;++b)target[b-kStageBytes]=true;
        for(unsigned t=0;t<128;++t) for(unsigned a=0;a<16;++a) {
            unsigned warp=wg*4+t/32,lane=t%32;
            unsigned byte=warp*2048+(a/4*32+lane)*16+a%4*4;
            assert(byte/8192==wg && byte<kXBytes && !target[byte]);
            unsigned unit=byte/2048, f=(byte%2048)/16, u=(byte%16)/4;
            unsigned row=unit*16+(f%32)/4+8*(u/2);
            unsigned col=f/32*8+f%4*2+u%2;
            assert(row==warp*16+lane/4+(a/2%2)*8 && col==a/4*8+(lane%4)*2+a%2);
            assert(!used[row*32+col]); used[row*32+col]=true; ++outputs;
        }
    }
    for(bool u:used) assert(u);
    for(unsigned s=0;s<128;++s) {
        unsigned slot=(s*16+15)&1;
        unsigned owner=2;
        assert(v::projection()==slot*kStageBytes+kPanelBytes+8192*owner);
        ++groups;
    }
}
}
int main() {
    matrix(); reduction();
    std::printf("PASS %llu W5 bytes, %llu fragment products, %llu partial positions, %llu per-CTA projection loads\n",
                positions,products,outputs,groups);
}
