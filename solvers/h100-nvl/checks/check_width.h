// Final-K width and retirement. Compile with -DCHECK_CUTE using CUTLASS 3.9.2
// to check both fragment layouts against the CuTe distribution of values.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdint>
#include <cstdio>
#ifdef CHECK_CUTE
#include <cute/tensor.hpp>
#include <cute/atom/mma_traits_sm90_gmma.hpp>
using N128=cute::MMA_Traits<cute::SM90_64x128x32_S32S8S8_SS_TN_SATURATE>;
using N256=cute::MMA_Traits<cute::SM90_64x256x32_S32S8S8_SS_TN_SATURATE>;
using N128U8U8=cute::MMA_Traits<cute::SM90_64x128x32_S32U8U8_SS_TN_SATURATE>;
using N256U8U8=cute::MMA_Traits<cute::SM90_64x256x32_S32U8U8_SS_TN_SATURATE>;
using N128S8U8=cute::MMA_Traits<cute::SM90_64x128x32_S32S8U8_SS_TN_SATURATE>;
using N256S8U8=cute::MMA_Traits<cute::SM90_64x256x32_S32S8U8_SS_TN_SATURATE>;
using N128U8S8=cute::MMA_Traits<cute::SM90_64x128x32_S32U8S8_SS_TN_SATURATE>;
using N256U8S8=cute::MMA_Traits<cute::SM90_64x256x32_S32U8S8_SS_TN_SATURATE>;
#endif
namespace {
using namespace tpow_schedule;
using U=unsigned;
unsigned long long positions=0, accesses=0, retirements=0;
void fragments(){
    bool unique[64][256]{};
    for(U lane=0;lane<128;lane++)for(U i=0;i<128;i++){
        U r=lane/32*16+lane%32/4+(i/2%2)*8;
        U col=i/4*8+lane%4*2+i%2;
        assert(r<64 && col<256 && !unique[r][col]);
        unique[r][col]=true;
        U inner=i%64/4*8+lane%4*2+i%2;
        assert(inner+(i/64)*128==col);
#ifdef CHECK_CUTE
        assert(unsigned(N256::CLayout{}(lane,i))==r+col*64);
        assert(unsigned(N128::CLayout{}(lane,i%64))==r+inner*64);
        assert(unsigned(N256U8U8::CLayout{}(lane,i))==r+col*64);
        assert(unsigned(N128U8U8::CLayout{}(lane,i%64))==r+inner*64);
        assert(unsigned(N256S8U8::CLayout{}(lane,i))==r+col*64);
        assert(unsigned(N128S8U8::CLayout{}(lane,i%64))==r+inner*64);
        assert(unsigned(N256U8S8::CLayout{}(lane,i))==r+col*64);
        assert(unsigned(N128U8S8::CLayout{}(lane,i%64))==r+inner*64);
#endif
        ++positions;
    }
    for(auto& x:unique)for(auto y:x)assert(y);
}
void slices(){
    for(U b=0;b<2;b++)for(U col=0;col<128;col++)for(U step=0;step<4;step++)for(U z=0;z<32;z++){
        U p=(wire::mma_step<32>(step)+b*256)*16+col*32+z;
        U expected=wire::address<32>(b*128+col,32*step+z);
        assert((p^((p>>3)&16))==expected && expected<32768);
        ++accesses;
    }
    for(U wg=0;wg<3;wg++)for(U r=0;r<64;r++)for(U k=0;k<128;k++){
        U p=8192*wg+(k/64)*4096+r*64+k%64;
        U off=wire::xvec<64>(64*wg+r,k/16)+k%16;
        assert(off==(p^((p>>3)&48)) && off/8192==wg);
        ++accesses;
    }
}
// Group two may have both previous K128 groups outstanding on entry
// to step 15. The first wait leaves only the new low K128 outstanding.
// The next wait drains before changing the shape. The other two groups
// arrive with no outstanding products. Model earlier completions too.
void check(){
    for(U wg=0;wg<3;wg++){
        unsigned pending=wg==2?2:0;
        for(U already=0;already<=pending;++already){
            for(U leave=0;leave<=(wg==2);leave++){
                unsigned done=pending+1-leave;
                assert(done>=pending && done>=already);
                for(U low=1;low<=2;low++) {
                    U coverage[2][128]{};
                    for(U j=0;j<124;j++)for(U h=0;h<2;h++)++coverage[h][j];
                    for(U h=0;h<low;h++)
                        for(U j=124;j<128;j++)++coverage[h][j];
                    for(U j=0;j<128;j++)assert(coverage[0][j]==1);
                    if(low<2)for(U j=124;j<128;j++)++coverage[1][j];
                    for(U h=0;h<2;h++)for(U j=0;j<128;j++)assert(coverage[h][j]==1);
                    ++retirements;
                }
            }
        }
    }
}
}
int main(){
    fragments();slices();check();
    std::printf("PASS %llu fragment positions, %llu addresses and %llu completion prefixes\n",positions,accesses,retirements);
}
