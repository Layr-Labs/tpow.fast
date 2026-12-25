// Host replay for the three-warpgroup opening, no CUDA device required.
// Compile with the flags recorded in memory/README.md.
#include "../wire_layout.h"
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <algorithm>
#include <array>
#include <random>
#include <vector>
#ifdef NDEBUG
#error Keep assertions enabled
#endif
using namespace tpow_schedule;

static constexpr unsigned visits_max = 39*264;
static unsigned extra_visits(unsigned count) { return 2u*(count/(2u*96u)); }
static void cover() {
    unsigned short hit[visits_max*6]{};
    for (unsigned n=1;n<=visits_max;++n) {
        const unsigned d=extra_visits(n), v=n-d;
        assert(v>0 && d<=106 && d%2==0);
        unsigned tickets=0;
        for (unsigned worker=0;worker<4;++worker)
            for(unsigned index=worker*64;index<6*64*d;index+=1+((index&63u)==63u?3u*64u:0u)) {
                const unsigned group=index>>6;
                assert((group&3u)==worker);
                assert((index&63u)==tickets%64);
                assert(((index>>5)&1)==((index&63u)>=32));
                const unsigned panel=index&31u;
                assert(act_offset_64(0,128*group)+panel*kActStride==act_offset_64(panel,128*group));
                ++tickets;
            }
        assert(tickets==384*d);
        // Exactly the tail intervals omitted from the regular launch.
        for (unsigned worker=0;worker<4;++worker)
            for(unsigned g=worker;g<d*6;g+=4) {
                unsigned group=6*v+g;
                assert(group<n*6 && hit[group]!=n);
                hit[group]=n;
                for(unsigned p=0;p<32;++p) {
                    const size_t a=act_offset_64(p,128*g);
                    assert(a+16384<=size_t(d)*3145728u);
                    assert(a+16383==act_offset_64(p,128*g+127)+127);
                }
            }
        for(unsigned g=6*v;g<n*6;++g) assert(hit[g]==n);
        for(unsigned k=0;k<48;++k) {
            unsigned valid=(n-1)*48+k+1;
            assert((valid+47u)/48==n);
            assert(768*v+768*d>=16*valid && 768*n-16*valid<768);
        }
    }
    const unsigned d=extra_visits(visits_max), v=visits_max-d;
    std::vector<uint8_t> digest(12*visits_max);
    for(unsigned w=0;w<4;++w) {
        for(unsigned step=0;step<3*v+3*d;++step) {
            unsigned run=(step/8)*4+w, phase=step%8;
            assert(!digest[8*run+phase]++);
        }
    }
    assert(std::count(digest.begin(),digest.end(),1)==int(digest.size()));
    std::printf("All %u visit counts and %zu digest phases OK\n",visits_max,digest.size());
}

static void w_routes() {
    uint64_t checked = 0;
    for (unsigned phase : {0x83a5u,0x7c5au}) {
        for(unsigned layer=0;layer<2;++layer)
            for(unsigned p=0;p<32;++p)
                for(unsigned j=0;j<32;++j) {
                    unsigned col=j>>1, y=OpeningPhase::y(p,col,layer,OpeningPhase::pack(phase));
                    for(unsigned q=0;q<4;++q) {
                        unsigned z=(col&2u)|(j&1u),w=((col&4u)>>1u)+(q&1u);
                        unsigned v=((p<<2u)|((col&8u)>>2u))+(q>>1u);
                        unsigned block=y*128+z*16384+w*65536+v*262144;
                        for(unsigned row=0;row<128;++row) for(unsigned r=0;r<32;r+=16) {
                            unsigned off=wire::panel_byte<32>((j&1)*128+row,32*q+r);
                            unsigned i=off>>4;
                            unsigned a=(((phase>>(p>>1))^(0x6996u>>col)^layer)&1u)
                                |((col&1u)<<1u)|(((col&2u)|((i>>8)&1u))<<2u)
                                |((((col&4u)>>1u)|((i>>9)&1u))<<4u)
                                |(((p<<2u)|((col&8u)>>2u)|((i>>10)&1u))<<6u);
                            assert(block+off%4096==4096*a+(i&255)*16);
                            assert((wire::mma_step<32,128>(q)*16+off%4096==q*4096+(i&255)*16));
                            ++checked;
                        }
                    }
                }
    }
    for(unsigned i=0;i<4096;++i) assert(wire::logical(wire::packed(i))==i);
    std::printf("SW32 weight vectors %llu and all wire orders OK\n",(unsigned long long)checked);
}


// The left and right regions in a virtual plane are determined by one
// vote per pair. Compare to the centered addresses in turn_dst and y_pre.
static unsigned line(unsigned strip,unsigned panel,unsigned q,unsigned vote) {
    unsigned off = ((panel&1u)<<7)|((panel&2u)<<5)|((panel>>2)<<8)|(q<<11)|((strip&1u)<<13);
    return off | (((__builtin_popcount(off & (0xaa000u>>7u))+vote)&1u)<<5);
}
static void sectors() {
    unsigned count=0;
    for(unsigned s=0;s<32;++s) for(unsigned vote=0;vote<2;++vote) {
        bool seen[6][512]{};
        for(unsigned g=0;g<6;++g) for(unsigned m=0;m<2;++m) {
            unsigned u=(2*g+m)%12, q=u/3;
            for(unsigned j=0;j<32;++j) for(unsigned h=0;h<2;++h) {
                unsigned plane=2*(u%3)+h;
                unsigned sector=line(s,j,q,vote)/32;
                assert(sector<512 && !seen[plane][sector]);
                seen[plane][sector]=true;
                constexpr int span=32<<20;
                int center=int(line(s,j&~1u,q,vote)*128)+2*(u%3)*span+span/2;
                int target=center+(h?span/2:-span/2)+(j&1)*16384;
                assert(target==int(plane*span+4096*sector));
                ++count;
            }
        }
    }
    std::printf("Final Y2 placement %u sectors OK\n", count);
}
static void pipeline() {
    unsigned steps=0;
    int staged[3]={-1,-1,-1};
    unsigned phases[3]{};
    for (unsigned tile=0;tile<128;++tile) {
        auto issue=[&](unsigned p) {
            assert(staged[p%3]<0 && p<32);
            staged[p%3]=int(p);
        };
        issue(0);issue(1);issue(2);
        for (unsigned p=0;p<32;++p) {
            unsigned s=p%3;
            assert(staged[s]==int(p));
            unsigned phase=(p/3u ^ (s==2u ? 0u : (tile&31u)))&1u;
            assert(phase==(phases[s]++&1u));
            if(p) staged[(p-1)%3]=-1;  // wait_group 1
            if (p>0 && p<30) issue(p+2u);
            ++steps;
        }
        staged[31%3]=-1; // wait_group 0
    }
    // Compare the panel-major consumer with the two former consumers,
    // including odd-turn order, X0 lifetime and exactly one release.
    unsigned reads=0;
    for(unsigned f=0;f<2;++f) for(unsigned col=0;col<2;++col) {
        unsigned wcount[2]{}, slots[8]{}, free[8]{};
        for (unsigned turn=0;turn<visits_max;++turn) {
            unsigned pubs=0, mask[6]{};
            for(unsigned tt=0;tt<8;++tt) {
                unsigned t=8*turn+tt, sweep=t/2;
                unsigned p=tt^((turn&1u)?6u:0u);
                assert(((wcount[t%2]++)&1)==((t>>1)&1));
                for(unsigned sub=0;sub<6;++sub) {
                    unsigned step=turn*3+sub/2, slot=step&7;
                    if(tt==0 && !(sub&1)) { assert(slots[slot]==free[slot]); ++slots[slot]; }
                    assert(slots[slot]==1+free[slot] && slots[slot]==1+step/8);
                    unsigned before=3*f+sub/2;
                    unsigned origin=before*128+(sub&1)*64, row=origin/192;
                    assert(row==2*f+sub/3 && (origin/64)%3==sub%3);
                    unsigned which=4*(sweep&3)+2*col+(t&1);
                    assert(which==4*(tt/2)+2*col+(p&1));
                    assert(p==(2*((tt/2)^((turn&1)?3:0))+(t&1)));
                    assert(!(mask[sub]&(1u<<p)));
                    mask[sub]|=1u<<p;
                    if(tt==7 && (sub&1)) ++free[slot];
                    ++reads;
                }
                if(tt&1) {
                    unsigned pub=2*sweep+(col^(turn&1));
                    assert(pub/8==turn && pub%8==(tt&6)+(col^(turn&1)));
                    ++pubs;
                }
            }
            assert(pubs==4);
            for(unsigned m:mask) assert(m==255);
        }
    }
    std::printf("Helper phases %u and embedding reads %u OK\n",steps,reads);
}


// Map the four accumulator words from a lane to the two 8-row banks.
// Check both bias layouts against the original per-element conversion.
static void finish() {
    constexpr uint32_t m=0x9e3779b1u, seed=0x002a8000;
    std::mt19937 gen(404155);
    unsigned total=0;
    for (unsigned mode=0;mode<2;++mode) for(unsigned sim=0;sim<64;++sim) {
        uint32_t b[128], prior[128], packed[128];
        for(unsigned j=0;j<128;++j) {
            b[j]=gen();
            prior[j^1]=b[j]-(mode?m*seed:0u);
        }
        for(unsigned j=0;j<128;++j) {
            unsigned k=(j&112u)|((j&12u)>>1)|((j&2u)<<2)|(j&1u);
            packed[j^1]=b[k];
        }
        bool seen[8192]{};
        for(unsigned tid=0;tid<128;++tid) {
            unsigned lane=tid&3, row=(tid>>5)*16+(tid&31)/4;
            unsigned vec=wire::xvec<64>(row,lane);
            for(unsigned h=0;h<2;++h) for(unsigned j=0;j<4;++j)
                for(unsigned i=0;i<2;++i) for(unsigned u=0;u<4;++u) {
                    unsigned N=64*h+16*j+2*lane+(u/2)*8+(u&1);
                    unsigned val=mode ? prior[N^1] : packed[64*h+16*j+4*lane+(u^1)];
                    uint32_t c=gen()&((1u<<27)-1u);
                    c-=(1u<<26);
                    unsigned packed_byte=((c+(mode?seed:0u))*m+val)>>24;
                    assert(packed_byte==(c*m+b[N])>>24);
                    unsigned offset=4096*h+vec+i*512+4*j+u;
                    unsigned logical=wire::packed(N);
                    unsigned expect=(logical/64)*4096+(row+8*i)*64+(logical&63);
                    expect^=(expect>>3)&48;
                    assert(offset==expect && !seen[offset]);
                    seen[offset]=true;
                    ++total;
                }
        }
    }
    std::printf("Converted %u bytes through both bias layouts OK\n",total);
}

static int decode(unsigned v) {
    return int(v&127u)-int(v&128u);
}
// Start with an unpermuted input, store all paired weights using the
// native SW32 scatter and read the virtual descriptor at each K step.
// Test both integer matrices and their connecting quantization.
static void numeric() {
    std::mt19937 gen(34976);
    std::array<int,4096> x{},row{},canonical{},staged{};
    std::array<int,4096> packed{};
    std::vector<uint8_t> mem(32u<<20);
    const unsigned phase=0x9ca5;
    for(unsigned k=0;k<4096;++k) {
        x[k]=decode(gen());
        packed[wire::packed(k)]=x[k];
    }
    for(unsigned layer=0;layer<2;++layer) {
        for(unsigned n=0;n<4096;++n) {
            unsigned c=n/256, j=n/128;
            for(unsigned k=0;k<4096;++k) {
                unsigned v=gen()&255;
                row[k]=decode(v);
                unsigned l=wire::packed(k), p=l/128;
                unsigned off=wire::panel_byte<32>(n%256,l%128);
                unsigned tag=(off>>12);
                unsigned side=((phase>>(p>>1))^(0x6996u>>c)^layer)&1;
                unsigned block=((c&1)<<1)|side|(((c&2)|(tag&1))<<2)
                    |((((c&4)>>1)|((tag>>1)&1))<<4)
                    |(((p<<2)|((c&8)>>2)|(tag>>2))<<6);
                mem[(block<<12)+(off&4095)]=uint8_t(v);
            }
            int64_t ref=0;
            for(unsigned k=0;k<4096;++k) ref+=int64_t(x[k])*row[k];
            int a=0x2a8000;
            for(unsigned p=0;p<32;++p) {
                unsigned y=OpeningPhase::y(p,c,layer,OpeningPhase::pack(phase));
                unsigned z=(c&2)|(j&1),w=(c&4)>>1,v=(p<<2)|((c&8)>>2);
                for(unsigned q=0;q<4;++q) {
                    unsigned start=y*128+z*16384+(w+(q&1))*65536+(v+(q>>1))*262144;
                    for(unsigned l=0;l<32;++l) {
                        unsigned i=(n&127)*32+l;
                        int wt=decode(mem[start+(i^((i>>3)&16))]);
                        a+=packed[128*p+32*q+l]*wt;
                    }
                }
            }
            assert(a==ref+0x2a8000);
            unsigned b=gen(),m=0x9e3779b1u;
            canonical[n]=decode((uint32_t(ref)*m+b)>>24);
            staged[wire::packed(n)]=decode((uint32_t(a)*m+(b-m*0x2a8000u))>>24);
            assert(staged[wire::packed(n)]==canonical[n]);
        }
        packed=staged;
        x=canonical;
    }
    std::puts("8192 exact K4096 dot products and quantized outputs OK");
}

// Model every interleaving of the two panel boundaries. The producer
// actions at the start of 0,3,6 precede their own barrier. In particular
// 0 creates a future slot before waiting for a different, current slot.
// For readiness only count productions through a completed panel. This
// is conservative because slot 2 comes from 6 (or the final prelude).
static void coupled() {
    constexpr int n=visits_max, end=8*n, off=24;
    auto created=[](int s) { return s<3 ? s-3 : 8*(s/3-1)+3*(s%3); };
    auto consumed=[](int s) { return 8*(s/3)+7; };
    int done=0;
    for (int i=-3;i<end;++i) {
        const unsigned t=unsigned(i), pos=t&7, turn=t>>3;
        if(i<0 || (pos%3u==0 && turn+1u<n)) {
            int s=i<0 ? i+3 : int((turn+1)*3u+pos/3u);
            assert(s==done++ && created(s)==i);
            if(s>=8) assert(consumed(s-8)<i);
        }
    }
    assert(done==3*n);
    unsigned long long cases=0;
    unsigned pieces[2]{}, waits[2]{};
    for(int turn=0;turn<n;++turn) {
        bool ready[2][3]{};
        unsigned total[2]{};
        for(unsigned pos=0;pos<8;++pos) {
            const unsigned cut=pos%3u==0 ? 4u : 3u;
            const int i=8*turn+int(pos);
            unsigned before=0;
            for(unsigned wg=0;wg<2;++wg)
                for(unsigned sub=wg?cut:0;sub<(wg?6u:cut);++sub) {
                    assert(!(before&(1u<<sub)));
                    before|=1u<<sub;
                    int s=3*turn+int(sub/2);
                    assert(created(s)<i && i<=consumed(s));
                    if(s+8<3*n) assert(created(s+8)>consumed(s));
                    if((pos==0 && !(sub&1u)) || (pos==1 && sub==3)) {
                        assert(!ready[wg][sub/2]);
                        ready[wg][sub/2]=true;
                        ++waits[wg];
                    }
                    assert(ready[wg][sub/2]);
                    ++total[wg];
                }
            assert(before==63);
        }
        assert(total[0]==27 && total[1]==21);
        pieces[0]+=total[0]; pieces[1]+=total[1];
    }
    assert(waits[0]==n*2 && waits[1]==n*2);
    std::printf("Panel split %u+%u with %u readiness checks OK\n",
                pieces[0],pieces[1],waits[0]+waits[1]);
    std::vector<uint64_t> seen(end+4);
    seen[0]=uint64_t(1)<<off;
    for(int a=-3;a<=end;++a) for(int b=std::max(-3,a-off); b<=std::min(end,a+off);++b) {
        if(!(seen[a+3]&(uint64_t(1)<<(b-a+off)))) continue;
        ++cases;
        if(a==end && b==end) continue;
        auto allow=[&](int i,int j) {
            if(i==end) return false;
            if(i<0) return true;
            if(i%8==0 && j<=created(3*(i/8)+2)) return false;
            if(i%8%3==0 && i/8+1<n) {
                int s=(i/8+1)*3+i%8/3;
                if(s>=8 && j<=consumed(s-8)) return false;
            }
            return true;
        };
        bool canA=allow(a,b),canB=allow(b,a);
        assert(canA||canB);
        assert(std::abs(a-b)<off);
        if(canA) seen[a+4]|=uint64_t(1)<<(b-a+off-1);
        if(canB) seen[a+3]|=uint64_t(1)<<(b-a+off+1);
    }
    assert(seen.back()&(uint64_t(1)<<off));
    for(unsigned q=0;q<256;++q) {
        unsigned offset=q*32, swizzle=offset^((offset>>3)&48u);
        assert(swizzle<8192 && (swizzle^16u)<8192);
        for(unsigned j=0;j<2;++j) {
            unsigned addr=swizzle^(j*16);
            assert((addr^((addr>>3)&48u))==offset+j*16);
        }
    }
    std::printf("Checked %llu pairs of panel boundaries with %d steps per block\n",cases,done);
}

int main() { coupled(); numeric(); cover(); w_routes(); sectors(); pipeline(); finish(); }
