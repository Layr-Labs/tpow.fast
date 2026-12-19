"""Replay the Yoke register mapping on the eight published full solver vectors."""
from pathlib import Path
import subprocess, tempfile
src=Path('tools/cuda-host-test/host_test.cu').read_text()
src=src.replace('#include "tpow_device.cuh"','''#include "tpow_device.cuh"
#include "ballast.cuh"
#include "schedule.cuh"
#include "yoke.h"
#include <cassert>''')
anchor='            x.swap(y);'
assert src.count(anchor)==1
src=src.replace(anchor,r'''
            if(l>=1 && l<=4) {
                using namespace tpow_schedule;
                static_assert(kBiasBytes==1024);
                assert(m==16 && ind[l]==4096 && outd[l]==4096);
                constexpr uint32_t K=tpow::Q_MUL, off=ballast::hidden_origin;
                // Check all fixed cluster owners including each phase rotation.
                for(unsigned b=0;b<kMainBlocks;++b) {
                    auto a=tile_at<2,8>(b,0);
                    for(unsigned it=0;it<kTilesPerBlock;++it) {
                        auto z=tile_at<2,8>(b,it);
                        assert(z.bank==0 && a.col==z.col);
                    }
                }
                for(unsigned slab=0;slab<4096;slab+=256) {
                    uint32_t cache[512]; bool hit[512]{};
                    for(unsigned t=0;t<256;++t) {
                        unsigned u=yoke::start(t/8,t/2)+(t&1);
                        assert(u+2<512 && !hit[u] && !hit[u+2]);
                        uint32_t packed=(Bv[l][slab+t]-off)*K;
                        hit[u]=hit[u+2]=true;
                        cache[u]=cache[u+2]=yoke::seed(packed,off);
                    }
                    for(bool used:hit) assert(used);
                    // Replay one warp per 16 rows; all 4 warps share this layout.
                    for(unsigned t=0;t<32;++t) for(unsigned q=0;q<32;++q) {
                        unsigned u=yoke::start(q,t); assert(u%4==0 && u+3<512);
                        for(unsigned r=0;r<4;++r) {
                            unsigned col=slab+q*8+(t%4)*2+r%2,row=t/4+8*(r/2);
                            assert(cache[u+r]==Bv[l][col]);
                            uint32_t c=cache[u+r];
                            for(unsigned k=0;k<4096;k+=32) {
                                int32_t partial=0;
                                for(unsigned i=0;i<32;++i)
                                    partial+=W[l][4096*col+k+i]*x[4096*row+k+i];
                                c+=uint32_t(partial);
                            }
                            unsigned i=4096*row+col;
                            assert(c==uint32_t(C[i])+Bv[l][col]);
                            assert(c*K>>24==uint8_t(y[i]));
                            y[i]=int8_t(c*K>>24);
                        }
                    }
                }
            }
'''+anchor)
with tempfile.TemporaryDirectory() as d:
    exe=Path(d)/'yoke'
    subprocess.run(['g++','-std=c++17','-O3','-march=native','-Isolvers/h100-nvl','-x','c++','-','-o',exe],input=src,text=True,check=True)
    subprocess.run([exe,'tests/vectors/tpow-v1.json','8'],check=True)
