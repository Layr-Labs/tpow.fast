// Compile explicitly as C++17. No test code is included by the worker.
#include "mixed_edge.h"
#include "schedule.cuh"
#include "tpow_device.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>
#include <vector>

namespace {
using namespace mixed_edge;
constexpr unsigned steps=39*264, kib=1024;
constexpr size_t page=2u<<20, stride=8*page;

// Independently scatter each physical SW32 W2 row and check the vector
// gather used by pair_nvl_weights. Include the cuts at 192 and 256 channels.
void check_pack() {
    std::vector<unsigned char> seen(768*4096/16);
    for (unsigned ch=3072; ch<3840; ++ch) {
        unsigned c=wire::packed(ch);
        unsigned row=(c&~15u)+(c%16)/2+8*(c%2);
        assert(channel(row)==ch);
        for (unsigned k=0; k<4096; k+=16) {
            unsigned z=weight(k/128,(row-3072)/64)+(k/32%4)*2048+(row%64)*32+(k%32);
            z^=(z>>3)&16;
            assert(z/16<seen.size() && !seen[z/16]++);
            assert(source(z)==wire::address<32>(ch,k));
            assert(source(z+15)==source(z)+15);
        }
    }
    assert(std::count(seen.begin(),seen.end(),1)==int(seen.size()));
}

// Rebuild the production 4 KiB page placement and L1 producer addresses.
unsigned four(unsigned k) {
    unsigned window=k/8%4, page_id=4+k/32;
    unsigned even=(k^(k>>1)^(k>>2)^window^(0x159u>>page_id))&1;
    return page_id*512+window*128+k%4+(k&4)*2+even*32;
}
unsigned y1(unsigned q,unsigned v,unsigned pair,bool tail) {
    unsigned n=(pair+6*((v&1)^1))*4+q;
    return tail ? four(n/2*3+2)+(n%2)*16 : four(n/2*3+n%2);
}

struct Slots {
    int x[2][16], w[2][2];
};
struct Traffic {
    unsigned x=0,w=0,delivered=0,requests=0;
    void copy(unsigned size,unsigned mask,bool input) {
        (input?x:w)+=size;
        delivered+=size*__builtin_popcount(mask);
        ++requests;
    }
};

template<bool Rot>
void descriptors(const Slots& s,unsigned slot,unsigned b,unsigned panel) {
    auto a=tile(b);
    for (unsigned g=0;g<3;++g) for (unsigned j=0;j<8;++j) {
        unsigned p=j/4,k=(j%4)*32;
        unsigned x=x_step<Rot>(g,p,j%4)*16,w=w_step<Rot>(g,p,j%4)*16;
        for (unsigned row=0;row<(Rot?256:64);++row) {
            unsigned off=x+row*64;
            unsigned r=a.r+row/64+(Rot?0:g);
            assert(off/4096<(Rot?16u:12u));
            assert(s.x[slot][off/4096]==int(64*r+2*(panel+p)+k/64));
            assert(((off^((off>>3)&48))%4096)==wire::xvec<64>(row%64,k/16%4));
        }
        unsigned ws=Rot?24576:32768, start=tpow_schedule::kStageBytes-2*ws;
        assert(w>=start && w<tpow_schedule::kStageBytes);
        assert(s.w[slot][(w-start)/ws]==int((panel+p)*16+a.c));
        for (unsigned row=0;row<(Rot?64:256);++row) {
            unsigned off=w+row*32;
            unsigned local=((off-start)%ws)^((off>>3)&16);
            unsigned channel_id=3072+64*a.c+row+(Rot?g*64:0);
            unsigned src=Rot?source(weight(panel+p,a.c)+local)
                            :wire::panel_origin(panel+p,3840)+local;
            assert(src==wire::address<32>(Rot?channel(channel_id):channel_id,(panel+p)*128+k));
        }
    }
}

void visits() {
    Slots slots[16]{};
    for (unsigned v=0;v<4;++v) {
        int ring[9*512];
        std::fill_n(ring,9*512,-1);
        for (unsigned r=0;r<12;++r) for (unsigned h=0;h<64;++h) {
            unsigned idx=y1(r/3,v,h/4,r%3==2)+16*(r%3==1)+64*(h/2%2)+4*(h%2);
            assert(idx<9*512 && ring[idx]==-1);
            ring[idx]=int(r*64+h);
        }
        Traffic bytes;
        unsigned credits[4]={};
        for (unsigned t=0;t<16;++t) {
            const auto tx=tpow_schedule::transfer<false>({0,0,0,0,false,v!=0,false,true},v,t);
            unsigned s=t%2;
            for (auto& block:slots) {
                std::fill_n(block.x[s],16,-1);
                if (tx.w) std::fill_n(block.w[s],2,-1);
            }
            for (unsigned b=0;b<16;++b) {
                auto a=tile(b);
                unsigned cluster=b<8?0:b&~1u;
                bool rot=b<12;
                assert((a.xmask & a.wmask)==(1u<<(b-cluster)));
                assert((a.xmask|a.wmask)<(b<8?256u:4u));
                if (t+1==tpow_schedule::kY1Prefix)
                    for (unsigned q=a.lo();q<=a.hi();++q) ++credits[q];
                for (unsigned i=a.first;i<a.first+a.count;++i) for (unsigned h=0;h<4;++h) {
                    unsigned r=a.r+i;
                    unsigned src=y1(r/3,v,tx.panel/2,r%3==2)+x_sector(r,h/2,h%2);
                    unsigned dst=rot?x_dst(i,h/2,h%2)/4096:(h/2)*6+2*i+h%2;
                    assert(src<9*512 && ring[src]>=0 && dst<16);
                    for (unsigned m=a.xmask;m;m&=m-1) {
                        int& id=slots[cluster+__builtin_ctz(m)].x[s][dst];
                        assert(id==-1);
                        id=ring[src];
                    }
                    if (rot) bytes.copy(4096,a.xmask,true);
                }
                if (!rot) for (unsigned p=0;p<2;++p) {
                    bytes.copy(16384,a.xmask,true);
                    bytes.copy(8192,a.xmask,true);
                }
                if (tx.w) for (unsigned p=a.first_w;p<a.first_w+a.panels;++p) {
                    bytes.copy(rot?24576:32768,a.wmask,false);
                    for (unsigned m=a.wmask;m;m&=m-1) {
                        int& id=slots[cluster+__builtin_ctz(m)].w[s][p];
                        assert(id==-1);
                        id=int((tx.panel+p)*16+a.c);
                    }
                }
            }
            for (unsigned b=0;b<16;++b) {
                if (b<12) descriptors<true>(slots[b],s,b,tx.panel);
                else descriptors<false>(slots[b],s,b,tx.panel);
            }
        }
        for (unsigned q=0;q<4;++q) assert(60+credits[q]==epoch(q));
        assert(bytes.x==7168*kib && bytes.w==(v?7168:8192)*kib);
        assert(bytes.delivered==(v?27008:28672)*kib && bytes.requests==(v?1560:1600));
        std::printf("visit %u X/W/delivered KiB %u/%u/%u requests %u credits %u/%u/%u/%u\n",
                    v,bytes.x/kib,bytes.w/kib,bytes.delivered/kib,bytes.requests,
                    credits[0],credits[1],credits[2],credits[3]);
    }
}

// Compare writers with a closing reader walking 192 x 128 panels. Use
// page labels instead of allocating the whole 30+ GiB virtual range.
size_t sector(unsigned v,unsigned r,unsigned c,unsigned parity) {
    unsigned p=24+c/2;
    unsigned line=((p&1)<<7)|((p&2)<<5)|((p>>2)<<8)|((r/3)<<11)|((v&1)<<13);
    line|=((__builtin_popcount(line&0x1540)^parity)&1)<<5;
    size_t group=size_t(v/16)*6*stride+(v/2%8)*page;
    return group+line*128+handle(r,c)*stride;
}

void outputs() {
    // Every physical byte of a complete visit, including bias banking and
    // the transposed 16-bit matrix-store lane addressing.
    std::vector<unsigned char> seen(768*1024);
    for (unsigned b=0;b<16;++b) {
        auto a=tile(b);
        bool rot=b<12;
        for (unsigned tid=0;tid<384;++tid) for (unsigned u=0;u<128;++u) {
            unsigned g=tid/128,warp=tid/32%4,l=tid%32;
            unsigned m=g*64+warp*16+l/4+(u/2%2)*8,n=u/4*8+2*(l%4)+u%2;
            unsigned r=a.r*64+(rot?n:m);
            unsigned ch=rot?channel(a.c*64+m):a.c*64+n;
            unsigned bias=rot?wire::logical(64*g+16*warp+2*(l/4))+u/2%2:n;
            assert((a.c*64+(bias^1))==(ch^1));
            unsigned packed=wire::packed(ch);
            unsigned addr=wire::xvec<64>(r%64,(packed%64)/16)+packed%16;
            if (rot) {
                unsigned addr_lane=8*(u/4%4)+2*(l%4)+u%2;
                unsigned off=scratch(g,32*(u/16)+addr_lane,warp)+2*(l/4)+u/2%2;
                assert(off<49152 && off%4096==addr);
                assert(a.r+off/4096%4==r/64 && a.c+off/16384==packed/64);
            } else {
                assert(addr==wire::xvec<64>(r%64,l%4)+2*(u/4%8)+u%2);
            }
            assert(r<768 && ch<1024 && !seen[r*1024+ch]++);
        }
    }
    // Confirm full-width addresses, no overlaps with main, and both choices
    // for each parity bit across all page / handle and parity-word boundaries.
    size_t high=0;
    for (unsigned parity=0;parity<2;++parity) for (unsigned v=0;v<steps;++v) {
        for (unsigned q=0;q<4;++q) for (unsigned p=24;p<32;++p) {
            size_t origin=(size_t(v/16)*48+v/2%8)*page;
            unsigned offset=(v%2)*1048576+q*262144+(p/4)*32768+(p%2)*16384+(p/2%2)*8192;
            offset+=4096*((__builtin_popcount(offset&0xaa000u)^parity)&1);
            for (unsigned h=0;h<6;++h) {
                auto pos=sector(v,3*q+h/2,2*(p-24)+h%2,parity);
                assert(pos==origin+offset+h*stride);
                high=std::max(high,pos+4095);
            }
        }
    }
    assert(high>UINT32_MAX && high<((steps+15)/16)*6*stride);
    std::printf("786432 unique bytes, %u visits, last Y2 byte %zu\n",steps,high);
}

// Compare a signed K4096 dot at every channel on both sides of every
// 64-row boundary. Use independent input and output permutations, as in
// the timed worker, and exercise both directions of the retained schedule.
void dots() {
    constexpr unsigned offset=0x002a8000u;
    std::vector<int8_t> w(1024*4096),linear(4096*4096),packed(768*4096);
    std::array<uint32_t,1024> bias,folded;
    uint32_t state=123456789;
    auto next=[&] {
        state^=state<<13; state^=state>>17; state^=state<<5;
        return state;
    };
    for (auto& v:w) v=int8_t(next());
    for (auto& v:bias) v=next();
    auto in=[](unsigned j){return (j*137+23)%4096;};
    auto out=[](unsigned j){return (j*73+55)%1024;};
    for (unsigned ch=0;ch<1024;++ch) {
        for (unsigned j=0;j<4096;++j)
            linear[wire::address<32>(3072+ch,wire::packed(j))]=w[out(ch)*4096+in(j)];
        folded[ch^1]=(bias[out(ch)]-offset)*tpow::Q_MUL;
    }
    for (unsigned off=0;off<packed.size();off+=16)
        std::copy_n(&linear[source(off)],16,&packed[off]);

    unsigned checked=0;
    for (unsigned v=0;v<2;++v) for (unsigned r=0;r<768;++r) {
        if (r%64!=0 && r%64!=63) continue;
        int8_t x[4096],xp[4096];
        for (auto& val:x) val=int8_t(next());
        for (unsigned j=0;j<4096;++j) xp[wire::packed(j)]=x[in(j)];
        for (unsigned physical=0;physical<1024;++physical) {
            const bool rot=physical<768;
            unsigned ch=rot?channel(physical):physical;
            unsigned n=out(ch);
            int sum=0;
            for (unsigned j=0;j<4096;++j) sum+=x[j]*w[n*4096+j];
            uint32_t acc=offset;
            for (unsigned t=0;t<16;++t) {
                unsigned panel=tpow_schedule::transfer<false>({0,0,0,0,false,v!=0,false,true},v,t).panel;
                for (unsigned j=panel*128;j<(panel+2)*128;++j) {
                    unsigned off=weight(j/128,physical/64)+(j/32%4)*2048+(physical%64)*32+j%32;
                    int8_t val=rot?packed[off^((off>>3)&16)]:linear[wire::address<32>(3072+physical,j)];
                    acc+=xp[j]*val;
                }
            }
            assert(acc==uint32_t(sum)+offset);
            assert(uint8_t((acc*tpow::Q_MUL+folded[ch^1])>>24)==uint8_t(tpow::q(sum,bias[n])));
            ++checked;
        }
    }
    std::printf("%u signed full-K boundary dots OK\n",checked);
}

void boundaries() {
    // The next publication overwrites just the prefix. At v+2 the same
    // pages recur, but no issuer can return v+1 before draining v.
    unsigned epoch_count[4]={};
    for (unsigned v=0;v<steps;++v) {
        unsigned panels=0;
        for (unsigned t=0;t<16;++t) {
            auto tx=tpow_schedule::transfer<false>({0,0,0,0,false,v!=0,false,true},v,t);
            unsigned pair=tx.panel/2;
            panels|=1u<<pair;
            unsigned slot=pair+6*((v&1)^1);
            bool shared=slot>=6 && slot<16;
            assert(shared==(t<tpow_schedule::kY1Prefix));
        }
        assert(panels==65535);
        for (unsigned q=0;q<4;++q) {
            assert(epoch_count[q]==v*epoch(q));
            epoch_count[q]+=48+12;
            for (unsigned b=0;b<16;++b)
                epoch_count[q]+=tile(b).lo()<=q && q<=tile(b).hi();
            assert(epoch_count[q]==(v+1)*epoch(q));
        }
    }
    constexpr uint64_t limit=1ull<<59;
    for (unsigned n:{1u,47u,48u,49u,33*48u,33*48+1u,34*48u,264*48-1u,264*48u,
                     264*48+1u,48*steps-1,48*steps,48*steps+1}) {
        for (uint64_t first:std::array<uint64_t,4>{0,(1ull<<32)+5,(1ull<<40)-1,limit-n}) {
            unsigned done=0;
            while (done<n) {
                unsigned valid=std::min(n-done,48*steps);
                unsigned v=(valid+47)/48;
                assert(v<=steps && (v-1)*48<valid && valid<=v*48);
                for (unsigned i=0;i<48;++i) {
                    unsigned rel=(v-1)*48+i;
                    if (rel>=valid) continue;
                    uint64_t unit=first+done+rel;
                    assert(unit<limit && (unit*32+31)/32==unit);
                }
                done+=valid;
            }
            assert(first+done==first+n);
        }
    }
}
}

int main() {
    check_pack();
    visits();
    outputs();
    dots();
    boundaries();
    std::puts("mixed production mapping OK");
}
