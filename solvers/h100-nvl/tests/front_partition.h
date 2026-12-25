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
static unsigned extra_visits(unsigned count) { return 2u*(count/(2u*72u)); }
static void cover(unsigned period=72u) {
    auto extra_visits=[period](unsigned n) { return 2u*(n/(2u*period)); };
    unsigned short hit[visits_max*6]{};
    for (unsigned n=1;n<=visits_max;++n) {
        const unsigned d=extra_visits(n), v=n-d;
        assert(v>0 && d<=142 && d%2==0);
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

// Two X0 slabs and two W0 pairs per CTA. The X0 prepass writes
// global addresses and the online writer targets shared memory.
static void staged_input() {
    const unsigned max_d=142, n=visits_max-extra_visits(visits_max);
    static_assert(49152+65536+256+8192 <= 122*1024);
    static_assert(122*1024+3*32768+512 <= 226*1024);
    assert(n==visits_max-max_d);
    for (unsigned id=0;id<256;++id) {
        assert((id&128u)*32u==4096u*(id/128u));
        unsigned row=((id>>1u)&112u)|((id>>2u)&7u);
        assert(row==(id/128u)*64u+(id/32u%4u)*16u+id%32u/4u);
    }
    unsigned long long count=0;
    for (unsigned f=0;f<2;++f) for (unsigned col=0;col<2;++col) {
        struct Buffer { int tag=-1; unsigned posts=0, reads=0; };
        Buffer slab[2],wp[2];
        auto copy=[&](unsigned turn){
            if (turn>=n) return;
            Buffer& r=slab[turn&1];
            if (turn>=2) assert(r.reads==48 && r.tag==int(turn)-2);
            r.reads=0; r.tag=int(turn);
            assert((r.posts++&1u)==((turn>>1)&1u));
            size_t a=(2*turn+f)*24576u;
            assert(a+24576<=size_t(n)*49152u);
            for(unsigned tile=0;tile<3;++tile) {
                unsigned i=(6*turn+3*f+tile)*256;
                assert(size_t(i)*32==a+8192*tile);
                assert((i+255)*32u<size_t(n)*49152u);
            }
        };
        auto post=[&](unsigned pair){
            Buffer& w=wp[pair&1];
            if(w.tag>=0) {
                assert((w.tag^int(pair))==2);
                // The first pairs are replaced after one use. Later
                // pairs also serve the opening of the return sweep.
                assert(w.reads==12u*(w.posts==1?1u:2u));
            }
            w.tag=int(pair);w.reads=0;
            assert((w.posts++&1u)==(pair>>1));
        };
        copy(0); post(0); copy(1); post(1);
        for(unsigned turn=0;turn<n;++turn) {
            Buffer& r=slab[turn&1];
            assert(r.tag==int(turn) && ((r.posts-1)&1u)==((turn>>1)&1u));
            unsigned pubs=0, seen[6]{};
            for(unsigned chunk=0;chunk<4;++chunk) {
                unsigned pair=chunk^((turn&1)?3u:0u);
                Buffer& w=wp[pair&1];
                assert(w.tag==int(pair) && ((w.posts-1)&1u)==(pair>>1));
                for(unsigned lane=0;lane<3;++lane)
                    for(unsigned p=0;p<2;++p)
                        for(unsigned wg=0;wg<2;++wg) {
                            unsigned slot=3*(turn&1u)+lane;
                            assert(slot*8192+wg*4096+4096<=49152);
                            unsigned input=(6*turn+3*f+lane)*128+wg*64;
                            unsigned row=2*f+(2*lane+wg)/3;
                            assert(input/192==turn*4+row);
                            unsigned wanted=(4*chunk+2*col+p)^((turn&1)?12u:0u);
                            assert(4*w.tag+2*col+p==wanted);
                            unsigned idx=lane*2+wg, bit=1u<<(2*pair+p);
                            assert(!(seen[idx]&bit));
                            seen[idx]|=bit;
                            ++r.reads; ++w.reads; ++count;
                        }
                unsigned writer=2*(4*turn+chunk)+(col^(turn&1));
                assert(writer/8==turn && (writer&7u)==2*chunk+(col^(turn&1)));
                ++pubs;
                if(chunk<2) post(pair^2);
                if(chunk==3) copy(turn+2);
            }
            assert(pubs==4);
            for(auto x:seen) assert(x==255);
        }
    }
    // SW64 permutes 16-byte vectors inside every tile. Include both
    // limits and a point on each side of the largest group boundary.
    for(unsigned t:{0u,1u,2u,3u,6*n-2,6*n-1}) {
        bool hit[512]{};
        for(unsigned q=0;q<256;++q) for(unsigned j=0;j<2;++j) {
            unsigned global=(t*256u+q)*32u;
            unsigned local=q*32u;
            unsigned dst=global^((global>>3u)&48u)^(j*16u);
            unsigned ref=local^((local>>3u)&48u)^(j*16u);
            assert(dst==8192*t+ref && ref<8192 && !hit[ref/16]);
            hit[ref/16]=true;
        }
    }
    std::printf("Staged X0 and W0 checked %llu embedding products and both phases\n",count);
}


// Publisher sweeps, a single pair of flags per consumer visit,
// separately credited halves and both physical X1 slots.
static void x1_slots() {
    unsigned reads=0, flags=0;
    for(unsigned ph=0;ph<2;++ph) {
        int at[16*512]{};
        auto start=[&](unsigned i) {
            unsigned j=(i&~63u)+(i&15u)*4u+((i>>4u)&3u);
            unsigned p=j>>3u;
            return p*512u+(j&7u)*32u+4u+(((ph^j^(j>>2))&1u)<<3u);
        };
        for(unsigned v=0;v<2;++v) for(unsigned r=0;r<4;++r)
            for(unsigned n=0;n<16;++n) {
                unsigned i=64*v+16*r+n, q=start(i);
                assert(q/512==8*v+n/2);
                for(unsigned z=0;z<12;++z) {
                    unsigned sector=q+(z&1u)*256u+(z>>1)*3u;
                    assert(sector/512==q/512 && sector<16*512);
                    assert(!at[sector]);
                    assert((__builtin_popcount(sector&0xabu)&1u)==ph);
                    at[sector]=int(12*i+z+1);
                }
            }
        for(unsigned v=0;v<2;++v) for(unsigned f=0;f<2;++f)
            for(unsigned sub=0;sub<6;++sub) {
                unsigned row=2*f+sub/3u;
                for(unsigned c=0;c<2;++c) for(unsigned a=0;a<4;++a)
                    for(unsigned p=0;p<2;++p) {
                        unsigned col=4*a+2*c+p;
                        unsigned i=64u*v+row*16u+col;
                        for(unsigned h=0;h<4;++h) {
                            unsigned sector=start(i)+(sub%3)*6u+(h>>1)*256u+(h&1u)*3u;
                            unsigned tx=(col^(v?12u:0u))*2u;
                            unsigned idx=64*v+row*16u+((tx^(v?24u:0u))>>1u);
                            unsigned z=(sub%3)*2u+(h&1u), rank=(h>>1u)*2u+z/3u;
                            assert(sector==start(idx)+(rank>>1u)*256u+(rank&1u)*9u+3u*(z%3u));
                            assert(at[sector]==int(12*i+2*z+(h>>1u)+1));
                            at[sector]=0;
                            ++reads;
                        }
                    }
            }
        for(int x:at) assert(!x);
    }
    for(unsigned v=0;v<visits_max;++v) for(unsigned f=0;f<2;++f) {
        unsigned ix=v?2*(8*(v-1)+14u):12u;
        assert(ix%4u==0);
        for(unsigned col=0;col<2;++col) {
            unsigned last=ix+2u*(col^(v&1u))+f;
            for(unsigned c=0;c<4;++c) {
                unsigned seq=4*v+c;
                unsigned pub=2u*(2*seq+(col^(v&1u)))+f;
                assert(pub<=last && last<16*visits_max);
                if(c==3) assert(pub==last);
                if(seq>=8 && !(c&1u)) {
                    unsigned ret=2*((seq-8)/2)+f;
                    assert(ret==2*(2*(v-2)+c/2)+f);
                    // The credit belongs to the last use of this
                    // same bank, before the next consumer wait.
                    unsigned q=8*(v-2)+(c?7u:3u);
                    assert(ret==2*(q/4)+f);
                }
                ++flags;
            }
        }
    }
    std::printf("Two X1 turns, %u routed sectors and %u ordered flags OK\n",reads,flags);
}


// The single-return protocol uses only the last publication of each
// writer. A reader returns after the final transfer into shared memory.
// Simulate early writers that fill both free banks before any returns.
static void x1_complete() {
    unsigned reads=0, flags=0, free_posts=0;
    for(unsigned f=0;f<2;++f) {
        std::vector<uint8_t> ready(4*visits_max), retired(2*visits_max);
        struct Bank { unsigned tag=~0u, sets=0; };
        Bank live[2][2];
        unsigned released[2][8]{};
        auto produce=[&](unsigned v, unsigned col) {
            Bank& b=live[v%2][col];
            if(v>=2) {
                unsigned credit=2*((4*v-8)/4)+f;
                assert(retired[credit]==32 && b.tag==v-2);
            }
            b.tag=v; b.sets=0;
            unsigned joins=0;
            for(unsigned c=0;c<4;++c) for(unsigned lane=0;lane<3;++lane) {
                unsigned step=v*3+lane, slot=step&7u;
                assert(released[col][slot]==step/8);
                for(unsigned group=0;group<2;++group) for(unsigned p=0;p<2;++p) {
                    unsigned wp=2*(c^((v&1u)?3u:0u))+p;
                    assert(4*c+2*col+p==((4*(wp/2)+2*col+(wp&1u))^((v&1u)?12u:0u)));
                    ++b.sets;
                }
                if (c==3u) {
                    ++joins;
                    if (lane==2u) {
                        unsigned i=2*(2*v+col)+f;
                        assert(b.sets==48 && i<4*visits_max && !ready[i]);
                        ready[i]=1; ++flags;
                    }
                    ++released[col][slot];
                }
            }
            assert(joins==3);
        };
        for(unsigned v=0;v<2;++v) for(unsigned col=0;col<2;++col) produce(v,col);
        for(unsigned v=0;v<visits_max;++v) {
            unsigned base=v?4u*((v-1)+1u):0u;
            assert(!(base&3u) && ready[base+f] && ready[base+2u+f]);
            for(unsigned r=0;r<32;++r) {
                for(auto& b:live[v&1u]) assert(b.tag==v && b.sets==48);
                for(unsigned t=0;t<16;++t) {
                    ++reads;
                    if(t==14u) {
                        // This warp has acquired the t=15 transfer barrier.
                        ++retired[2*v+f];
                        ++free_posts;
                    }
                }
                if (r<31u) assert(retired[2*v+f]<32);
            }
            if(v+2<visits_max) for(unsigned col:{1u,0u}) produce(v+2,col);
        }
    }
    assert(reads==visits_max*64*16 && flags==visits_max*4 && free_posts==visits_max*64);
    std::printf("Whole X1 readiness %u, reader transfers %u, credits %u OK\n",flags,reads,free_posts);
}


// Check reuse of the private A subtiles in the second shared stage.
// Each group's t15 A includes two 8192-byte slices. Model each
// permutation of retirement, including the two new asynchronous posts.
static void inline_refills() {
    constexpr unsigned panel=57344u, width=114688u;
    std::array<int,3> order{0,1,2};
    unsigned tests=0;
    do {
        std::vector<int> data(width,-3);
        bool done[3]{};
        auto owner=[](unsigned offset) {
            unsigned off=offset%panel;
            return off>=24576u ? 3u : off/8192u;
        };
        auto copy=[&](unsigned wg,unsigned dst,unsigned src,unsigned size) {
            assert(dst%1024==0 && dst+size<=width && size%16==0);
            for(unsigned k=0;k<size;++k) {
                unsigned i=dst+k;
                assert(done[wg] && owner(i)==wg && data[i]==-3);
                data[i]=int(src+k);
            }
        };
        for(unsigned wg:order) {
            for(unsigned i=0;i<width;++i) {
                if(owner(i)==wg || owner(i)==3u) assert(data[i]==-3);
            }
            done[wg]=true;
            if(wg==2) {
                copy(2,16384u,12288u,8192u);
                copy(2,panel+16384u,4096u,8192u);
            }
            if(wg==0) copy(0,0u,0u,4096u);
            // Each reader must finish t15 and wait on the common
            // signal. WG0 also consumes its own signal.
            for(unsigned reader=0;reader<3;++reader) if(done[reader] && done[2]) {
                unsigned a=reader ? panel+12288u+4096u*reader : 0u;
                for(unsigned i=0;i<4096;++i) {
                    unsigned j=i^((i>>3u)&48u);
                    assert(data[a+j]==int(reader*4096u+j));
                }
                for(unsigned i=0;i<8192;++i)
                    assert(data[16384u+i]==int(12288u+i));
                ++tests;
            }
        }
        assert(std::count(data.begin(),data.end(),-3)==int(width-20480u));
    } while(std::next_permutation(order.begin(),order.end()));

    for(unsigned total=1; total<=visits_max; ++total) {
        unsigned n4=total<264u ? 0u : (total*120u/visits_max)&~1u;
        unsigned n5=total<264u ? 0u : (total*138u/visits_max)&~1u;
        unsigned n=total-n4-n5;
        assert(n>0 && n<=total && n+2*((n4+n5)/2)==total);
        for(unsigned role=0;role<2;++role) {
            // Role 0 here denotes L1, role 1 denotes L2.
            unsigned d=2+role, prime=std::min(n,d);
            unsigned shared=prime, local=0, published=prime;
            for(unsigned it=0; it+d<n;++it) {
                unsigned target=it+d;
                assert((shared&1u)==(role^(it&1u)));
                assert((local&1u)==(it&1u));
                if(target>=3u) {
                    assert((target-3u)%3u==target%3u);
                    assert(target-3u<=it);
                }
                ++shared; ++local;
                // Publication is at t4 of the next visit of that worker.
                assert(it+1<n && it+1+(role?2u:1u)==target);
                assert(published==target);
                ++published;
            }
            assert(shared==n && local==n-prime && published==n);
        }
    }

    for(unsigned bit=0;bit<2;++bit) {
        unsigned seen[24u*512u]{};
        for(unsigned slot=0;slot<3; ++slot) for(unsigned hp=0;hp<32;++hp)
            for(unsigned row=0;row<4;++row) {
                unsigned j=slot*64u+(hp/2u)*4u+row;
                unsigned start=(j/8)*512u+(j&7u)*32u+4u+(((j^(j>>2)^bit)&1u)<<3);
                for(unsigned wg=0;wg<3;++wg) for(unsigned h=0;h<2;++h) {
                    unsigned z=2*wg+h, writer=start+256*(hp&1u)+6*wg+3*h;
                    unsigned rank=2*(hp&1u)+z/3;
                    unsigned reader=start+(rank>>1)*256u+(rank&1u)*9u+3*(z%3u);
                    assert(writer==reader && writer<24u*512u && !seen[writer]++);
                    assert((__builtin_popcount(writer&0xabu)&1u)==bit);
                }
            }
    }
    std::printf("Checked %u private stage reads, 6 retirement orders, two phases and %u visit counts\n",tests,visits_max);
}

// Model a producer that is allowed to fill any currently available
// half. A consumer starts only after both halves have been published.
static void x1_three_halves() {
    unsigned reads=0, flags=0, credits=0;
    for(unsigned f=0;f<2;++f) {
        std::vector<uint8_t> ready(4*visits_max), retired(4*visits_max);
        unsigned slots[3][2][2][8]{};
        unsigned next=0;
        auto fill=[&]() {
            while(next<2*visits_max) {
                unsigned v=next/2, b=next%2, seq=4*v+2*b;
                unsigned q=2*((seq>=6?seq-6:0)/2)+f;
                if(seq>=6 && retired[q]!=32) break;
                if(next>=3) assert(q==2*(next-3)+f);
                for(unsigned col:{1u,0u}) {
                    for(unsigned r=0;r<2;++r)
                        for(unsigned ch=0;ch<2;++ch) for(unsigned p=0;p<2;++p) {
                            unsigned c=8*b+4*ch+2*col+p;
                            unsigned i=64*(v%3)+(2*f+r)*16u+c;
                            unsigned j=((i&~63u)+(i%16u)*4+((i>>4)&3u))%96u;
                            assert(j/32==next%3 && j%32==((c&7u)*4+2*f+r));
                            unsigned& tag=slots[j/32][col][r][c&7u];
                            assert(tag==(next>=3?next-2:0));
                            tag=next+1;
                        }
                    if(b==1) {
                        unsigned i=4*v+2*col+f;
                        assert(!ready[i]); ready[i]=1; ++flags;
                    }
                }
                ++next;
            }
        };
        fill();
        for(unsigned v=0;v<visits_max;++v) {
            assert(ready[4*v+f] && ready[4*v+2+f]);
            for(unsigned b=0;b<2;++b) {
                unsigned s=2*v+b;
                assert(next==std::min(s+3,2*visits_max));
                for(unsigned r=0;r<32;++r) {
                    for(unsigned t=8*b;t<8*b+8;++t) {
                        unsigned kt=t^((v&1u)?14u:0u);
                        unsigned x=kt^((v&1u)?12u:0u);
                        unsigned j=(64*(v%3)+4*x+2*f+r/16)%96;
                        assert(j/32==s%3 && x/8==b);
                        assert(slots[j/32][(x>>1)&1u][r/16][x&7u]==s+1);
                        ++reads;
                    }
                    // Credit after the last transfer, which is checked
                    // from t6 or t14 by the returning warp.
                    unsigned q=8*v+(8*b+6)/2;
                    ++retired[2*(q/4)+f]; ++credits;
                    if(r<31 && s+3<2*visits_max) {
                        unsigned old=next; fill(); assert(next==old);
                    }
                }
                assert(retired[2*s+f]==32);
                fill();
            }
        }
        assert(next==2*visits_max);
    }
    assert(reads==visits_max*64*16 && flags==visits_max*4 && credits==visits_max*128);
    std::printf("Three half-slots, %u starts, %u reader transfers and %u returns OK\n",flags,reads,credits);
}

// The earliest possible reuse schedule with one cumulative counter
// per pair per bank. Each reader is represented by one return.
static void x1_epochs() {
    unsigned messages=0,reads=0,publications=0,top=0;
    for(unsigned n: {1u,2u,3u,4u,5u,17u,263u,264u,265u,visits_max-1u,visits_max}) {
        unsigned counters[128]{}, stamp[128][2]{};
        auto word=[](unsigned v,unsigned p){return 32*((v&1u)*2+p);};
        auto prior=[](unsigned v){return (v&~1u)*32u;};
        auto write=[&](unsigned v,unsigned p) {
            unsigned k=word(v,p);
            assert(k<128u && k%32==0 && counters[k]==prior(v));
            unsigned order=(v^p)&1u;
            for(unsigned j : {order,order^1u}) {
                // Both publishers can pass the previous-visit test,
                // even if the second observes the first publication.
                assert(counters[k]>=prior(v) && counters[k]<prior(v)+32u);
                assert(stamp[k][j]==(v>=2?v-1:0u));
                stamp[k][j]=v+1;
                counters[k]+=16u;
                ++publications;
            }
            assert(counters[k]==prior(v)+32u);
        };
        for(unsigned v=0;v<std::min(n,2u);++v) for(unsigned p=0;p<2;++p) write(v,p);
        for(unsigned v=0;v<n;++v) for(unsigned p:{1u,0u}) {
            unsigned k=word(v,p);
            for(unsigned r=0;r<32;++r) {
                unsigned goal=prior(v)+32u;
                assert(counters[k]>=goal && counters[k]<prior(v+2));
                assert(stamp[k][0]==v+1 && stamp[k][1]==v+1);
                // Even if all others have returned, this reader
                // holds the bank across all 16 transfers.
                for(unsigned t=0;t<16;++t) {
                    unsigned c=(t^((v&1)?2u:0u))>>1&1u;
                    assert(stamp[k][c]==v+1);
                    ++reads;
                }
                ++counters[k]; ++messages;
                assert((counters[k]>=prior(v+2))==(r==31));
                top=std::max(top,counters[k]);
            }
            if(v+2<n) write(v+2,p);
        }
        // The non-front pair uses a word per eight column pairs.
        constexpr unsigned stride=(visits_max+31u)&~31u;
        constexpr unsigned reserved=(stride/8u+63u)&~31u;
        assert(128u<=reserved && (n+7u)/8u<=reserved);
    }
    assert(top==329472u && 16u*messages==reads && publications*16==messages);
    std::printf("Four cumulative words, %u publications, %u reads, %u returns, max %u OK\n",
                publications,reads,messages,top);
}

// Model a square with the first warp of WG1 handling local joins only when
// this rank also issues W. All three groups read both panels in a slot.
// In this test 'rank' is the cluster rank and t counts steps across visits.
static bool join_simulation(unsigned visits, unsigned fault) {
    auto row=[](unsigned r){return (0xe44e4ee4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0x0f5aa5f0u>>(2*r))&3u;};
    auto weight=[&](unsigned r,unsigned t){return row(r)/2==t%2;};
    auto leader=[&](unsigned r,unsigned t){return (weight(r,t)||fault==1)?1u:0u;};
    constexpr unsigned post=0, ready=1, mma=2, retire=5, join=8, nodes=9;
    const unsigned steps=visits*16;
    auto id=[](unsigned t,unsigned rank,unsigned op) {
        return nodes*(16*t+rank)+op;
    };
    std::vector<std::vector<unsigned>> after(nodes*16*steps);
    std::vector<unsigned> pending(after.size());
    auto edge=[&](unsigned a,unsigned b){after[a].push_back(b);++pending[b];};
    for (unsigned t=0;t<steps;++t) {
        unsigned count[16]{};
        for (unsigned r=0;r<16;++r) {
            unsigned mask=0;
            const unsigned take = leader(r,t);
            // The test enumerates the real 384-thread block, including
            // the two arrivals that continue without a local wait.
            unsigned participants=0,waiters=0;
            for (unsigned i=0;i<384;++i) {
                unsigned lane=i&127u;
                if (lane>=32u) continue;
                ++participants;
                const unsigned meta=(col(r)<<4u)|(row(r)<<2u)|(t&1u);
                const unsigned high=(meta&8u)<<4u;
                const unsigned check=i^high^(((t&1u)^1u)<<7u);
                if (fault!=1) assert((check<32)==((i^(128u*take))<32));
                const unsigned key=(i>>7u)^(row(r)>>1u);
                const unsigned word=(key^((t&1u)^1u))<<7u;
                if (fault!=1) assert((word<32)==((i^(128u*take))<32));
                if ((i^(128u*take))>=32) continue;
                ++waiters;
                if ((fault==2 ? i:lane) - 2*(t&1u)>=5u) continue;
                unsigned code=(row(r)&2u)?0x10ca6feu:0xfeca610u;
                unsigned target=r^((code>>(4*(i&7u)))&15u);
                if (mask>>target&1u) return false;
                mask|=1u<<target;
                ++count[target];
                if (t+2<steps) edge(id(t,r,join),id(t+2,target,post));
            }
            assert(participants==96 && waiters==32);
            for (unsigned w=0;w<16;++w) {
                bool receives=row(r)==row(w) || (col(r)==col(w)&&weight(w,t));
                if (receives) edge(id(t,w,post),id(t,r,ready));
                bool remote=receives && (w!=r || weight(w,t));
                if (remote != bool(mask>>w&1u)) return false;
            }
            if (take && !(mask>>r&1u)) return false;
            if (t+1<steps) {
                edge(id(t,r,post),id(t+1,r,post));
                edge(id(t+1,r,post),id(t,r,mma));
            }
            if (t%16u==15u) edge(id(t,r,mma+2),id(t,r,mma+1));
            for (unsigned g=0;g<3;++g) {
                unsigned a=id(t,r,mma+g),b=id(t,r,retire+g);
                edge(id(t,r,ready),a);
                edge(a,b);
                if (g==2 && !(t&1u)) {
                    // Group two posts the odd step before retiring the even step.
                    edge(a,id(t+1,r,mma+2));
                    edge(id(t+1,r,mma+2),b);
                    edge(b,id(t+1,r,retire+2));
                }
                edge(b,id(t,r,join));
                const auto end=g==take?id(t,r,join):b;
                if (g==0 && t+2<steps) edge(end,id(t+2,r,post));
                if ((g!=2 || (t&1u)) && t+1<steps) edge(end,id(t+1,r,mma+g));
            }
            if (fault==3 && !t && r==0) edge(id(t+2,r,post),id(t,r,join));
        }
        for(unsigned r=0;r<16;++r) if(count[r]!=(weight(r,t)?7u:3u)) return false;
    }
    std::vector<unsigned> q;
    for(unsigned i=0;i<pending.size();++i) if(!pending[i]) q.push_back(i);
    for(size_t h=0;h<q.size();++h)
        for(unsigned j:after[q[h]]) if(!--pending[j]) q.push_back(j);
    return q.size()==pending.size();
}
static void check_joins() {
    unsigned rounds=0;
    for (unsigned n:{1u,2u,3u,4u,5u,17u,39u}) {
        assert(join_simulation(n,0));
        rounds+=16*16*n;
    }
    for (unsigned i=1;i<=3;++i) assert(!join_simulation(2,i));
    std::printf("Alternating local collector, %u blocks x steps, %u votes, three faults OK\n",
                rounds,5*rounds);
}

// Model publication by a single rank of each row only after every contributor
// has released. The final publication uses all three warpgroups directly.
static void row_publications() {
    auto row=[](unsigned r){return (0xe44e4ee4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0x0f5aa5f0u>>(2*r))&3u;};
    for (unsigned q=0;q<4;++q) {
        assert(row(q)==q);
        unsigned src=0;
        for (unsigned r=0;r<16;++r) if(row(r)==q) src|=1u<<col(r);
        assert(src==15);
    }
    // A publisher can itself be the last arrival. Check each local order
    // and each possible order of the four reductions across the row.
    int p[4]={0,1,2,3};
    unsigned combos=0;
    do {
        int f[4]={0,1,2,3};
        do {
            unsigned word=0;
            unsigned visible=0;
            for (unsigned k=0;k<4;++k) {
                unsigned bitset=0;
                for (unsigned j=0;j<4;++j) {
                    assert(word<48);
                    bitset|=1u<<p[j];
                    assert((bitset==15)==(j==3));
                }
                visible|=bitset<<(4*f[k]);
                word+=12;
                assert((word==48)==(k==3));
                assert((word==48)==(visible==65535));
            }
            ++combos;
        } while(std::next_permutation(f,f+4));
    } while(std::next_permutation(p,p+4));
    std::mt19937 rng(5068);
    unsigned total=0,local=0,global=0,end=0,max_word=0;
    for (unsigned n:{1u,2u,3u,4u,133u,264u,10295u,10296u}) {
        for (unsigned q=0;q<4;++q) {
            const unsigned representative = col(q);
            unsigned phase[4]{}, word=0;
            for (unsigned v=0;v<n;++v) {
                // Step fourteen's Y1 reuse gate precedes all output stores.
                assert(word==v*64u);
                unsigned ready[4]{},owners=0;
                bool own[4]{};
                std::array<unsigned,16> order{};
                for (unsigned j=0;j<16;++j) order[j]=j;
                std::shuffle(order.begin(),order.end(),rng);
                for (unsigned j:order) {
                    assert(word<v*64u+48);
                    owners |= 1u<<j;
                    if (v+1==n) {word+=3; end+=3; continue;}
                    unsigned c=j/4;
                    assert(phase[c]==v);
                    if (j%4==representative) own[c]=true;
                    else {++local; ++ready[c];}
                    if (own[c] && ready[c]==3) {
                        assert(((owners>>(4*c))&15u)==15u);
                        ++phase[c];
                        word+=12;
                        ++global;
                    }
                }
                assert(owners==65535 && word==v*64u+48);
                for (unsigned r=0;r<16;++r) {
                    assert(word<(v+1u)*64u);
                    ++word;
                }
                max_word=std::max(word,max_word);
                ++total;
            }
        }
    }
    assert(max_word==658944 && local==global*3 && combos==576 && end==8*4*48);
    std::printf("Y1 row joins: %u orders, %u rows, %u local, %u global, %u final, max %u OK\n",
                combos,total,local,global,end,max_word);
}

// Reconstruct both K32 register fragments independently of the prepass.
// Then compare 64-term signed products to the recentered unsigned branch.
static void register_embedding() {
    static_assert(129u*1024u+3u*32768u+512u<=231520u);
    std::mt19937 rnd(77219);
    uint8_t input[128][64],staged[256][2][16];
    int8_t weight[64];
    unsigned products=0,bytes=0;
    for (unsigned real=0;real<=256;++real) {
        for (unsigned i=0;i<256;++i) for (unsigned k=0;k<32;++k)
            input[i/2][(i&1u)*32+k]=i<real ? uint8_t(rnd()) : 0;
        for (unsigned t=0;t<256;++t) {
            unsigned r=(t>>5)*16+(t&31u)/4u;
            for (unsigned h=0; h<2; ++h) for (unsigned z=0; z<16; ++z) {
                unsigned k=h*32u+4u*(t%4u)+16u*(z>>3)+(z&3u);
                staged[t][h][z]=input[r+8*((z>>2)&1u)][k]^128u;
            }
        }
        for(unsigned r=0;r<128;++r) {
            int32_t acc=0, unsigned_acc=0, sum=0;
            for(unsigned k=0;k<64;++k) {
                const unsigned lane=(r/16u)*32u+(r%8u)*4u+((k/4u)%4u);
                const unsigned loc=(k&3u)+((r&8u)>>1u)+((k&16u)>>1u);
                const unsigned a=staged[lane][k/32][loc];
                const int b=int8_t(input[r][k]);
                assert(int(a)==b+128);
                weight[k]=int8_t(rnd());
                acc+=b*weight[k];
                unsigned_acc+=int(a)*weight[k];
                sum+=weight[k]; ++bytes;
            }
            const uint32_t bias=rnd(), mul=0x9e3779b1u;
            const uint32_t folded=bias-mul*uint32_t(128*sum);
            assert(uint32_t(acc)*mul+bias==uint32_t(unsigned_acc)*mul+folded);
            ++products;
        }
    }
    unsigned starts=0, flags=0;
    for (unsigned n=1;n<=visits_max;++n) {
        unsigned d=2*(n/160u),v=n-d;
        assert(d<=128 && d%2==0 && v>0);
        unsigned loaded[16]{};
        for (unsigned block=0;block<6*v;++block) {
            for(unsigned c=block;c<16;c+=6*v) ++loaded[c];
            if (block>=16u) break;
        }
        for (auto k:loaded) assert(k==1u);
        assert(4u*(6u*d/4u)==6u*d);
        assert((6u*v*256u)*32u<=visits_max*49152u);
        assert((6u*v+6u*d)*128u==768u*n);
        assert((v+d)*3u==n*3);
        starts+=v;
        flags+=4*v;
    }
    unsigned checks=0;
    for(unsigned turn=0;turn<2;++turn) {
        bool seen[12][16]{};
        bool ready[4]{};
        for(unsigned pair=0;pair<2;++pair) for(unsigned col=0;col<2;++col) {
            assert(!ready[2*col+pair]); ready[2*col+pair]=true;
            for(unsigned m=0;m<3;++m) for(unsigned wg=0;wg<2;++wg)
                for(unsigned p=0;p<8;++p) {
                    const unsigned u=pair*6+m*2+wg;
                    const unsigned nc=4*(p/2)+2*col+(p&1u);
                    const unsigned phys=nc^(turn*12u);
                    assert(u<12 && phys<16 && !seen[u][phys]);
                    seen[u][phys]=true;
                    for(unsigned half=0;half<2;++half) {
                        unsigned panel=p*2u+half;
                        for(unsigned g=0;g<2;++g) {
                            unsigned old_g=2*half+g;
                            assert(panel*8192+g*4096==p*16384+old_g*4096);
                            assert(half*1048576u+g*12288u==(old_g>>1)*1048576u+(old_g&1u)*12288u);
                            assert(nc*64u+half*32u+g*16u==nc*64u+old_g*16u);
                        }
                    }
                    unsigned chunk=phys/4,wp=(chunk^(turn?3u:0))*2u+(phys&1u);
                    assert(wp==p && nc==4*(wp/2)+2*col+wp%2u);
                    for(unsigned l=0;l<256;++l) {
                        unsigned i=(l&240u)|((l&12u)>>1u)|((l&2u)<<2u)|(l&1u);
                        unsigned src=(l/16u)*16u+((l/4u)%4u)*2u+((l%4u)/2u)*8u+l%2u;
                        assert(i==src); ++checks;
                    }
                }
        }
        for (auto& row:seen) for(auto x:row) assert(x);
        for (auto x:ready) assert(x);
    }
    assert(flags==4u*starts);
    std::printf("RS: %u bytes, %u signed products, %u bias cases, %u row publications OK\n",
                bytes,products,checks,flags);
}

static void three_producers() {
    constexpr unsigned D=2u*(visits_max/312u), V=visits_max-D;
    static_assert(D==66 && V==10230);
    static_assert(192u*1024u+256u+6144u+32u*132u*4u<=231520u);
    for(unsigned n=1;n<=visits_max;++n) {
        const unsigned d=2u*(n/312u), v=n-d;
        assert(v>0 && d<=D && v+d==n);
        for(unsigned t=0;t<8u*d;++t) {
            unsigned r=t>>1u;
            assert(v+r/4u<n);
            for(unsigned p:{0u,31u}) {
                assert(act_offset_tile_64(p,r)==act_offset_64(p,192*r));
                assert(act_offset_tile_64(p,r)+24576u<=size_t(d)*3145728u);
                assert(act_offset_tile_64(p,0)+24576u<=4u*524288u);
            }
        }
    }
    // A block produces five full columns and an assigned third of column 15.
    unsigned long long stores=0;
    for(unsigned turn=0;turn<2;++turn) {
        std::vector<unsigned> x(64u*3072u);
        for(unsigned owner=0; owner<3u;++owner) {
            unsigned nproducts=0;
            for(unsigned row=0;row<6;++row) for(unsigned p=0;p<5u+unsigned(row/2u==owner);++p) {
                unsigned logical=p==5u?15u:owner*5u+p;
                unsigned col=logical^(turn?12u:0u);
                ++nproducts;
                for(unsigned tid=0;tid<256;++tid) {
                    const unsigned u=2u*row+tid/128u;
                    const unsigned rr=(tid/32u%4u)*16u+tid%32u/4u;
                    for(unsigned g=0;g<4;++g) for(unsigned k=0;k<2;++k) {
                        unsigned off=wire::xvec<64>(rr,tid&3u)+k*512u;
                        assert(off==wire::xvec<64>(rr+8u*k,tid&3u));
                        unsigned slot=(u/3u)*16u+col;
                        unsigned sector=(g/2u)*6u+(u%3u)*2u+(g&1u);
                        auto& val=x[slot*3072u+sector*256u+off/16u];
                        assert(!val);
                        val=1u+((u*16u+logical)*4u+g)*256u+off/16u;
                        ++stores;
                    }
                }
            }
            assert(nproducts==32);
        }
        // Independent L1 gather, including the reversed groups of four.
        for(unsigned r=0;r<4;++r) for(unsigned step=0;step<16;++step)
            for(unsigned c=0;c<4;++c) for(unsigned i=0;i<768;++i) {
                unsigned pos=step^(turn?12u:0u);
                unsigned target=(r*16u+pos)*3072u+c*768u+i;
                unsigned s=(c%2u)*3u+i/256u;
                unsigned u=3u*r+s/2u,g=(c/2u)*2u+(s&1u);
                assert(x[target]==1u+((u*16u+step)*4u+g)*256u+i%256u);
            }
    }
    assert(stores==393216u);
    // Keep an adversarial one-warpgroup lag on each retirement.
    unsigned orders=0, masks=0;
    for(unsigned readers:{2u,4u}) {
        unsigned order[4]={0,1,2,3};
        do {
            unsigned retired=0;
            for(unsigned step=0;step<readers;++step) {
                unsigned bit=1u<<order[step];
                assert(!(retired&bit));
                retired|=bit;
                assert((retired==(1u<<readers)-1u)==(step+1u==readers));
                ++masks;
            }
            ++orders;
        } while(std::next_permutation(order,order+readers));
    }
    assert(orders==26u && masks==100u);
    for(unsigned flags=0;flags<8u;++flags) {
        const unsigned a=flags&1u,b=(flags>>1)&1u,c=flags>>2;
        assert(((a&b&c)==1u)==(flags==7u));
    }
    for(unsigned i=0;i<33;++i) for(unsigned j=0;j<33;++j)
        assert(((i&j)==32u)==(i==32u && j==32u));
    for(unsigned it=0;it<V;++it) {
        if(it>=2u) assert((it%2)==((it-2u)%2) && 2u*(it-2u)+1u<2u*V);
        assert(4u*it+3u<16u*visits_max);
        for(unsigned t=0;t<16;t+=2) {
            unsigned q=8u*it+t/2u;
            assert((4u*(q/8u)+2u)==4u*it+2u);
            if(t==14u) assert((q&7u)==7u);
        }
    }
    for(unsigned shared=0;shared<2;++shared) {
        unsigned phases=0,transfers=0,hashes=0;
        std::vector<unsigned> src(12u*visits_max);
        for(unsigned id=0;id<3;++id) {
            const unsigned workers=shared?2u:3u;
            if(id<workers) for(unsigned t=0;t<(shared?6u:4u)*visits_max;++t) {
                unsigned phase=((t/8u)*workers+id)*8u+t%8u;
                assert(phase<src.size() && !src[phase]); src[phase]=1; ++phases;
            }
            unsigned generation[12]{};
            for(unsigned n=0;n<6u*V;++n) {
                unsigned s=n%12u;
                assert(generation[s]==n/12u);
                if(n>=12u) assert((((n-12u)/12u)&1u)==(((n/12u)^1u)&1u));
                ++generation[s];
                transfers+=shared && id<2 ? 4096u:0u;
                hashes+=shared && id<2 ? 128u:256u;
            }
        }
        assert(phases==123552 && hashes==(shared?2u:3u)*1536u*V);
        assert(transfers==(shared?V*49152u:0u));
        for(unsigned v:src) assert(v==1u);
        for(unsigned valid=0;valid<=256;++valid) {
            unsigned stage[3][512]{};
            for(unsigned id=0;id<3;++id) for(unsigned t=0;t<128;++t) {
                unsigned q=t+(shared ? (id&1u)*128u : 0u);
                for(;q<256;q+=(shared && id<2u ? 256u:128u)) {
                    const unsigned step=((32u*q)^((4u*q)&48u))/16u;
                    for(unsigned j=0;j<2;++j) {
                        unsigned mark=q<valid ? q*2u+j+1u : 999u;
                        assert(!stage[id][step^j]);
                        stage[id][step^j]=mark;
                        if(shared && id<2) {
                            assert(!stage[id^1u][step^j]);
                            stage[id^1u][step^j]=mark;
                        }
                    }
                }
            }
            for(unsigned id=0;id<3;++id) for(unsigned r=0;r<128;++r)
                for(unsigned j=0;j<4;++j)
                    assert(stage[id][wire::xvec<64>(r&63u,j)/16u+256u*(r/64u)]==(2u*r+j/2u<valid?r*4u+j+1u:999u));
        }
        std::printf("Three producers shared %u issued %u PRG blocks, %u remote bytes, %u phases OK\n",
                    shared,hashes,transfers,phases);
    }
    unsigned xs=0,ws=0;
    for(unsigned h=0;h<2;++h) {
        unsigned loaded[4]{},phase[4]{},used[32]{};
        for(unsigned q=0;q<512;++q) {
            unsigned t=q&31u,col=q/32u,s=t%4u,p=t^((col&1u)?28u:0u);
            if(!col || t>=4) { loaded[s]=p; ++xs; }
            assert(loaded[s]==p && phase[s]==((t>>2)&1u));
            phase[s]^=1u;
            assert(used[p]++==col); ++ws;
            // Each slot is returned after its last committed group.
            unsigned last=q+(t!=31);
            assert(last<q+4 && last/32u==col);
            if (t==0) assert(xs==h*452u+4u*unsigned(col!=0)+col*28u+unsigned(!col));
        }
        for(unsigned k:used)assert(k==16);
    }
    assert(xs==904 && ws==1024);
    std::printf("Three producers %llu stores, %u independent X and %u W reads OK\n",stores,xs,ws);
}

static void staged_pair_inputs() {
    // All four CTAs consume the same prebuilt activation strip.
    constexpr unsigned header=1024u, done=167u*1024u;
    static_assert(header+2u*4u*4096u+4u*8192u+6u*17408u==done);
    static_assert(done+32u*132u*4u<=231520u);
    unsigned transfers=0, stores=0, phases=0;
    for(unsigned id=0;id<4;++id) {
        const bool narrow=(id&1u)!=0u;
        unsigned limit=narrow?33u:65u;
        unsigned end=header;
        for(unsigned wg=0;wg<(narrow?1u:3u);++wg) {
            unsigned width=(narrow||wg==2u)?8192u:4096u;
            unsigned depth=4u, off=wg==1u?4096u:0u;
            unsigned X=header+wg*16384u;
            assert(X==end);
            end=X+depth*width;
            assert(32u*wg+depth*8u<=96u);
            for(unsigned strips:{1u,2u,3u,4u,191u,192u,193u,10190u}) {
                unsigned queue[4]{}, phase[4]{};
                for(unsigned j=0;j<depth;++j)queue[j]=j*8192u+off;
                for(unsigned n=0;n<6u*strips;++n) {
                    unsigned slot=n%depth;
                    assert(phase[slot]==((n/depth)&1u));
                    assert(queue[slot]==n*8192u+off);
                    assert(queue[slot]+width<=strips*49152u);
                    assert(X+slot*width+width<=limit*1024u);
                    for(unsigned j=0;j<(narrow?4u:wg==2u?2u:5u);++j) {
                        unsigned side=(narrow||wg==2u)?(j&1u):wg;
                        unsigned a=width==8192u?4096u*side:0u;
                        assert(queue[slot]+a==n*8192u+side*4096u);
                    }
                    if(n+depth<6u*strips)queue[slot]=(n+depth)*8192u+off;
                    phase[slot]^=1u;
                    ++transfers;
                }
            }
        }
        assert(end==limit*1024u);
    }
    for(unsigned v=0;v<2;++v) {
        bool hit[12][16]{};
        for(unsigned id=0;id<4;++id) {
            const bool narrow=(id&1u)!=0;
            const unsigned first=(id/2u)*8u+(narrow?6u:0u);
            for(unsigned wg=0;wg<(narrow?1u:3u);++wg) {
                unsigned products=0;
                for(unsigned i=0;i<6;++i) for(unsigned j=0;j<(narrow?4u:wg==2u?2u:5u);++j) {
                    unsigned u=2u*i+((narrow||wg==2u)?(j&1u):wg);
                    unsigned p=narrow?(j>>1u):wg==2u?5u:j;
                    unsigned slot=(first+p)^(v?12u:0u);
                    assert(u<12u && slot<16u && !hit[u][slot]);
                    hit[u][slot]=true;
                    assert(p<(narrow?2u:6u));
                    ++products;
                    stores+=1024u;
                }
                assert(products==(narrow?24u:wg==2u?12u:30u));
            }
        }
        for(const auto& row:hit)for(bool done:row)assert(done);
    }
    for(unsigned j=0;j<6u*visits_max;++j)for(unsigned pair=0;pair<2;++pair) {
        unsigned run=2u*(j/8u)+pair;
        assert(run*32u+j%8u*4u+4u<=visits_max*48u);
        ++phases;
    }
    assert(phases==123552u && stores==393216u);
    std::printf("Staged pair %u X0 transfers, %u X1 stores, %u digest phases OK\n",
                transfers,stores,phases);
}

static void asymmetric_pair() {
    // Offsets are bytes from the same base in each CTA.
    constexpr unsigned W=41u*1024u, ACT=75u*1024u, D=106u;
    static_assert(1024u+5u*8192u==W);
    static_assert(W+6u*(16384u+1024u)+32u*132u*4u<=231520u);
    static_assert(W+2u*(16384u+1024u)==ACT);
    static_assert(ACT+3u*49152u+1024u<=231520u);
    static_assert(kActStride==49152u);
    unsigned stores=0, issued[4]{};
    for(unsigned v=0;v<2;++v) {
        bool hit[12][16]{};
        for(unsigned id=0;id<4;++id) {
            unsigned pair=id>>1u;
            bool narrow=id&1u;
            unsigned first=8u*pair+6u*narrow;
            for(unsigned i=0;i<6;++i) for(unsigned w=0;w<(narrow?1u:2u);++w)
                for(unsigned j=0;j<(narrow?4u:6u);++j) {
                    unsigned u=2u*i+(narrow?(j&1u):w);
                    unsigned p=narrow?j/2u:j;
                    unsigned slot=(first+p)^(v?12u:0u);
                    assert(u<12u && slot<16u && !hit[u][slot]);
                    hit[u][slot]=true;
                    assert(p<(narrow?2u:6u));
                    ++issued[id];
                    for(unsigned g=0;g<4;++g) {
                        unsigned s=(u%3u)*6u+(g>>1u)*256u+(g&1u)*3u;
                        assert(s==(g/2u)*256u+(2u*(u%3u)+(g%2u))*3u);
                        stores+=256u;
                    }
                }
        }
        for(const auto& row:hit)for(bool done:row)assert(done);
    }
    for(unsigned j=0;j<4;++j) assert(issued[j]==(j%2?48u:144u));
    assert(stores==393216u);
    unsigned ntests=0;
    for(unsigned t=1;t<=visits_max;++t) {
        unsigned extra=2u*(t/192u);
        assert(extra<=D && extra<t);
        for(unsigned id=0;id<2;++id) {
            unsigned n=0;
            for(unsigned index=id*32u;index<extra*192u;index+=((index&31u)==31u?33u:1u)) {
                unsigned group=index>>5u;
                assert((group&1u)==id);
                assert(index==32u*(id+2u*(n/32u))+(n%32u));
                assert(t-extra+group/6u<t);
                ++ntests; ++n;
            }
            assert(n==96u*extra);
        }
    }
    unsigned moves=0;
    for(unsigned strips:{1u,2u,3u,4u,191u,192u,193u,10190u}) {
        unsigned next[5]={0u,1u,2u,3u,4u},ret[5]={};
        for(unsigned n=0;n<6u*strips;++n) {
            unsigned s=n%5u;
            assert(next[s]==n && ret[s]==n/5u);
            if(n>=5)assert((((n/5u)^1u)&1u)==(((n-5u)/5u)&1u));
            // All three readers must finish before the next write.
            std::array<unsigned,3> order{0,1,2};
            do {
                bool rearmed=false;
                unsigned count=0;
                for(unsigned who:order) {
                    if(who==2)rearmed=n+5u<6u*strips;
                    if(++count==3 && n+5u<6u*strips)assert(rearmed);
                }
                ++moves;
            } while(std::next_permutation(order.begin(),order.end()));
            next[s]+=5u;
            ++ret[s];
        }
    }
    unsigned loads=0,produced=0;
    for(unsigned id=0;id<2;++id) {
        // Activation and bias phase state across successive products.
        unsigned phases[3]{}, reads[3]{}, last[3]{};
        for(unsigned serial=0;serial<96u*D;++serial) {
            unsigned g=id+2u*(serial/32u), col=serial%16u;
            int sent[3]={0,1,2};
            for(unsigned p=0;p<32;++p) {
                unsigned s=p%3u;
                assert(sent[s]==int(p));
                assert(phases[s]==((p/3u^(s==2u?0u:col))&1u));
                phases[s]^=1u;
                reads[s]+=2;
                if(p>0 && p<30) {
                    assert((p+2u)%3u==(p-1u)%3u);
                    sent[(p+2u)%3u]=int(p+2u);
                    last[s]=p+2u;
                }
                assert(act_offset_64(0u,128u*g)+p*kActStride==act_offset_64(p,128u*g));
                assert(act_offset_64(p,128u*g)+16384u<=size_t(D)*3145728u);
                assert(16384u*id+p*kActStride+16384u<=4u*524288u);
                ++loads;
            }
            for(unsigned w=0;w<2;++w) for(unsigned r=0;r<4;++r) {
                unsigned u=2u*(g%6u)+w, tile=u/3u;
                size_t mid=16384u*id+2u*col*kActStride+w*8192u+(r/2u)*kActStride+(r&1u)*4096u;
                unsigned p=col*2u+r/2u;
                assert(mid==16384u*id+p*kActStride+(2u*w+r%2u)*4096u);
                for(unsigned vote=0;vote<2;++vote) {
                    size_t l=line((visits_max-D)+g/6u,2u*col,tile,vote)*128u;
                    assert(l+(r/2u)*16384u==line((visits_max-D)+g/6u,p,tile,vote)*128u);
                }
                ++produced;
            }
        }
        assert(last[0]==29 && last[1]==30 && last[2]==31);
        assert(reads[0]==22u*96u*D && reads[1]==reads[0] && reads[2]==20u*96u*D);
    }
    std::printf("Asymmetric X1 %u stores, %u split tiles, %u returns, %u K128 steps, %u output sectors OK\n",
                stores,ntests,moves,loads,produced);
}

// A 128-row supplemental tile has two independent 64-row pieces.
// If the destination already includes the piece, xvec must stay local.
// WG 0 and WG 1 each hold a 64 by 128 hidden fragment and an
// equally sized input product. One full hidden panel or half of one
// follows each short result. Never reuse a slot until both groups retire.
template<unsigned Period>
static void mixed_input_visits() {
    constexpr unsigned max_d=2u*(visits_max/(2u*Period));
    constexpr unsigned side=96u*max_d, regular=visits_max-max_d;
    static_assert((Period==97 && max_d==106u && side==10176u && regular==10190u) ||
                  (Period==65 && max_d==158u && side==15168u && regular==10138u));
    static_assert(208u*1024u+256u+8192u+512u+132u*4u*16u<=231520u);
    unsigned calls=0,shared=0,products=0;
    for(unsigned total=1; total<=visits_max; ++total) {
        const unsigned d=2u*(total/(2u*Period)),v=total-d;
        assert(v>=(Period-1u)*d && v-(Period-1u)*d<2u*Period);
        assert(d<=max_d && (d&1u)==0u && (6*d)%4u==0);
        // All four workers get a whole number of 64-tile groups.
        assert((96*d/64)*4==6*d && kActStride==3u*16384u);
        if(d)assert(act_offset_64(31,768*d-128)+16384==size_t(d)*3145728u);
    }
    std::vector<uint8_t> visits(side*4u),digest(48u*visits_max);
    for(unsigned w=0;w<4;++w) {
        unsigned complete=0;
        for(unsigned v=0;v<side;++v) {
            const unsigned g=w+4*(v>>6), z=64*g+(v&63u);
            assert(z<visits.size() && !visits[z]);
            visits[z]=1;
            const unsigned layer=(z>>5)&1u;
            assert(g<6*max_d && g%4==w);
            for(unsigned p=0;p<32;p++)
                assert(act_offset_64(0,128*g)+p*kActStride==act_offset_64(p,128*g));
            assert((2*g+1)/12==g/6 && regular+g/6<visits_max);
            assert(layer==((v&63u)>=32u));
            if(layer) assert(complete==g+1);
            if((z&63u)==31u) complete=g+1;
        }
        for(unsigned step=0;step<3*visits_max;++step) {
            if(step%4==3) {
                unsigned run=4*(step/4)+w;
                for(unsigned lane=0;lane<16;lane++) {
                    unsigned unit=run*16+lane;
                    assert(unit<digest.size()&&!digest[unit]);
                    digest[unit]=1;
                }
            }
        }
    }
    for(auto x:visits)assert(x==1);
    for(auto x:digest)assert(x==1);
    unsigned ready[2]{},empty[2]{},count=0;
    for(unsigned task=0; task<(Period==97?regular:(3*regular+1)/2); ++task) {
        const unsigned n=Period==97 ? 48u : (2*task+1==3*regular ? 16u:32u);
        unsigned slots[2]={0,1},arrivals[2]{};
        for(unsigned e=0;e<n;++e) {
            unsigned step=(Period==97 ? 3*task : 2*task)+(e>>4), a=step&1;
            assert(step==count/16);
            ++count;
            if((e&15u)==0) {
                if(step>=2) assert(((empty[a]-1)&1)==(((step/2)&1)^1));
                assert((ready[a]++&1)==((step/2)&1));
            }
            if((e&15u)==15) ++empty[a];
            if(task>=side || e>=32)continue;
            const unsigned p=e, s=p&1;
            assert(slots[s]==p && (arrivals[s]++&1)==((p>>1)&1));
            for(unsigned q=0;q<4;q++) {
                assert((q/2)*256u+(q%2)*2u==(wire::mma_step<64,64>(q)));
                assert(q*256u==(wire::mma_step<32,128>(q)));
                ++products;
            }
            if(p<30) slots[s]=p+2;
            ++calls;
        }
        if(task<side)assert(n>=32 && arrivals[0]==16 && arrivals[1]==16);
    }
    assert(count==48u*regular && calls==32u*side);
    assert(ready[0]==empty[0]&&ready[1]==empty[1]);
    // Four 4096-byte pieces arrive from the weight map. Their
    // column-half bit is held fixed across the last two axes.
    for(unsigned j=0;j<32;j++) for(unsigned p=0;p<32;p++)
      for(unsigned layer=0;layer<2;layer++) for(unsigned key:{0u,~0u,0x34678abdu}) {
        unsigned c=j/2,y=OpeningPhase::y(p,c,layer,key);
        for(unsigned q=0;q<4;q++) {
            unsigned z=(c&2u)|(j&1), w=((c&4u)>>1u)|(q&1), t=(p<<2u)|((c&8u)>>2u)|(q>>1);
            assert(y+31<128 && z<4 && w<4 && t<128);
            unsigned byte=128*y+16384*z+65536*w+262144*t;
            unsigned full=128*y+16384*(c&2u)+65536*((c&4u)>>1u)+262144*((p<<2u)|((c&8u)>>2u));
            assert(byte==full+16384*(j&1)+65536*(q&1)+262144*(q>>1));
            assert(byte+4096<=32u*1048576u);
        }
    }
    // Compare writes for the two 128-column halves to the original
    // full-width tile. The lane offsets must be warpgroup-local.
    std::vector<uint8_t> sectors(64u*12u);
    for(unsigned first=0;first<2;first++)for(unsigned col=0;col<2;col++) {
        for(unsigned e=0;e<48;e++)for(unsigned wg=0;wg<2;wg++) {
            unsigned segment=e%16, panel=segment/2, half=segment&1;
            unsigned u=2*(e/16)+wg, row=2*first+u/3;
            unsigned fc=4*(panel/2)+2*col+panel%2;
            assert(row<4 && fc<16);
            for(unsigned k=0;k<2;k++) {
                unsigned c=2*half+k;
                unsigned n=12*(16*row+fc)+4*(u%3)+c;
                assert(n<sectors.size()&&!sectors[n]);
                sectors[n]=1;
                unsigned disp=(u%3)*24576+half*1048576+k*12288;
                assert(disp==((6*first+u)%3)*24576+(c/2)*1048576+(c%2)*12288);
                for(unsigned lane=128*wg;lane<128*(wg+1);lane++) {
                    const unsigned rr=(lane/32%4)*16+(lane/4)%8;
                    unsigned local=wire::xvec<64>(rr,lane%4);
                    for(unsigned h=0;h<2;h++) {
                        unsigned x=(rr+h*8)*64+16*(lane%4);
                        unsigned pos=local+512*h;
                        assert(pos==(x^((x>>3)&48)) && pos+16<=4096);
                        unsigned final=wg*8192+4096*k+pos;
                        assert(final<16384 && final%16==0);
                        ++shared;
                    }
                }
            }
        }
        for(unsigned j=0;j<2048;j++) {
            unsigned fc=4*(j/512)+2*col+(j/256)%2;
            unsigned low=(j&240u)|((j&12u)>>1)|((j&2u)<<2)|(j&1u);
            unsigned scale=256*fc+low;
            unsigned src=(4*(j/512)+2*col+(j/256)%2)*256+
                         (j&240)+2*((j>>2)&3)+8*((j>>1)&1)+(j&1);
            assert(src==scale&&scale<4096);
        }
    }
    for(auto x:sectors)assert(x==1);
    std::printf("Mixed input, %zu tiles, %zu digest units, %u batches, %u products, %u vectors OK\n",
                visits.size(),digest.size(),calls,products,shared);
}

// Layer one reverses the order of its four channel groups on odd turns.
// Check each 128-column piece, including the block and the local half.
// Coverage alone misses a simultaneous bijection of all 32 X1 panels.
static void paired_weight_credits() {
    unsigned messages=0,credits=0,bytes=0;
    for(unsigned task=0;task<64;task++) {
        unsigned votes[4]{},consumed[4]{};
        for(unsigned p=0;p<32;p++) {
            const unsigned slot=(p+3)&3, sender=p&1;
            const unsigned gate=136+32+8*slot;
            assert(gate+8<=256 && ((votes[slot]>>1)&1)==((p>>2)&1));
            const unsigned first=(p*3+task)&1;
            unsigned masks=0;
            for(unsigned r=0;r<2;r++) {
                const unsigned col=first^r;
                const unsigned worker=(task/2%2)*2+col;
                const unsigned code=worker*64+task;
                assert((code&63)==task);
                assert((sender^1)==(slot&1));
                assert(votes[slot]==2*consumed[slot]+r);
                ++votes[slot]; ++credits; masks|=1u<<col;
            }
            assert(masks==3u);
            ++consumed[slot];
            ++messages;bytes+=16384;
        }
        for(unsigned s=0;s<4;s++)assert(votes[s]==16 && consumed[s]==8);
    }
    assert(messages==2048 && credits==4096 && bytes==33554432);
    std::printf("Paired requests, %u transfers and %u credits OK\n",messages,credits);
}

static void separated_passes() {
    paired_weight_credits();
    // All starts below are KiB boundaries. Hidden K128 stages retire
    // behind the following commit. The input generation queue is private.
    constexpr unsigned xend=3*8, h0=xend+3*16, bar=h0+4*32;
    static_assert(bar*1024+256+8192+512+32*132*4<=231520);
    static_assert(h0+3*32>=xend+8*16);
    // The full-width embedding and the ping-pong versions use the
    // same physical W0 halves and the same two global channel slots.
    for(unsigned n:{1u,2u,4u})for(unsigned odd=0;odd<2;odd++)
      for(unsigned col=0;col<2;col++) {
        unsigned staged[2]{},done=0,acked=0;
        for(unsigned k=0;k<24;k+=n) {
            unsigned sh=k&7u, m=k>>3;
            assert(m<3 && sh+n<=8);
            for(unsigned i=0;i<2*n;i++) {
                const unsigned ch=2*sh+i;
                unsigned panel=sh+i/2u;
                assert(sh*1024+512*i==panel*1024+(i&1)*512);
                assert((panel>=3)==(ch>=6));
                unsigned full=4*(panel/2)+2*col+(panel&1);
                unsigned dest=2*(full^(odd*12u))+(i&1);
                assert((dest^(odd*24u))==8*(ch/4)+4*col+ch%4);
                assert(staged[i&1]==0);
                staged[i&1]=1+16*m+ch;
                if(i) {
                    unsigned& before=staged[(i-1)&1];
                    assert(before==++done);
                    before=0;
                }
            }
            assert(staged[1]==++done);
            staged[1]=0;
            if(sh==8-n) {
                ++acked;
                assert(done==acked*16 && !staged[0] && !staged[1]);
            }
        }
        assert(acked==3 && done==48);
    }
    unsigned releases=0,loads=0,restores=0,destinations=0,work=0,steps=0;
    unsigned ring[bar]{}, epoch[4]{},retired[4]{}, empty[3]{}, ready[3]{};
    unsigned weight_loads=1;
    auto weights=[&](unsigned p) {
        for(unsigned j=0;j<16;++j)ring[xend+16*p+j]=p+1;
    };
    for(unsigned p=0;p<8;++p) weights(p);
    constexpr unsigned T=visits_max,D=2*(T/194u),V=T-D;
    for(unsigned v=0;v<V;++v) {
        bool live=v<96*D;
        auto produce=[&](unsigned p) {
            unsigned s=(p+3)&3;
            assert(epoch[s]==retired[s]);
            for(unsigned j=0;j<32;++j) ring[h0+32*s+j]=9+p;
            ++epoch[s]; ++loads;
        };
        if(live)produce(0);
        for(unsigned m=0;m<3;++m) {
            unsigned t=3*v+m;
            assert(t==steps++ && ready[m]==empty[m]);
            assert((ready[m]++&1)==((t/3)&1));
            for(unsigned p=0;p<8;p++) {
                if(m==0 && p==3 && v && v<=96*D)
                    assert(((weight_loads-1)&1)==(v&1));
                for(unsigned j=0;j<16;++j) assert(ring[xend+16*p+j]==p+1);
                for(unsigned col=0;col<2;col++)for(unsigned half=0;half<2;half++) {
                    unsigned n=8*(p/2)+4*col+2*(p&1)+half;
                    unsigned slot=2*((4*(p/2)+2*col+(p&1))^((v&1)*12))+half;
                    assert((slot^(v&1?24u:0u))==n);
                    ++destinations;
                }
            }
            assert(empty[m]++==v);
            ++releases;
        }
        if(!live)continue;
        ++work;
        for(unsigned p=1;p<4;p++)produce(p);
        for(unsigned p=0;p<32;p++) {
            unsigned s=(p+3)&3;
            assert(epoch[s]==retired[s]+1 && ((epoch[s]-1)&1)==((p>>2)&1));
            for(unsigned j=0;j<32;++j)assert(ring[h0+32*s+j]==p+9);
            if(p) {
                ++retired[(p+2)&3];
                if(p<29)produce(p+3);
            }
        }
        ++retired[2];
        for(unsigned s=0;s<4;s++)assert(epoch[s]==retired[s] && epoch[s]==8*work);
        if(v+1<V) {
            for(unsigned p=3;p<8;++p)weights(p);
            ++restores;++weight_loads;
        }
    }
    assert(work==96*D && restores==work && steps==3*V && releases==steps);
    assert(loads==32*work && destinations==V*96u);
    std::printf("Separate passes, %u X0 releases, %u channels, %u requests and %u W0 refills OK\n",
                releases,destinations,loads,restores);
}

static void mixed_input_order() {
    separated_passes();
    unsigned wrong=0,checked=0;
    for(unsigned turn=0;turn<2;turn++)for(unsigned col=0;col<2;col++) {
        unsigned seen[32]{};
        for(unsigned sh=0;sh<16;sh++) {
            const unsigned p=sh>>1;
            const unsigned group=(p/2)*4+2*col+(p&1);
            const unsigned physical=2*group+(sh&1);
            const unsigned slot=(group^(12u*turn))*2+(sh&1);
            // The main reader expects the same K panel back.
            wrong+=((physical^(turn ? 24u:0u))!=physical);
            assert((slot^(turn ? 24u:0u))==physical);
            // Baseline sweeps the weight slots in reverse by pairs.
            const unsigned step=(slot/8);
            const unsigned wp=2*(turn ? 3-step:step)+((slot>>1)&1);
            assert(wp==p && ((slot>>2)&1)==col);
            assert(!seen[slot]++);
            ++checked;
        }
    }
    assert(wrong==32 && checked==64);
    std::printf("Mixed input, %u of %u panels wrong without reversal, both corrected turns OK\n",wrong,checked);
}

static void pair_vector_address() {
    mixed_input_order();
    mixed_input_visits<97>();
    mixed_input_visits<65>();
    unsigned reads=0, duplicate=0;
    for(unsigned pair=0;pair<2u;++pair) {
        for(unsigned col=0;col<16u;++col) {
            bool filled[2048]{};
            for(unsigned lane=0;lane<256u;++lane) {
                unsigned wg=lane>>7u;
                unsigned rr=((lane>>5u)&3u)*16u+((lane>>2u)&7u);
                unsigned local=wire::xvec<64>(rr,lane&3u);
                unsigned global=wire::xvec<64>((lane>>5u)*16u+((lane>>2u)&7u),lane&3u);
                assert(global==local+8192u*wg);
                for(unsigned g=0;g<4;++g)for(unsigned i=0;i<2;++i) {
                    const unsigned x=(rr+8u*i)*64u+16u*(lane&3u);
                    const unsigned logical=(x^((x>>3u)&48u));
                    assert(logical==local+512u*i && logical+16u<=4096u);
                    unsigned pos=wg*8192u+4096u*(g&1u)+local+512u*i;
                    assert(pos+16u<=16384u && pos%16u==0u);
                    assert(!filled[(g/2u)*1024u+pos/16u]);
                    filled[(g/2u)*1024u+pos/16u]=true;
                    unsigned panel=(2u*col+g/2u)*kActStride;
                    unsigned out=pair*16384u+panel+pos;
                    unsigned src=pair*16384u+panel+wg*8192u+(g&1u)*4096u+logical;
                    assert(out==src && out+16u<=4u*524288u);
                    unsigned old=out+global-local;
                    assert((old!=src)==(wg==1u));
                    duplicate+=old!=src;
                    for(unsigned gr=pair;gr<6u;gr+=2u) {
                        unsigned u=2u*gr+wg, planes=2u*(u%3u)+(g&1u);
                        unsigned dest=planes*33554432u+(g/2u)*16384u+local+i*512u;
                        assert(dest==planes*33554432u+(g/2u)*16384u+logical);
                        reads++;
                    }
                }
            }
            for(bool present:filled)assert(present);
        }
    }
    assert(reads==196608u && duplicate==32768u);
    std::printf("Paired helper %u Y2 vectors, old displacement wrong for %u X1 vectors OK\n",
                reads,duplicate);
}

static void opening_role_map() {
    unsigned maps=0, orders=0, fallback=0;
    for(unsigned far_key=0;far_key<6;++far_key) {
        std::array<unsigned,6> perm={0,1,2,3,4,5};
        do {
            // Ranking is by the lower of the two SMs, even if the
            // opposite member of each pair was observed as leader.
            for(unsigned flip=0;flip<64u;++flip) {
                unsigned sm[12]{}, used=0;
                unsigned char front[6]{}, fixed[6]{}, table[256]{};
                int near_pair[5]{}, cnt=0, far_pair=-1;
                for(unsigned i=0;i<6;++i) {
                    unsigned l=(flip>>i)&1u;
                    sm[2*i+l]=120u+2*perm[i];
                    sm[2*i+1-l]=121u+2*perm[i];
                    if(perm[i]==far_key) far_pair=int(i);
                    else near_pair[cnt++]=int(i);
                }
                assert(cnt==5 && far_pair>=0);
                for(int i=0;i<5;++i)fixed[near_pair[i]]=static_cast<unsigned char>(i);
                fixed[far_pair]=5u;
                opening_side_roles(sm,near_pair,far_pair,front);
                for(unsigned i=0;i<6u;++i) {
                    const unsigned k=perm[i]-(perm[i]>far_key);
                    const unsigned want=perm[i]==far_key?1u:k==0u?0u:k+1u;
                    assert(front[i]==want);
                    assert(fixed[i]==(int(i)==far_pair?5u:i-(int(i)>far_pair)));
                    used|=1u<<front[i];
                    table[sm[2*i]]=table[sm[2*i+1]]=front[i]+1u;
                }
                assert(used==63u);
                ++maps;
                if(flip)continue;
                // Replay the existing all-leaders check for every
                // subsequent permutation and both choices of leader.
                std::array<unsigned,6> live={0,1,2,3,4,5};
                do {
                    for(unsigned alt=0;alt<2u;++alt) {
                        unsigned found=0, rows=0, writers=0;
                        for(unsigned i=0;i<6u;++i) {
                            unsigned id=sm[2*live[i]+((i^alt)&1u)];
                            unsigned tag=table[id];
                            assert(tag && tag==unsigned(front[live[i]])+1u);
                            found|=1u<<tag;
                            if(tag<=4u)rows|=3u<<(2*(tag-1u));
                            else writers|=3u<<(2*(tag-5u));
                        }
                        assert(found==126u && rows==255u && writers==15u);
                        ++orders;
                    }
                }while(std::next_permutation(live.begin(),live.end()));
                for(unsigned miss=0;miss<6u;++miss) {
                    unsigned outside=0, repeated=0;
                    for(unsigned i=0;i<6u;++i) {
                        outside|=1u<<(i==miss?0u:table[sm[i*2]]);
                        repeated|=1u<<table[sm[2*(i==miss?(miss+1)%6u:i)]];
                    }
                    assert(outside!=126u && repeated!=126u);
                    fallback+=2;
                }
            }
        }while(std::next_permutation(perm.begin(),perm.end()));
    }
    assert(maps==276480u && orders==6220800u && fallback==51840u);
    std::printf("Opening roles %u maps, %u live orders, %u rejected leader lists OK\n",
                maps,orders,fallback);
}

// The last step keeps W14 and W15 except for the first 8 KiB of
// the former. Replay both activation layouts in 4 KiB sectors.
static void held_turn() {
    auto row=[](unsigned rank){return (0xe44e4ee4u>>(rank*2))&3u;};
    auto col=[](unsigned rank){return (0x0f5aa5f0u>>(rank*2))&3u;};
    bool voted[2][16][16]{};
    for (unsigned s=0;s<2;++s) for (unsigned i=0;i<16;++i) {
        unsigned code=row(i)&2u ? 0x10ca6feu : 0xfeca610u;
        for (unsigned l=2*s;l<2*s+5;++l) {
            unsigned dst=i^((code>>(4*l))&15u);
            assert(!voted[s][dst][i]);
            voted[s][dst][i]=true;
        }
    }
    for (unsigned s=0;s<2;++s) for (unsigned i=0;i<16;++i) {
        unsigned count=0;
        for (unsigned j=0;j<16;++j) {
            bool member=(row(i)==row(j) && i!=j) || ((row(i)>>1)==s && col(i)==col(j));
            assert(member==voted[s][i][j]);
            count+=member;
        }
        assert(count==((row(i)>>1)==s?7u:3u));
    }
    auto x=[](unsigned v,unsigned r,unsigned p,unsigned k){return 1+((v*4+r)*32+p)*6+k;};
    auto w=[](unsigned c,unsigned p,unsigned k){return 0x40000000u+(c*32+p)*8+k;};
    unsigned data[16][56]{}, ready_count[2]{}, free_count[4]{};
    int last[16][56];
    for (auto& rank:last) for (auto& u:rank) u=-2;
    unsigned long long reads=0;
    for (unsigned v=0;v<32;++v) {
        unsigned total=0, full=0, bits=0;
        for (unsigned t=0;t<17;++t) {
            unsigned step=17*v+t, s=(v+t)&1u;
            assert(s==step%2 && (ready_count[s]++&1u)==(((v+t)>>1)&1u));
            if (step>=2) {
                unsigned index=(v+t+2)&3;
                assert(index==(step-2)%4);
                assert((free_count[index]++&1u)==(((v+t+6)>>2)&1u));
            }
            bool one=t==0 || t==16;
            unsigned first=one ? ((v^(t>>4))&1u)*31u : (v&1u)?31-2*t:2*t-1;
            unsigned slot=(t&1)*28;
            bool reuse=v && t<2, trim=v && t==2;
            unsigned budget=(one?6:12)+(reuse?0:trim?2:one?8:16);
            unsigned got[16]{};
            for (unsigned from=0;from<16;++from) for (unsigned dst=0;dst<16;++dst) {
                unsigned q=col(from),r=row(from);
                auto write=[&](unsigned addr,unsigned token) {
                    assert(addr<56 && last[dst][addr]<=int(step)-2);
                    // The local first warp joins both other groups before
                    // issuing again. Every remote reader gives a peer vote.
                    assert(step<2 || dst==from || voted[s][from][dst]);
                    data[dst][addr]=token;
                    got[dst]++;
                };
                if (r==row(dst) && (!one || q<2)) {
                    unsigned addr=(one || (q&2)) ? s*28+14 : slot;
                    for (unsigned j=(q&1)*3;j<(q&1)*3+3;++j)
                        write(addr+j,x(v,r,first+(q>>1),j));
                }
                if (!reuse && q==col(dst) && r/2==s) {
                    if (one || trim) {
                        if (!(r&1)) for (unsigned k=0;k<(trim?2u:8u);++k)
                            write((trim?6u:0u)+k,w(q,first,k));
                    } else {
                        for (unsigned k=0;k<8;++k)
                            write(slot+6+(r&1)*14+k,w(q,first+r%2,k));
                    }
                }
            }
            for (auto n:got) assert(n==budget);
            total+=budget-(one?6:12);
            full+=one?1:2;
            for (unsigned i=0;i<(one?1u:2u);++i) {
                unsigned p=first+i;
                assert(p<32 && !(bits&(1u<<p)));
                bits|=1u<<p;
                for (unsigned dst=0;dst<16;++dst) {
                    auto read=[&](unsigned addr,unsigned token) {
                        assert(addr<56 && data[dst][addr]==token);
                        last[dst][addr]=int(step);
                        reads++;
                    };
                    unsigned xa=one || i ? s*28+14 : slot;
                    unsigned wb=one ? 0 : slot+6+i*14;
                    // Model the two low-word PTX adds, including negative
                    // displacements on odd visits. Check each K32 fragment.
                    for (unsigned wg=0;wg<3;++wg) {
                        unsigned low=1u<<16, slab=slot*256, second=(s*28+14)*256;
                        unsigned a=low+wg*512+(one ? second:slab);
                        unsigned b=low+1536+(one ? unsigned(-1536):slab);
                        if (i) {
                            a+=2+254+2;
                            b+=3*512;
                            a+=second-slab-2-256;
                            b+=2048;
                        }
                        for (unsigned j=0;j<4;++j) {
                            if (j) { a+=j==2?254:2; b+=512; }
                            assert(a==low+xa*256+wg*512+j/2*256+j%2*2);
                            assert(b==low+wb*256+j*512);
                            assert(a<low+56*256 && b+512<=low+56*256);
                        }
                    }
                    for (unsigned k=0;k<6;++k) read(xa+k,x(v,row(dst),p,k));
                    for (unsigned k=0;k<8;++k) read(wb+k,w(col(dst),p,k));
                }
            }
        }
        assert(bits==0xffffffffu && full==32 && total==(v?218u:256u));
    }
    assert(reads==229376);
    std::printf("17 stages, %llu sector reads, 152 KiB retained and credits OK\n",reads);
}

// For an even step, the following middle-cluster load changes only
// the panel bit at byte 8192 and the balancing bit at byte 4096.
static void hint_middle() {
    constexpr uint64_t page=uint64_t{2}<<20, pitch=16*page;
    constexpr uint64_t capacity=((visits_max+31)/32)*6*pitch;
    uint64_t addresses=0;
    for (unsigned v=0;v<visits_max;++v) {
        uint64_t group=(v/32)*6*pitch+(v/2%16)*page;
        for (unsigned order=0;order<2;++order) for (unsigned q=0;q<4;++q) {
            Tile tile={q, 12u, 0u, 0u, v==0, v!=0, false, true};
            auto at=[&](unsigned p) {
                unsigned k=((p&1)<<14) | ((p&2)<<12) | ((p>>2)<<15) | (q<<18) | ((v&1)<<20);
                unsigned b=__builtin_parity(k&0xab000u)^order;
                return group+k+b*4096u;
            };
            for(unsigned t=0;t<16;t+=2) {
                auto from=transfer<false>(tile,v,t), to=transfer<false>(tile,v,t+1u);
                assert(from.x && to.x && to.panel==from.panel+2u);
                for(unsigned j=0;j<2;++j) {
                    unsigned line=unsigned(at(from.panel+j)/128u);
                    uint64_t base=uint64_t(line^96u)*128u;
                    assert(base==at(to.panel+j) && base%4096==0);
                    for(unsigned i=0;i<6;++i) {
                        uint64_t off=base+i*pitch;
                        assert(off+4096<=capacity);
                        assert(unsigned(__builtin_parity(unsigned(off)&0xab000u))==order);
                        addresses++;
                    }
                }
            }
        }
    }
    assert(addresses==uint64_t(visits_max)*2*4*8*2*6);
    std::printf("L3 middle prefetch %llu sector origins OK\n",(unsigned long long)addresses);
}

// One tile boundary of the L2 square. Count all linear extensions of
// the local issue order. One return represents the first warp's vote
// after the corresponding operand retires. Empty stages need all three.
static void ordered_issues() {
    enum Event {
        load15, g2a, g1a, g2b, g0a, g1b, next_input,
        done2a, done1a, done0a, load0, g0b, done1b, done2b, done0b, load1, count
    };
    constexpr unsigned end=(1u<<count)-1;
    auto b=[](Event k) {return 1u<<k;};
    const std::array<unsigned,count> need={
        0, 0, 0, b(g2a)|b(load15), b(load15)|b(g2b), b(done1a)|b(g0a), b(g0a),
        b(g2b), b(g1a), b(next_input)|b(done1a)|b(done2a), b(done0a),
        b(load0)|b(g1b), b(g1b), b(done2a), b(g0b)|b(done1b)|b(done2b), b(done0b)
    };
    auto paths=[&](bool layer_one) {
        std::vector<uint64_t> ways(end+1u);
        ways[0]=1;
        for(unsigned m=0;m<end;++m) if(ways[m]) {
            if(m&b(g0a)) assert(m&b(g2b));
            if(m&b(g1b)) assert(m&b(g0a));
            if(m&b(g0b)) assert(m&b(g1b));
            if(m&b(load0)) assert((m&(b(done0a)|b(done1a)|b(done2a)))==
                                     (b(done0a)|b(done1a)|b(done2a)));
            bool can=false;
            for(unsigned k=0;k<count;++k) {
                unsigned prereq=need[k];
                // L1 requires an extra issuer arrival after step 14.
                if(layer_one && k==g2b) prereq|=b(g0a);
                if((m&(1u<<k)) || (prereq&~m)) continue;
                ways[m|(1u<<k)]+=ways[m];
                can=true;
            }
            if(!layer_one) assert(can);
        }
        return ways[end];
    };
    auto n=paths(false);
    assert(n && !paths(true));
    std::printf("L2 issue order %llu local timelines OK, L1 cycle excluded\n",
                static_cast<unsigned long long>(n));
}

// Eight prioritized columns provide the first eight input requests.
// Validate full-block releases and individual final group releases.
static void first_eight() {
    unsigned long long subsets=0;
    for(unsigned phase=0;phase<2;++phase) {
        Tile tile={0u,0u,0u,0u,!phase,phase!=0,false,true};
        unsigned prefix=0, suffix=0;
        for(unsigned t=0;t<16u;++t) {
            auto tx=transfer<false>(tile,phase,t);
            assert(tx.x && !(tx.panel&1u));
            (t<8u ? prefix : suffix)|=1u<<(tx.panel/2u);
        }
        assert((prefix|suffix)==65535u && !(prefix&suffix));
        for(unsigned row=0;row<4u;++row) for(unsigned mask=0;mask<=65535u;++mask) {
            unsigned total=0;
            for(unsigned c=0;c<16u;++c) {
                unsigned meta=(c<<4)|(row<<2)|1;
                unsigned n=(((meta>>7)^phase)&1u) ? 1u : 41u;
                assert((n==41u)==bool(prefix&(1u<<c)));
                if(mask&(1u<<c)) total+=n*3u;
            }
            assert((total>=984)==((mask&prefix)==prefix));
            assert((total>=1008)==(mask==65535u));
            ++subsets;
        }
    }
    for(unsigned h=0;h<=24u;++h) for(unsigned l=0;l<=24u;++l) {
        unsigned pub=41u*h+l;
        assert((pub>=984u)==(h==24u));
        assert((pub>=1008u)==(h+l==48u));
    }
    for(unsigned i=0;i<visits_max;++i) {
        unsigned v=i*1024u;
        assert(v+1024u>v && v+984u>v+23u*41u+24u);
        for(unsigned returns=0;returns<=16u;++returns)
            assert((v+1008u+returns>=(i+1u)*1024u)==(returns==16u));
    }
    std::printf("First eight %llu release sets, 625 partial-credit pairs OK\n",subsets);
}

// A single visit of X1. Delay one publisher by a full half, then return
// from the 32 consumers in an order that changes on every half.
static void x1_half_visits() {
    unsigned reads=0, flags=0, turns=0;
    for(unsigned f=0;f<2;++f) {
        std::vector<uint8_t> ready(8*visits_max), retired(4*visits_max);
        unsigned slots[4][16]{};
        unsigned next[2]={};
        auto fill=[&](unsigned col) {
            unsigned h=next[col];
            if(h==2*visits_max) return false;
            const unsigned v=h>>1, b=h&1u;
            const unsigned seq=4*v+2*b;
            if(seq>=4) {
                unsigned back=2*((seq-4)/2)+f;
                assert(back==2*(h-2)+f);
                if(retired[back]!=32) return false;
            }
            for(unsigned k=0;k<2;++k) {
                unsigned chunk=2*b+k;
                unsigned pair=(chunk^((v&1u)?3u:0u))*2;
                for(unsigned sub=0;sub<6;++sub) for(unsigned p=0;p<2;++p) {
                    unsigned c=4*chunk+2*col+p;
                    unsigned logical=2*pair+2*col+p;
                    unsigned& tag=slots[2*f+sub/3][c];
                    if(sub%3==0) assert((tag>>4)==(h>=2?h-1:0));
                    tag=((h+1)<<4)|logical;
                }
                if(chunk&1u) {
                    unsigned pub=((seq+k)&~1u)+col;
                    unsigned idx=2*pub+f;
                    assert(idx==4*h+2*col+f && !ready[idx]);
                    ready[idx]=1;
                    ++flags;
                }
            }
            ++next[col]; return true;
        };
        assert(fill(0) && fill(0) && !fill(0));
        for(unsigned h=0;h<2*visits_max;++h) {
            const unsigned v=h>>1,b=h&1u;
            assert(fill(1));
            const unsigned prev=h?h-1:0;
            unsigned wait=h?4*(2*(prev/2)+((8*(prev&1u)+6u)>>3)+1u):0u;
            assert(wait==4*h && ready[wait+f] && ready[wait+2+f]);
            unsigned mask=0;
            for(unsigned i=0;i<32;++i) {
                unsigned r=(i*17+h)&31u;
                mask|=1u<<r;
                for(unsigned t=8*b;t<8*b+8;++t) {
                    unsigned kt=t^((v&1u)?14u:0u);
                    unsigned x=kt^((v&1u)?12u:0u);
                    assert(x/8==b && slots[2*f+r/16][x]==((h+1)<<4|kt));
                    ++reads;
                }
                unsigned credit=2*((8*v+(8*b+6)/2)/4)+f;
                assert(credit==2*h+f && ++retired[credit]==i+1);
                if(i<31) assert(!fill(0));
            }
            assert(mask==~0u && fill(0)==(h+2<2*visits_max));
            ++turns;
        }
        assert(!fill(1));
    }
    assert(reads==turns*256 && flags==turns*2);
    std::printf("X1 single visit, %u publications, %u reads and %u half visits OK\n",flags,reads,turns);
}

// The regular Y3 slots overlap in precisely the twelve columns L4
// reads first. The other four can be acquired on the return path.
static void first_twelve() {
    unsigned subsets=0;
    for(unsigned phase=0;phase<2;++phase) {
        Tile tile={0u,0u,0u,0u,!phase,phase!=0,false,true};
        unsigned prefix=0, suffix=0;
        for(unsigned t=0;t<16u;++t) {
            auto tx=transfer<true>(tile,phase,t);
            assert(tx.x && !(tx.panel&1u));
            (t<12u ? prefix : suffix)|=1u<<((tx.panel^30u)/2u);
        }
        assert((prefix|suffix)==65535u && !(prefix&suffix));
        for(unsigned row=0;row<4u;++row) for(unsigned mask=0;mask<=65535u;++mask) {
            unsigned total=0;
            for(unsigned c=0;c<16u;++c) {
                unsigned meta=(c<<4)|(row<<2)|1;
                unsigned n=(((meta>>6)&3u)==(phase?3u:0u)) ? 1u : 13u;
                assert((n==13u)==bool(prefix&(1u<<c)));
                if(mask&(1u<<c)) total+=n*3u;
                unsigned j=y3_regular_base(row,phase)/kActStride+2*c;
                unsigned b=y3_regular_base(row,phase+1)/kActStride;
                assert((j>=b && j+1<b+32)==(n==13u));
            }
            assert((total>=468)==((mask&prefix)==prefix));
            assert((total>=480)==(mask==65535u));
            ++subsets;
        }
    }
    for(unsigned h=0;h<=36u;++h) for(unsigned l=0;l<=12u;++l) {
        unsigned pub=13u*h+l;
        assert((pub>=468u)==(h==36u));
        assert((pub>=480u)==(h+l==48u));
    }
    for(unsigned i=0;i<visits_max;++i) {
        unsigned v=i*512u;
        assert(v+512u>v && v+468u>v+35u*13u+12u);
        for(unsigned returns=0;returns<=16u;++returns)
            assert((v+480u+2*returns>=(i+1u)*512u)==(returns==16u));
    }
    std::printf("First twelve %u publication sets, 481 partial-credit pairs OK\n",subsets);
}

// Reassemble W3 in the order W0,W1,X0,X1. Replay every byte of the
// 3D request in vector units and the descriptor walks in 16-byte units.
template<bool Interleave=false>
static void paired_w3() {
    unsigned reads=0,stages=0,writes=0;
    for(unsigned group=0;group<3;++group) {
        unsigned w[16][2][2]{};
        for(unsigned v=0;v<32;++v) {
            Tile tile={0u,0u,0u,0u,!v,v!=0,false,true};
            unsigned covered=0;
            for(unsigned t=0;t<16;++t) {
                unsigned slot=t&1u;
                auto tx=transfer<false>(tile,v,t);
                assert(tx.x && !(tx.panel&1u) && tx.panel<32);
                assert(tx.w==(v==0||t>=2));
                covered|=3u<<tx.panel;
                unsigned masks[16]{},src_count=0;
                for(unsigned r=0;r<16;++r) {
                    unsigned m=(0xe44e4ee4u>>(2*r))&3u,c=(0x0f5aa5f0u>>(2*r))&3u;
                    if((Interleave?(m^c):m)!=2u*slot || !tx.w) continue;
                    ++src_count;
                    for(unsigned d=0;d<16;++d) {
                        if(((0x0f5aa5f0u>>(2*d))&3u)!=c) continue;
                        assert(!masks[d]++);
                        for(unsigned p=0;p<2;++p)
                            w[d][slot][p]=1u+16*(tx.panel+p)+4*group+c;
                    }
                    ++writes;
                }
                assert(src_count==(tx.w?4u:0u));
                for(unsigned d=0;d<16;++d) {
                    unsigned c=(0x0f5aa5f0u>>(2*d))&3u;
                    for(unsigned p=0;p<2;++p)
                        assert(w[d][slot][p]==1u+16*(tx.panel+p)+4*group+c);
                    for(unsigned wg=0;wg<3;++wg) {
                        int ax=4096+int(wg)*(Interleave?1024:512),bw=0;
                        for(unsigned i=0;i<8;++i) {
                            if(i) {
                                ax+=i==4?(Interleave?-258:1278):i%2?2:(Interleave?510:254);
                                bw+=512;
                            }
                            unsigned panel=i>>2, j=i&3u;
                            unsigned srcx=Interleave ? 1024*wg+512*(j/2)+256*panel :
                                                       512*wg+256*(j/2)+1536*panel;
                            assert(unsigned(ax)==4096+srcx+2*(j%2));
                            assert(unsigned(bw)==2048*panel+512*j);
                            assert(bw+512<=4096 && ax<7168);
                            ++reads;
                        }
                    }
                }
                ++stages;
            }
            assert(covered==~0u);
        }
    }
    unsigned vectors=0;
    for(unsigned k=0;k<32;k+=2) for(unsigned c=0;c<16;++c)
        for(unsigned p=0;p<2;++p) for(unsigned y=0;y<16;++y)
            for(unsigned x=0;x<2048;x+=16) {
                unsigned addr=(k+p)*524288u+(16*c+y)*2048u+x;
                assert(addr==((k+p)*16+c)*32768u+(y*2048+x));
                assert(addr<(16u<<20));
                assert(((p*16+y)*2048+x)/16==p*2048+y*128+x/16);
                ++vectors;
            }
    std::printf("Paired W3 (%d), %u stages, %u transfers, %u descriptor pairs, %u global vectors OK\n",
                int(Interleave),stages,writes,reads,vectors);
}

// Check the full 5D X3 request against the two original panel reads
// and simulate vote delivery with the actual physical rank coordinates.
static void eight_senders() {
    unsigned long long boxes=0, arrivals=0;
    for(unsigned strip=0;strip<10296;++strip) for(unsigned r=0;r<4;++r)
        for(unsigned k=0;k<32;k+=2) for(unsigned home=0;home<2;++home) {
            auto line=[&](unsigned panel) {
                unsigned off=((panel&1u)<<7)|((panel&2u)<<5)|((panel>>2)<<8)|
                             (r<<11)|((strip&1u)<<13);
                unsigned flip=(__builtin_popcount(off&(0xaa000u>>7))+home)&1u;
                return (strip/32u)*6u*262144u+((strip/2u)%16u)*16384u+off+32u*flip;
            };
            unsigned z=line(k);
            unsigned y=(z>>4)&7u,page=(z>>8)&1023u,plane=z>>18;
            assert(!(y&1u) && plane+5<6*322);
            for(unsigned g=0;g<6;++g) for(unsigned p=0;p<2;++p) {
                unsigned start=16u*y+p*128u+256u*page+(plane+g)*262144u;
                assert(start==line(k+p)+g*262144u);
                assert((start&31u)==0 && start+32u<=6*322*262144u);
                assert((g*2+p)*4096u==((g/2u)*1024u+(g&1u)*512u+p*256u)*16u);
                ++boxes;
            }
        }
    auto row=[](unsigned r){return (0xe44e4ee4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0x0f5aa5f0u>>(2*r))&3u;};
    auto owner=[&](unsigned r,unsigned lane){
        unsigned cross=row(r)^col(r);
        unsigned codes=(cross&1u)?0x6f01u:0xcea0u;
        return r^((codes>>(4u*((lane^(cross&2u))&3u)))&15u);
    };
    unsigned votes[16][4]{}, phase[16][4]{};
    for(unsigned i=0;i<10296*16;++i) {
        unsigned s=i&1u,b=i&3u;
        unsigned active=0, xfers=0;
        bool w=i<16u || (i%16u)>=2u;
        for(unsigned r=0;r<16;++r) {
            unsigned cross=row(r)^col(r),meta=1u|(row(r)<<2)|((col(r)+4u*(i%3u))<<4);
            bool send=(((meta>>3)^(meta>>5))&1u)==s;
            assert(send==((cross>>1)==s));
            if(!send) continue;
            ++active;
            xfers+=w || (cross&1u);
            if(i>=2) {
                unsigned bucket=(i+2u)&3u;
                assert(votes[r][bucket]==4 && phase[r][bucket]==(((i+14u)>>2u)&1u));
                votes[r][bucket]=0;
                phase[r][bucket]^=1u;
            }
        }
        assert(active==8 && xfers==(w?8u:4u));
        for(unsigned j=0;j<16;++j) {
            unsigned d=(j*7u+i)&15u;
            for(unsigned a=0;a<2;++a) {
                unsigned lane=2*s+a,from=owner(d,lane);
                assert((row(from)^col(from))==lane);
                assert(a ? row(from)==row(d) : col(from)==col(d));
                assert(++votes[from][b]<=4);
                ++arrivals;
                // Each new set of arrivals to one barrier follows a
                // successful wait for its previous use. If the weight
                // is retained the previous step in this slot sent it.
                bool direct=a || w;
                if(i>=4 && !direct) {
                    assert((i-2u)%16u>=2u);
                    assert(owner(d,2*((i-2u)&1u))==from);
                }
            }
        }
        for(unsigned r=0;r<16;++r)
            assert(votes[r][b]==(((row(r)^col(r))>>1)==s ? 4u:0u));
    }
    std::printf("Eight senders, %llu X3 sectors, %llu returns OK\n",boxes,arrivals);
}

// Differential check of the bias/start table, including the endpoints
// of every rounding bin. Check low 32 bits before selecting high bytes.
static void tied_quarters() {
    constexpr uint32_t K=2654435761u, B=0x2a8000u;
    constexpr int limit=1<<26;
    static_assert(uint64_t(K)*50549u + 11547 == (31241ull<<32));
    static_assert(10946u*31241u%50549u == 1u);
    auto delta=[](uint32_t x) {
        uint32_t u=uint32_t((uint64_t(x-B)*50549u+(1ull<<31))>>32);
        uint32_t m=(u*10946u)%50549u;
        return m>25274u ? m-50549u : m;
    };
    unsigned hi=0, edges=0, entries=0, results=0;
    for(uint64_t i=0;i<50549;++i) {
        uint64_t split=(((2*i+1)<<31)+50548)/50549;
        for(uint64_t r=split-1;r<=split;++r) {
            uint32_t x=B+uint32_t(r), d=delta(x), bx=x-d*K;
            assert(B+d>=B-25274u && B+d<=B+25274u);
            assert(bx>=B-48257u && bx<=B+48257u);
            hi=std::max(hi,bx>B?bx-B:B-bx);
            ++edges;
        }
    }
    std::mt19937 rnd(0x9bba4121u);
    for(unsigned sample=0;sample<256;++sample) {
        uint32_t raw[256], folded[256], bx[128], even[128];
        uint32_t table[512]{}, seen[512]{};
        auto store=[&](unsigned at, uint32_t val) {
            assert(at<512 && !seen[at]++); table[at]=val;
        };
        for(unsigned j=0;j<256;++j) {
            raw[j]=sample<5 ? std::array<uint32_t,5>{0,~0u,0x80000000u,B,0x7fffffffu}[sample] :
                             uint32_t(rnd());
            folded[j^1]=(raw[j]-B)*K;
        }
        for(unsigned t=0;t<128;++t) {
            unsigned g=t&3u,k=g*32+(t>>2);
            uint32_t x=folded[2*k+1],d=g?delta(x):0;
            even[t]=B+d; bx[t]=x-d*K;
        }
        for(unsigned t=0;t<128;++t) {
            unsigned g=t&3u,h=t>>2,k=g*32+h;
            uint32_t a1=g==3 ? B : bx[t+1];
            uint32_t by=folded[2*k]-(a1-B)*K;
            if(g==0) { store(2*h,by);store(2*h+1,bx[t]); }
            else {
                assert((t-1)/32==t/32);
                unsigned v=64+4*(k-32);
                store(v,even[t-1]);store(v+1,bx[t]);store(v+2,by);store(v+3,bx[t]);
            }
            if(g==3) { store(448+2*h,even[t]); store(449+2*h,a1); }
        }
        for(auto count:seen) {assert(count==1);++entries;}
        for(unsigned lane=0;lane<4;++lane) {
            uint32_t starts[128]{}, bias[128]{}, next[128]{};
            for(unsigned j=0;j<32;++j) {
                unsigned k=4*j+lane;
                for(unsigned i=0;i<4;++i)
                    starts[j*4+i]=table[k<96?64+4*k+(i==2?0:i):448+2*(k-96)+(i&1)];
            }
            for(unsigned g=0;g<4;++g) for(unsigned j=0;j<8;++j) {
                unsigned t=g*32+4*j, h=4*j+lane;
                if(g) for(unsigned r=0;r<4;++r)
                    next[t-32+r]=table[64+4*(h+(g-1)*32)+r];
                for(unsigned i=0;i<2;++i) {
                    bias[t+2*i]=g ? next[t-32+1+2*i] : table[2*h+1];
                    bias[t+2*i+1]=g ? next[t-32+2] : table[2*h];
                }
                if(g) next[t-32+2]=next[t-32];
                if(g==3) for(unsigned r=0;r<4;++r) next[t+r]=table[448+2*h+(r&1)];
            }
            for(unsigned q=0;q<128;++q) {
                unsigned col=8*(q/4)+2*lane+(q&1);
                assert(next[q]==starts[q] && starts[q]>=B-48257u && starts[q]<=B+48257u);
                for(int dot:{-limit,-limit+1,-1,0,1,limit-1,limit,int(rnd()%(2*limit+1))-limit}) {
                    int32_t acc=int32_t(starts[q])+dot;
                    assert(uint32_t(acc)*K+bias[q]==(uint32_t(dot)+raw[col])*K);
                    ++results;
                }
            }
        }
    }
    std::printf("Tied bias, %u edges, max gap %u, %u table words, %u results OK\n",
                edges,hi,entries,results);
}

// Last two quarters of the projection. Validate both starts, all
// packed top bytes in head operand order and the three barrier addresses.
static void head_quarters() {
    constexpr uint32_t K=2654435761u, B=0x2a8000u;
    auto delta=[](uint32_t x) {
        uint32_t u=uint32_t((uint64_t(x-B)*50549u+(1ull<<31))>>32);
        uint32_t m=(u*10946u)%50549u;
        return m>25274u ? m-50549u : m;
    };
    constexpr unsigned base=2*(112*1024+16)+32;
    static_assert((base&15u)==0 && base+512*4==231488);
    unsigned results=0, packs=0, entries=0;
    std::mt19937 rnd(0xe005dddd);
    for(unsigned sample=0;sample<256;++sample) {
        uint32_t raw[256], folded[256], table[512]{}, seen[512]{};
        auto store=[&](unsigned at, uint32_t val) {
            assert(at<512 && !(at>=256 && at<320) && !seen[at]++);
            table[at]=val; ++entries;
        };
        for(unsigned j=0;j<256;++j) {
            raw[j]=sample<5 ? std::array<uint32_t,5>{0,~0u,0x80000000u,B,0x7fffffffu}[sample] :
                             uint32_t(rnd());
            folded[j^1]=(raw[j]-B)*K;
        }
        for(unsigned j=0;j<128;++j) store(j,folded[j]);
        for(unsigned j=0;j<32;++j) {
            uint32_t x=folded[193+2*j],y=folded[192+2*j];
            uint32_t dx=delta(x),dy=delta(y),bx=x-dx*K,by=y-dy*K;
            store(128+2*j,folded[128+2*j]-(bx-B)*K);
            store(129+2*j,folded[129+2*j]-(by-B)*K);
            for(unsigned r=0;r<4;++r) {
                store(320+4*j+r,r&1?bx:by);
                store((j<16?192:448)+4*(j%16)+r,B+((r&1)?dy:dx));
            }
        }
        for(unsigned j=0;j<512;++j) assert(seen[j]==unsigned(j<256||j>=320));
        for(unsigned b=0;b<3;++b) {
            unsigned off=base+1024+8*b;
            assert(!(off&7u) && !seen[(off-base)/4] && !seen[(off-base)/4+1]);
        }
        for(unsigned lane=0;lane<4;++lane) {
            unsigned writes[128]{};
            uint32_t starts[128],next[128];
            std::fill_n(starts,128,B);
            for(unsigned j=0;j<8;++j) for(unsigned r=0;r<4;++r) {
                starts[64+4*j+r]=table[320+16*j+4*lane+r];
                starts[96+4*j+r]=table[(j<4?192:448)+16*(j%4)+4*lane+r];
            }
            for(unsigned kc=0;kc<8;++kc) {
                uint32_t word[4]{}, expected[4]{};
                for(unsigned jj=0;jj<4;++jj) {
                    unsigned j=kc*4+jj;
                    uint32_t bx,by;
                    if(kc<6) {
                        bx=table[8*j+2*lane+1]; by=table[8*j+2*lane];
                    } else {
                        unsigned q=4*(kc-6)+jj;
                        for(unsigned u=0;u<4;++u) {
                            next[64+4*q+u]=table[320+16*q+4*lane+u];
                            ++writes[64+4*q+u];
                        }
                        bx=next[64+4*q+1];by=next[64+4*q];
                    }
                    for(unsigned r=0;r<4;++r) {
                        unsigned a=4*j+r, col=8*j+2*lane+(r&1);
                        int dot=sample==0?-(1<<26):sample==1?(1<<26):int(rnd()%134217729u)-(1<<26);
                        assert(starts[a]>=B-48257u && starts[a]<=B+48257u);
                        uint32_t output=uint32_t(int(starts[a])+dot)*K+(r&1?by:bx);
                        uint32_t ref=(uint32_t(dot)+raw[col])*K;
                        assert(output==ref); ++results;
                        word[(jj&2)+(r>>1)]|=(output>>24)<<(8*(2*(jj&1)+(r&1)));
                        expected[2*((col%32)/16)+(r>>1)]|=(ref>>24)<<(8*((col%16)/8*2+(col&1)));
                    }
                }
                for(unsigned k=0;k<4;++k) {assert(word[k]==expected[k]);++packs;}
            }
            for(unsigned j=0;j<8;++j) for(unsigned r=0;r<4;++r) {
                unsigned pos=96+4*j+r;
                next[pos]=table[(j<4?192:448)+16*(j%4)+4*lane+r];
                ++writes[pos];
            }
            for(unsigned idx=0;idx<16;++idx) {
                for(unsigned r=0;r<3;++r) {
                    next[16+3*idx+r]=B; ++writes[16+3*idx+r];
                }
                next[idx]=B;++writes[idx];
            }
            for(unsigned a=0;a<128;++a) assert(writes[a]==1 && next[a]==starts[a]);
        }
    }
    std::printf("Projection tie, %u table words, %u full words, %u head fragments OK\n",
                entries,results,packs);
}

// Pair corresponding column pairs in the two halves. Opening and
// closing square layouts use different holes for the common metadata.
template<bool Closing>
static void paired_halves() {
    constexpr uint32_t K=2654435761u, B=0x2a8000u;
    auto delta=[](uint32_t x) {
        uint32_t u=uint32_t((uint64_t(x-B)*50549u+(1ull<<31))>>32);
        uint32_t m=(u*10946u)%50549u;
        return m>25274u ? m-50549u : m;
    };
    constexpr unsigned size=Closing?680:648;
    constexpr unsigned base=2*(112*1024+16)+32;
    static_assert(base+size*4<=227*1024 && base+size*4==231520+(Closing?640:512));
    unsigned results=0, entries=0, reads=0;
    std::mt19937 rnd(0x11a289dd);
    for(unsigned sample=0;sample<256;++sample) {
        uint32_t raw[256], folded[256], table[size]{}, seen[size]{};
        auto store=[&](unsigned at, uint32_t val) {
            assert(at<size && !seen[at]++); table[at]=val; ++entries;
        };
        for(unsigned j=0;j<256;++j) {
            raw[j]=sample<5 ? std::array<uint32_t,5>{0,~0u,0x80000000u,B,0x7fffffffu}[sample] :
                             uint32_t(rnd());
            folded[j^1]=(raw[j]-B)*K;
        }
        for(unsigned j=0;j<64;++j) {
            uint32_t x=folded[129+2*j],y=folded[128+2*j];
            uint32_t dx=delta(x),dy=delta(y),bx=x-dx*K,by=y-dy*K;
            store(2*j,folded[2*j]-(bx-B)*K);
            store(2*j+1,folded[2*j+1]-(by-B)*K);
            unsigned origin0=Closing && j>=32?160:128;
            unsigned origin1=Closing?(j<24?416:424):(j<32?384:392);
            for(unsigned r=0;r<4;++r) {
                store(origin0+4*j+r,r&1?bx:by);
                store(origin1+4*j+r,B+((r&1)?dy:dx));
            }
        }
        for(unsigned j=0;j<size;++j) {
            bool gap=(j>=512 && j<520) || (Closing&&j>=256&&j<288);
            assert(seen[j]==unsigned(!gap));
        }
        for(unsigned lane=0;lane<4;++lane) {
            uint32_t starts[128]{},next[128]{};
            unsigned writes[128]{};
            auto get=[&](uint32_t* dst,unsigned j){
                unsigned off=128+16*j+4*lane;
                if(Closing && j>=8) off+=32;
                if(j>=(Closing?22:24)) off+=8;
                assert(off+4<=size && !((base+4*off)&15u));
                for(unsigned r=0;r<4;++r) {
                    assert(seen[off+r]);
                    dst[4*j+r]=table[off+r];
                    if(dst==next) ++writes[4*j+r];
                }
                ++reads;
            };
            for(unsigned j=0;j<32;++j) get(starts,j);
            for(unsigned g=0;g<4;++g) {
                if(g>=2) for(unsigned j=0;j<8;++j) get(next,8*(g-2)+j);
                for(unsigned a=32*g;a<32*(g+1);++a) {
                    unsigned col=8*(a/4)+2*lane+(a&1);
                    if(g>=2) assert(writes[(a-64)^1]==1);
                    uint32_t bias=g<2?table[col^1]:next[(a-64)^1];
                    assert(starts[a]>=B-48257u && starts[a]<=B+48257u);
                    for(int dot:{-(1<<26),-1,0,1,1<<26,int(rnd()%134217729u)-(1<<26)}) {
                        uint32_t output=uint32_t(int(starts[a])+dot)*K+bias;
                        assert(output==(uint32_t(dot)+raw[col])*K);++results;
                    }
                }
                if(g>=2) for(unsigned j=0;j<8;++j) get(next,8*g+j);
            }
            for(unsigned a=0;a<128;++a) assert(writes[a]==1 && next[a]==starts[a]);
        }
    }
    std::printf("Paired halves (%d), %u table words, %u vector reads, %u full words OK\n",
                int(Closing),entries,reads,results);
}

// Alternate hidden representations. Every comparison checks the full
// word before extraction, including the early add form used by turn_mad.
static void alternating_hidden() {
    constexpr uint32_t K=0x9e3779b1u, scale=0u-K, start=0x2a8000u;
    uint32_t inv=scale;
    for(int j=0;j<5;++j) inv*=2u-scale*inv;
    assert(inv*scale==1u);
    std::mt19937 gen(19051957u);
    auto byte=[](uint32_t x){return int(x&255u)-128;};
    auto high=[](uint32_t x){return int((x>>24)^128u)-128;};
    auto convert=[&](unsigned layer,int sum,int dot,int actual,uint32_t bias) {
        uint32_t raw=(bias-start)*K;
        uint32_t fold=(layer&1) ? raw+(2u*start-uint32_t(sum))*K : ~raw;
        uint32_t acc=uint32_t(actual)+start;
        uint32_t y=acc*scale+fold;
        uint32_t ref=(uint32_t(dot)+bias)*K;
        assert(y==((layer&1)?ref:~ref));
        assert((acc+fold*inv)*scale==y);
        assert(high(y)==((layer&1)?high(ref):-1-high(ref)));
        return y;
    };
    unsigned fixed=0,mixed=0;
    for(int a=-128;a<128;++a) for(int b=-128;b<128;++b) {
        int dot=a*b*4096,s=b*4096;
        for(uint32_t bias:{0u,1u,0xffffffffu,0x80000000u,start,uint32_t(gen())}) {
            convert(0,s,dot,dot,bias);
            convert(1,s,dot,(-1-a)*b*4096,bias);
            fixed+=2;
        }
    }
    int x[4096],enc[4096],o[4096],encoded_o[4096];
    for(int i=0;i<4096;++i) x[i]=enc[i]=byte(gen());
    for(unsigned layer=0;layer<4;++layer) {
        for(int j=0;j<4096;++j) {
            int sum=0,dot=0,actual=0,ws[8]{};
            // Simulate the row gather and the 256-lane repack reduction.
            for(unsigned k=0;k<4096;++k) {
                int w=byte(gen());
                sum+=w;
                ws[k/512]+=w;
                dot+=x[k]*w;
                actual+=enc[k]*w;
            }
            int check=0;
            for(int v:ws) check+=v;
            assert(sum==check);
            uint32_t b=gen();
            o[j]=high((uint32_t(dot)+b)*K);
            encoded_o[j]=high(convert(layer,check,dot,actual,b));
            ++mixed;
        }
        for(unsigned j=0;j<4096;++j) { x[j]=o[j]; enc[j]=encoded_o[j]; }
    }
    for(unsigned j=0;j<4096;++j) assert(x[j]==enc[j]);
    std::printf("Alternating layers, %u full constant dots and %u mixed dots OK\n",fixed,mixed);
}

// Check positive-stride read views for the full unsigned tensor start.
// Compare to signed accumulation for all K prefixes and both extrema.
static void tensor_start() {
    constexpr unsigned base0=224*1024+64+1024,offset=0x150000u;
    constexpr uint32_t K=0x9e3779b1u;
    constexpr unsigned x[8]={204,204,204,204,220,220,220,180};
    unsigned bytes[47*16];
    for(unsigned i=0;i<47*16;++i) bytes[i]=x[i%8];
    unsigned bases=0,results=0,prefixes=0;
    for(unsigned gap:{0u,128u}) for(unsigned b=0;b+224*1024+64+2048+32<=256*1024;b+=1024) {
        const uint64_t desc=(uint64_t(1)<<32)|(8u<<16)|((base0+b+gap)>>4);
        auto read=[&](uint64_t d,unsigned r,unsigned k) {
            unsigned base=16*(d&0x3fffu),lbo=16*((d>>16)&0x3fffu),sbo=16*((d>>32)&0x3fffu);
            unsigned p=base+sbo*(r>>3)+16*(r&7u)+lbo*(k>>4)+(k&15u);
            assert(p>=b+base0+gap && p<b+base0+gap+47*16 && p<b+base0+1024 && !(d>>46));
            return bytes[p-b-base0-gap];
        };
        bool touched[47]{};
        for(unsigned j=0;j<256;++j) for(unsigned i=0;i<64;++i) {
            unsigned acc=0;
            for(unsigned k=0;k<32;++k) {
                acc+=read(desc+1,i,k)*read(desc,j,k);
                touched[(j>>3)+(j&7u)+8*(k>>4)]=true;
            }
            assert(acc==offset);
            ++results;
        }
        for(bool v:touched) assert(v);
        ++bases;
    }
    for(int a:{-128,-127,0,126,127}) for(int w=-128;w<128;++w) {
        uint32_t bias=uint32_t(w)*1234577u+uint32_t(a)*0x9e3779b1u;
        uint32_t fold=(bias-offset)*K;
        int acc=offset;
        for(int k=1;k<=4096;++k) {
            acc+=a*w;
            assert(acc==int(offset)+a*w*k);
            assert(uint32_t(acc)*K+fold==(uint32_t(k*a*w)+bias)*K);
            ++prefixes;
        }
    }
    std::printf("Tensor starts %u bases, %u results and %u signed prefixes OK\n",bases,results,prefixes);
}

// Four adjacent ranks per W column. One vote reaches the writer itself
// only if it sends a weight. Other activation senders need three peers.
static void short_columns() {
    constexpr uint16_t c_pack_xmask[16] = {
        0x4411u, 0x8822u, 0x1144u, 0x2288u, 0x4411u, 0x8822u, 0x1144u, 0x2288u,
        0x1144u, 0x2288u, 0x4411u, 0x8822u, 0x1144u, 0x2288u, 0x4411u, 0x8822u
    };
    constexpr uint16_t c_pack_wmask[16] = {
        0x000fu, 0x000fu, 0x000fu, 0x000fu, 0x00f0u, 0x00f0u, 0x00f0u, 0x00f0u,
        0x0f00u, 0x0f00u, 0x0f00u, 0x0f00u, 0xf000u, 0xf000u, 0xf000u, 0xf000u
    };
    auto row=[](unsigned r){return (0x4e4ee4e4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0xffaa5500u>>(2*r))&3u;};
    unsigned pairs=0,steps=0,votes=0,delivery=0;
    for(unsigned r=0;r<16;++r) {
        assert(row(r)==((r&3u)^((r>>2)&2u)) && col(r)==(r>>2));
        for(unsigned t=0;t<16;++t) {
            assert(((c_pack_xmask[r]>>t)&1u)==unsigned(row(t)==row(r)));
            assert(((c_pack_wmask[r]>>t)&1u)==unsigned(col(t)==col(r)));
            assert((row(t)==row(r)&&col(t)==col(r))==(r==t));
            ++pairs;
        }
    }
    for(unsigned i=0;i<33;++i) for(unsigned step=0;step<16;++step) {
        unsigned slot=step&1u;
        unsigned receipts[16]{},count[16]{},filled[16]{};
        for(unsigned r=0;r<16;++r) {
            const unsigned codes=(row(r)&2u)?0x10ea432u:0x32ea410u;
            for(unsigned lane=2*slot;lane<2*slot+5;++lane) {
                unsigned d=r^((codes>>(4*lane))&15u);
                assert(!(receipts[d]&(1u<<r)));
                receipts[d]|=1u<<r; ++votes; ++count[d];
            }
            for(unsigned d=0;d<16;++d) {
                if((c_pack_xmask[r]>>d)&1u) {
                    unsigned part=1u<<col(r);
                    assert(!(filled[d]&part));
                    filled[d]|=part; ++delivery;
                }
                if((!i||step>=2u)&&(row(r)>>1)==slot&&((c_pack_wmask[r]>>d)&1u)) {
                    unsigned part=16u<<(row(r)&1u);
                    assert(!(filled[d]&part));
                    filled[d]|=part; ++delivery;
                }
            }
        }
        for(unsigned r=0;r<16;++r) {
            bool w=(row(r)>>1)==slot;
            assert(count[r]==(w?7u:3u));
            assert(receipts[r]==((c_pack_xmask[r]^(1u<<r))|(w?c_pack_wmask[r]:0u)));
            assert(filled[r]==((i&&step<2u)?15u:63u));
        }
        ++steps;
    }
    std::printf("Short columns, %u pairs, %u stages, %u votes, %u deliveries OK\n",pairs,steps,votes,delivery);
}

// Keep every logical peer for both closing substeps while moving the
// physical ranks. Check against the original route through the inverse.
static void short_returns() {
    constexpr unsigned perm[]={0,1,14,15,10,11,4,5,8,9,6,7,2,3,12,13};
    constexpr unsigned old_hi[]={0x17,0x17,0x74,0x74,0x2b,0x2b,0x69,0x69,
                                 0x74,0x74,0x17,0x17,0x69,0x69,0x2b,0x2b};
    constexpr unsigned old_lo[]={0x68,0x68,0x7f,0x7f,0x7c,0x7c,0x76,0x76,
                                 0x7f,0x7f,0x68,0x68,0x76,0x76,0x7c,0x7c};
    constexpr unsigned hi[]={0x17,0x17,0x2b,0x2b,0x17,0x17,0x2b,0x2b,
                             0x74,0x74,0x69,0x69,0x74,0x74,0x69,0x69};
    constexpr unsigned lo[]={0x68,0x68,0x7c,0x7c,0x68,0x68,0x7c,0x7c,
                             0x7f,0x7f,0x76,0x76,0x7f,0x7f,0x76,0x76};
    auto row=[](unsigned r){return (0x4e4ee4e4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0xffaa5500u>>(2*r))&3u;};
    unsigned pairs=0,early=0,late=0,high[16]{},low[16]{},one[16]{},other[16]{};
    for(unsigned r=0;r<16;++r) {
        unsigned p=perm[r],x=row(r),y=col(r);
        assert(x==((0xe44e4ee4u>>(2*p))&3u) && y==((0x0f5aa5f0u>>(2*p))&3u));
        unsigned o=x&2?0x10ca6feu:0xfeca610u,n=x&2?0x10e4a32u:0x32e4a10u;
        assert(hi[r]==old_hi[p] && lo[r]==old_lo[p]);
        unsigned lane=(0x2222444455003333ull>>(4*r))&15u;
        assert(lane==((0x3322004444552233ull>>(4*p))&15u));
        unsigned lanes=(0xf0fu>>r)&1?0x84u:0x18u;
        assert(lanes==(((0xc3c3u>>p)&1)?0x84u:0x18u));
        for(unsigned t=0;t<8;++t) {
            unsigned d=r^((n>>(4*t))&15u);
            assert(perm[d]==(p^((o>>(4*t))&15u)));
            ++pairs;
            if(hi[r]>>t&1) { ++high[d]; ++early; }
            if(lo[r]>>t&1) { ++low[d]; ++late; }
            if(lane==t) {
                ++one[d];
                assert(row(d)==x&&col(d)==1);
            }
            if(lanes>>t&1) {
                other[d]+=2;
                assert(row(d)==x&&!(col(d)&1u));
            }
            if(t==(x&1u)) assert(row(d)==0 && col(d)==y);
        }
    }
    for(unsigned r=0;r<16;++r) {
        assert(high[r]==4 && low[r]==(row(r)<2?3u:7u));
        assert(one[r]==(col(r)==1?4u:0u));
        assert(other[r]==(col(r)%2==0?8u:0u));
    }
    std::printf("Short projection, %u physical lanes, %u high, %u low votes OK\n",pairs,early,late);
}

// Check the whole GPU representation including the unsigned W0 input,
// both head starting values and the sixteen paired 64-bit reductions.
static void alternating_network() {
    constexpr uint32_t K=0x9e3779b1u, scale=0u-K;
    auto high=[](uint32_t x){return int((x>>24)^128u)-128;};
    std::mt19937 gen(147317u);
    auto byte=[&](){return int(gen()&255u)-128;};
    int a[4096],enc[4096],y[4096],e[4096];
    unsigned dots=0,pairs=0;
    for(int mode=0;mode<5;mode++) {
        for(int i=0;i<64;i++) a[i]=enc[i]=mode<2 ? -128 : mode<4 ? 127 : byte();
        for(unsigned l=0;l<=5;l++) {
            int n=l==5 ? 32 : 4096;
            uint64_t packed=0;
            uint32_t low=0;
            for(int j=0;j<n;j++) {
                int canonical=0,sum=0;
                uint32_t base=l==0 ? 0u : l==5 ? ((j&1) ? 0x2c000u : 0x42c000u) : 0x2a8000u;
                uint32_t actual=0;
                int segs=(l==5 ? 16 : 1),size=(l==0 ? 64 : 4096/segs);
                static uint32_t parts[16];
                for(int s=0;s<segs;s++) {
                    int partial=int(base);
                    for(int i=s*size;i<(s+1)*size;i++) {
                        int w=mode<4 ? ((mode&1) ? -128 : 127) : byte();
                        sum+=w;
                        canonical+=w*a[i];
                        partial+=w*(enc[i]+(l==0 ? 128 : 0));
                    }
                    actual+=uint32_t(partial);
                    if(l==5) {
                        if(!(j&1)) { assert(partial>=0); parts[s]=uint32_t(partial); }
                        else packed+=parts[s]+(uint64_t(uint32_t(partial))<<32);
                    }
                }
                if(l==5) {
                    if(!(j&1)) low=actual;
                    else {
                        assert(low==uint32_t(packed)&&actual==uint32_t(packed>>32));
                        packed=0;
                        ++pairs;
                    }
                }
                uint32_t bias=gen(),offset=base*uint32_t(segs);
                uint32_t raw=(bias-offset)*K;
                uint32_t f=l==0 ? ~(raw-128u*uint32_t(sum)*K) :
                           (l&1) ? raw+(2u*offset-uint32_t(sum))*K : ~raw;
                uint32_t ref=(uint32_t(canonical)+bias)*K,t=actual*scale+f;
                assert(t==((l&1) ? ref : ~ref));
                y[j]=high(ref);
                e[j]=high(t);
                if(l==5) assert(y[j]==e[j]);
                ++dots;
            }
            for(int i=0;i<n;i++) {a[i]=y[i];enc[i]=e[i];}
        }
    }
    std::printf("Alternating six layers, %u full dots and %u paired head results OK\n",dots,pairs);
}

// Track all 14 16-KiB regions. A normal overwrite requires a return
// two steps earlier. A private one requires the previous reader's vote.
static void rolling_inputs() {
    auto x=[](unsigned t,unsigned g) {
        unsigned p=(t+g+2)&3;
        return (t<=2 || t==15 || t==14) ? (p==3 ? 9u:p) : 7u*(t%2)+g;
    };
    auto w=[](unsigned t,unsigned h) {
        return 7u*(t%2) + ((t==1 || t==15) && h ? 0u : (3u+2*h));
    };
    auto row=[](unsigned r){return (0xe44e4ee4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0x0f5aa5f0u>>(2*r))&3u;};
    for(unsigned g=0;g<2;g++) {
        unsigned votes[16]{};
        for(unsigned r=0;r<16;r++) {
            unsigned owner=((g?0x54bau:0xfe10u)>>(row(r)*4u))&15u;
            assert(row(owner)==row(r) && col(owner)==g);
            ++votes[owner];
        }
        for(unsigned r=0;r<16;r++) assert(votes[r]==(col(r)==g?4u:0u));
    }
    unsigned moves=0,dots=0,steps=0,held=0;
    for(unsigned visits:{1u,2u,3u,4u,5u,255u,visits_max}) {
        int last[14],group[14],tag[14];
        std::fill_n(last,14,-3);
        std::fill_n(tag,14,-1);
        std::fill_n(group,14,-1);
        unsigned armed[4][2]{},arrived[4][2]{};
        for(unsigned it=0;it<visits;it++) {
            unsigned panels=0;
            for(unsigned t=0;t<16;t++) {
                int step=int(16*it+t);
                unsigned p=2*(t^((it&1)?14:0)),bytes=0;
                bool touched[14]{};
                auto tx=transfer<false>({0,0,0,0,it==0,it!=0,false,true},it,t);
                assert(tx.panel==p);
                for(unsigned g=0;g<3;g++) {
                    unsigned pos=x(t,g);
                    assert(pos<14 && !touched[pos]);
                    touched[pos]=true;
                    if((t<=2||t==15)&&g<2) {
                        auto& a=armed[t&3][g];
                        assert((a++&1)==(it&1));
                        if(step) {
                            assert(last[pos]==step-1 && group[pos]==int(g+1));
                            auto& b=arrived[t&3][g];
                            assert((b++&1)==((it^(t==0))&1));
                        }
                        ++moves;
                    } else {
                        assert(last[pos]<=step-2);
                        bytes+=16384;
                    }
                    last[pos]=step;
                    group[pos]=int(g);
                }
                for(unsigned h=0;h<2;h++) {
                    unsigned pos=w(t,h);
                    bool reuse=!tx.w || (it && t==3 && h);
                    for(unsigned half=0;half<2;half++) {
                        unsigned q=pos+half;
                        assert(q<14 && !touched[q] && last[q]<=step-2);
                        touched[q]=true;
                        if(reuse) assert(group[q]==3 && tag[q]==int(p+h));
                        else tag[q]=int(p+h);
                        group[q]=3;
                        last[q]=step;
                    }
                    panels|=1u<<(p+h);
                    if(reuse) ++held;
                    else bytes+=32768;
                }
                if(it==0 && t==2) bytes+=1024;
                assert(bytes==tx.bytes-((t<=2||t==15)?32768:0)-((it&&t==3)?32768:0));
                for(unsigned g=0;g<3;g++) {
                    int xa=int(x(t,g))*1024, wb=7*int(t%2)*1024+3072;
                    for(unsigned h=0;h<2;h++) for(unsigned j=0;j<4;j++) {
                        if(j==0 && h) { xa-=258; wb+=(t==1||t==15)?-4608:512; }
                        else if(j) { xa+=j==2?510:2; wb+=512; }
                        assert(xa==int(x(t,g)*1024+256*h+512*(j/2)+2*(j%2)));
                        assert(wb==int(w(t,h)*1024+512*j));
                        ++dots;
                    }
                }
                ++steps;
            }
            assert(panels==~0u);
        }
        for(unsigned t=0;t<4;t++) for(unsigned g=0;g<2;g++) {
            assert(armed[t][g]==visits && arrived[t][g]==visits-(t==0));
        }
    }
    std::printf("L3 rotation, %u transfers, %u steps, %u resident panels, %u descriptor pairs OK\n",
                moves,steps,held,dots);
}

// Dependency graph for two consumer warpgroups with one group outstanding.
// Input-ready flags and the previous visit's output return are external here.
static void rolling_credits() {
    enum Event {Issue,Ready,Lead,One,Two,Return,Count};
    constexpr unsigned steps=16*5, nodes=16*steps*Count;
    unsigned required[nodes]{}, sent=0, issued=0;
    std::vector<std::vector<unsigned>> after(nodes);
    auto id=[](unsigned r,unsigned s,Event e){return (16*s+r)*Count+e;};
    auto edge=[&](unsigned a,unsigned b){
        assert(a<nodes && b<nodes && a!=b);
        after[a].push_back(b);
        required[b]++;
    };
    auto row=[](unsigned r){return (0xe44e4ee4u>>(2*r))&3u;};
    auto col=[](unsigned r){return (0x0f5aa5f0u>>(2*r))&3u;};
    auto needs=[&](unsigned rx,unsigned tx,unsigned slot){
        return row(rx)==row(tx) || (col(rx)==col(tx) && row(tx)/2==slot);
    };
    for(unsigned r=0;r<16;r++) for(unsigned s=0;s<steps;s++){
        const unsigned k=s%16,t=s&1u;
        if(s) edge(id(r,s-1,Issue),id(r,s,Issue));
        if(s>=2)edge(id(r,s-2,Return),id(r,s,Issue));
        if(s+1<steps)edge(id(r,s+1,Issue),id(r,s,Lead));
        if(k==15){
            edge(id(r,s-1,Lead),id(r,s,Ready));
            edge(id(r,s,Two),id(r,s,One));
        }
        // First warp of group zero waits for the other two votes.
        for(auto g:{Lead,One,Two}){
            edge(id(r,s,Ready),id(r,s,g));
            if(s)edge(id(r,s-1,g),id(r,s,g));
            if(!k && s) edge(id(r,s-1,Return),id(r,s,g));
            const unsigned last=s+unsigned(g!=Lead && k!=15);
            assert(last%16>=k && last-s<=1);
            const unsigned gate=last==s?6+t:7-(last&1);
            assert(gate==6+t);
            edge(id(r,last,g),id(r,s,Return));
        }
        unsigned set=0, code=(row(r)&2u)?0x10ca6feu:0xfeca610u;
        for(unsigned l=t*2;l<t*2+5;l++){
            unsigned tx=r^((code>>(4*l))&15u);
            assert(!(set&(1u<<tx)));
            set|=1u<<tx; ++sent;
            if(s+2<steps)edge(id(r,s,Return),id(tx,s+2,Issue));
        }
        for(unsigned tx=0;tx<16;tx++){
            assert(bool(set&(1u<<tx))==(needs(r,tx,t) && !(r==tx && row(r)/2!=t)));
            if(needs(r,tx,t))edge(id(tx,s,Issue),id(r,s,Ready));
        }
        ++issued;
    }
    std::vector<unsigned> available;
    for(unsigned i=0;i<nodes;++i)if(!required[i])available.push_back(i);
    unsigned done=0;
    while(!available.empty()){
        unsigned i=available.back(); available.pop_back();
        done++;
        for(unsigned j:after[i]){
            assert(required[j]);
            if(--required[j]==0)available.push_back(j);
        }
    }
    assert(done==nodes && sent==issued*5);
    std::printf("Rolling credits, %u issues, %u votes, %u events OK\n",issued,sent,done);
}

int main() { rolling_credits(); rolling_inputs(); alternating_network(); short_returns(); short_columns(); tensor_start(); alternating_hidden(); paired_halves<false>(); paired_halves<true>(); head_quarters(); tied_quarters(); eight_senders(); paired_w3<true>(); paired_w3(); first_twelve(); x1_half_visits(); first_eight(); ordered_issues(); hint_middle(); held_turn(); opening_role_map(); pair_vector_address(); staged_pair_inputs(); asymmetric_pair(); three_producers(); register_embedding(); cover(80u); row_publications(); check_joins(); x1_epochs(); x1_three_halves(); inline_refills(); x1_complete(); x1_slots(); staged_input(); coupled(); numeric(); cover(); w_routes(); sectors(); pipeline(); finish(); }
