"""Compare the Windlass search against Ballastbank on the v1 model, repository root."""
from pathlib import Path
import subprocess, tempfile
src=Path('tools/cuda-host-test/host_test.cu').read_text()
anchor='    // 4. Unit digests'
assert src.count(anchor)==1
src=src.replace('#include "tpow_device.cuh"', '''#include "tpow_device.cuh"
#include "windlass.cuh"
#include <algorithm>
#include <cassert>
#include <array>''')
src=src.replace(anchor,r'''
    assert(W.size()==6 && W[1].size()==4096*4096);
    uint64_t lines=0, steps=0, ties=0, misses=0;
    std::vector<bool> addressed(1024*1024);
    for(unsigned row=0;row<1024;++row) for(unsigned j=0;j<1024;++j) {
        unsigned off=windlass::addr(row,j);
        assert(off<addressed.size() && !addressed[off]);
        assert((off<windlass::resident_bytes/2)==(j<32));
        addressed[off]=true;
    }
    // Build the CPU reference costs directly from raw canonical rows.
    #pragma omp parallel for reduction(+:lines,steps,ties,misses) num_threads(8)
    for (unsigned group=0;group<16;++group) {
        const auto *w=W[1+group/4].data()+(group%4)*1024*4096;
        std::vector<uint8_t> q(1024*1024);
        std::vector<uint16_t> adj(1024*1024);
        for(unsigned r=0;r<1024;++r) {
            for(unsigned c=0;c<r;++c) {
                int sum=0;
                for(int x=0;x<4096;x+=8) {
                    uint64_t a,b;
                    memcpy(&a,w+4096*r+x,8); memcpy(&b,w+4096*c+x,8);
                    sum+=__builtin_popcountll(a^b);
                }
                q[r*1024+c]=q[c*1024+r]=std::clamp((sum-15744)>>2,0,255);
            }
        }
        for(unsigned r=0;r<1024;++r) {
            // Stable scatter on bits 10..17, followed by the striped writes.
            unsigned count[256]{}, order[1024];
            for(unsigned c=0;c<1024;++c) ++count[q[r*1024+c]];
            unsigned base=0;
            for(auto &x:count) {unsigned n=x;x=base;base+=n;}
            for(unsigned c=0;c<1024;++c) {
                unsigned key=windlass::key(q[r*1024+c],c);
                order[count[(key>>10)&255]++]=key;
            }
            for(unsigned t=0;t<128;++t) for(unsigned i=0;i<8;++i) {
                unsigned k=128*i+t; adj[windlass::addr(r,k)]=order[k]&1023;
            }
        }
        for(unsigned start=0;start<32;++start) {
            unsigned cur=start*32, owners[32]{};
            bool seen[1024]{};
            for(unsigned i=0;i<1024;++i) {
                ++steps;assert(cur<1024 && !seen[cur]);seen[cur]=true;
                owners[windlass::owner(cur)]|=windlass::bit(cur);
                if(i==1023)break;
                unsigned best=256, ref=1024, same=0;
                for(unsigned c=0;c<1024;++c) if(!seen[c]) {
                    auto cost=q[cur*1024+c];
                    if(cost<best) {best=cost;ref=c;same=0;}
                    if(cost==best) ++same;
                }
                ties+=same>1;
                unsigned next=1024;
                for(unsigned pos=0;pos<1024 && next==1024;pos+=32) {
                    ++lines; if (pos==32) ++misses; unsigned avail=0;
                    for(unsigned lane=0;lane<32;++lane) {
                        unsigned c=adj[windlass::addr(cur,pos+lane)];
                        if(!(owners[windlass::owner(c)]&windlass::bit(c))) avail|=1u<<lane;
                    }
                    if(avail) next=adj[windlass::addr(cur,pos+__builtin_ctz(avail))];
                }
                assert(next==ref);cur=next;
            }
            for(auto x:owners)assert(x==~0u);
        }
    }
    printf("PASS %llu walk positions, %llu decisions with tied minima, %llu adjacency lines (%llu cold bytes, %llu misses)\n",
        (unsigned long long)steps,(unsigned long long)ties,(unsigned long long)lines,(unsigned long long)(lines-steps+512)*64,misses);
'''+anchor)
with tempfile.TemporaryDirectory() as d:
    exe=Path(d)/'walk'
    subprocess.run(['g++','-O3','-march=native','-fopenmp','-std=c++17','-Isolvers/h100-nvl','-x','c++','-','-o',exe],input=src,text=True,check=True)
    subprocess.run([exe,'tests/vectors/tpow-v1.json','8'],check=True)
