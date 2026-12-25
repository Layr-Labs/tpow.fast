// Allocation, credit and value checks for the eight projection slots.
// Compile as C++17 with assertions enabled.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include "../tpow_device.cuh"
#include <array>
#include <cassert>
#include <cstdio>
#include <vector>

using namespace tpow_schedule;
using Slots=HeadSlots;
constexpr unsigned units=48u, vectors=128u;
constexpr unsigned steps=264u*kLayerK;
static_assert(kY3Head==0 && Slots::lag==4+ClosingRing::slots && Slots::size==8);

static void aligned_page() {
    constexpr size_t page=size_t(2)<<20;
    // The existing pool rounds its base up. The alignment reserve
    // remains intact except on a separate, unaligned ring allocation.
    for (unsigned gap=0;gap<page;gap++) {
        assert(Slots::fits(gap,9*page)==(gap==0));
        assert(Slots::fits(gap,10*page));
        assert(!Slots::fits(gap,9*page-1));
        assert(!Slots::fits(gap,0));
    }
    unsigned reads=0;
    for (unsigned home=0;home<2;home++) {
        std::array<unsigned,512> used{};
        constexpr uint64_t base=0x5ff600000ull;
        for (unsigned j=0;j<8;j++) {
            auto slot=base+Slots::reserve_base(j,home);
            for (unsigned u=0;u<48;u++) {
                unsigned k=j*64u+(u&~1u);
                k+=unsigned(__builtin_parity(k&0xabu))^home;
                assert(k<512 && unsigned(__builtin_parity(k&0xabu))==home);
                assert(used[k]++==(u&1u));
                for (unsigned i=0;i<128;i++) {
                    const uint64_t actual=(slot^Slots::reserve_delta(u))+16u*i;
                    const uint64_t expected=base+8*page+4096u*k+(u&1u)*2048u+i*16u;
                    assert(actual==expected && actual>=base+8*page && actual+16<=base+9*page);
                    ++reads;
                }
            }
        }
        unsigned taken=0;
        for (auto v:used) { assert(!v || v==2);taken+=v==2; }
        assert(taken==192);
    }
    assert(reads==98304);
    std::printf("Aligned page, %u vectors and %zu alignment gaps OK\n",reads,page);
}

static void pages() {
    aligned_page();
    unsigned reads=0;
    for (unsigned mask=0;mask<256;++mask) {
        // This aligned base also exercises crossing the low-word boundary.
        constexpr uint64_t base=0x5ff600000ull;
        std::array<unsigned,4096> used{};
        for (unsigned j=0;j<64;++j) {
            unsigned origin=x1_start(x1_slot(j),mask>>(j/8));
            for (unsigned wg=0;wg<3;++wg)
                for (unsigned g=0;g<4;++g) {
                    unsigned sector=origin+6*wg+3*(g%2)+256*(g/2);
                    assert(sector<4096 && !used[sector]);
                    used[sector]=1;
                }
        }
        // Every input read, including the deferred digest's next X1,
        // stays in a sector reserved by an actual writer.
        for (unsigned j=0;j<64;++j)
            for (unsigned col=0;col<4;++col)
                for (unsigned t=0;t<3;++t) {
                    unsigned i=x1_start(x1_slot(j),mask>>(j/8));
                    assert(used.at(i+256*(col/2)+9*(col%2)+3*t)==1);
                }
        for (unsigned s=0;s<8;++s) {
            const unsigned page=Slots::page(s);
            assert(page==4+s/2);
            const auto slot=base+Slots::start(s,mask>>page);
            for (unsigned u=0;u<units;++u) {
                unsigned blk=u/2;
                unsigned sector=page*512+(s%2)*256+(blk/3)*32;
                sector+=(blk%3==0?0:blk%3==1?2:30);
                if (unsigned(__builtin_parity(sector&0xab))!=((mask>>page)&1u)) ++sector;
                assert(sector>=4*512 && sector<4096);
                if (!(u&1)) {
                    assert(!used[sector]);
                    used[sector]=2;
                } else assert(used[sector]==2);
                for (unsigned i=0;i<vectors;++i) {
                    auto offset=Slots::relative(u);
                    const uint64_t addr=(slot^offset)+16*i;
                    const uint64_t want=base+uint64_t(4096)*sector+2048*(u%2)+16*i;
                    assert(addr==want && (addr&15u)==0);
                    // Reconstruct from the line index in clear_part_kernel.
                    unsigned line=s*768+16*u+i/8;
                    unsigned n=line/16;
                    assert(n/48==s && n%48==u && (line%16)*8+i%8==i);
                    ++reads;
                }
            }
        }
        unsigned occupied=0;
        for (auto v:used) occupied+=v==2;
        assert(occupied==192);
    }
    assert(reads==12582912u);
    std::printf("Projection slots, %u vectors across 256 placements OK\n",reads);
}

static void intervals() {
    // At L3 visit v the acquire at t14 of v-1 saw all 16
    // returns of v-1-slots. Each return follows the reductions of
    // v-4-slots. The clear precedes this visit's Y3 release.
    unsigned active=0, tails=0;
    for (unsigned v=1;v<=steps;++v) {
        const unsigned packets=balanced_packets(v);
        const unsigned r=v-packets;
        const unsigned packed=packets?Slots::prefix(r):0;
        if (!packets) {
            assert(!Slots::tail(0,0) && !Slots::tail(v*units-1,0));
            continue;
        }
        assert(r>Slots::lag && packed==units*(r-Slots::lag));
        assert(size_t(packed)*512<size_t(r)*units*2048);
        assert(!Slots::tail(packed-1,packed) && !Slots::tail(r*units,packed));
        for (unsigned u=packed;u<r*units;++u) {
            assert(Slots::tail(u,packed));
            const unsigned strip=u/units;
            assert(strip<r && strip+8>=r && strip+Slots::lag>=r);
            ++tails;
        }
        for (unsigned i=0;i<units;++i) {
            const unsigned n=v*units-i;
            assert(n>r*units && !Slots::tail(n-1,packed));
        }
        ++active;
    }
    for (unsigned s=0;s<steps;++s) {
        unsigned read=s+Slots::lag;
        unsigned credit=read-1-ClosingRing::slots;
        assert(credit==s+3 && s+Slots::size>read);
        assert((read-Slots::lag)%8==s%8 && y3_regular_base(3,s)==y3_regular_base(3,s%8));
    }
    assert(tails==units*Slots::lag*active);
    std::printf("Projection slots, %u lengths, %u paired, %u tail units OK\n",
                steps,active,tails);
}

// Count completed producer visits visible to each warp. Include only
// the turn barriers used to justify the read. An arrive contributes
// its predecessors to the sync and need not wait for anybody else.
static void credits() {
    static_assert(l4_projection_cut(17u)==5u && kY3Prefix==12u);
    using Stamp=std::array<unsigned,12>;
    Stamp clock[12]{}, previous15{};
    auto merge=[](Stamp& dst,const Stamp& src) {
        for (int p=0;p<12;++p) if (dst[p]<src[p]) dst[p]=src[p];
    };
    unsigned seen=0;
    for (unsigned v=0;v<steps;++v) {
        // WG2 consumes the previous visit's arrival from WG1 at t0.
        if (v) for (int w=8;w<12;++w) merge(clock[w],previous15);
        // Return at t10 or t14. Use the weaker clock before either.
        // The corresponding L3 t14 acquire transfers this to all
        // of L3 through its last stage, before the next visit.
        unsigned read=v+1+ClosingRing::slots;
        if (read>=Slots::lag && read<steps) {
            unsigned target=read-Slots::lag;
            for (int p=0;p<12;++p) {
                assert(clock[0][p]>=target+1);
                ++seen;
            }
            // In this model the same barriers alone would not
            // establish completion of a strip one visit newer.
            assert(clock[0][4]<target+2);
        }
        // Both 9 and 10 join WG2 and WG0 before the reductions.
        Stamp joins{};
        for (int w=0;w<12;++w) if (w<4 || w>=8) merge(joins,clock[w]);
        for (int w=0;w<4;++w) merge(clock[w],joins);
        // 15 is after the WGMMA commit but before the REDG group.
        for (int w=4;w<8;++w) merge(previous15,clock[w]);
        for (int w=0;w<12;++w) clock[w][w]=v+1;
    }
    assert(seen==(steps-Slots::lag)*12u);
    std::printf("Projection slots, %u warp completion checks OK\n",seen);
}

static unsigned select_bytes(unsigned a,unsigned b,unsigned ctrl) {
    unsigned x=0;
    for (unsigned i=0;i<4;++i) {
        unsigned j=(ctrl>>(4*i))&7u;
        x|=(((j<4?a:b)>>(8*(j&3)))&255u)<<(8*i);
    }
    return x;
}

// Check selection of the two home-compatible projection pages and the
// three views of each sector. Include all initial-clear line addresses.
static void page_pair() {
    constexpr unsigned page=1u<<21;
    unsigned locations=0;
    for(unsigned pattern=0;pattern<8;++pattern) {
        const unsigned bit[3]={pattern&1u,(pattern>>1)&1u,pattern>>2};
        const unsigned a=((bit[0]^bit[1]) & (bit[0]^bit[2]))&1u;
        const unsigned b=1u+((bit[0]^bit[1])&1u);
        assert(a<b && b<3 && bit[a]==bit[b]);
        std::vector<uint8_t> vectors(3*page/16);
        for(unsigned slot=0;slot<16;++slot) {
            unsigned off=((slot&1u)<<16)|((slot&2u)<<17)|((slot&4u)<<18);
            unsigned origin=a*page+off+(slot>=8?(b-a)*page:0u);
            for(unsigned f=0;f<768*8u;++f) {
                unsigned blk=f>>8, sub=f&255u;
                unsigned pos=((blk&7u)<<13)|((blk&8u)<<14)|((blk&16u)<<15);
                pos|=(__builtin_parity(pos&0xaa000u)^bit[a])<<12;
                unsigned addr=origin+pos+16u*sub;
                assert(addr/page==(slot<8?a:b));
                assert(__builtin_parity(addr&0xab000u)==int(bit[addr/page]));
                assert(++vectors.at(addr/16u)==1);
                unsigned unit=f/128u, lane=(f%128u);
                unsigned warp=pos|((unit&1u)<<11);
                unsigned producer=origin+(warp|((lane%16u)<<4))+(lane/16u)*256u;
                unsigned reader=origin+(warp|(lane<<4));
                assert(addr==producer && addr==reader);
                ++locations;
            }
        }
    }
    assert(locations==786432);
    std::printf("Projection page pair, %u vectors OK\n",locations);
}

static void sums(bool dual, unsigned odd=0x2c000u) {
    // Simulate 16 independent L4 producers, one vector reader
    // per regular L3 unit, and four reuses of every position.
    constexpr unsigned turns=32;
    using Pair=std::array<uint64_t,256>;
    std::vector<Pair> ring(8*units);
    std::vector<Pair> second(8*units);
    std::vector<unsigned> reference(turns*units*vectors),packed(reference.size());
    unsigned state=37, seen=0;
    auto random_word=[&](){state=1664525u*state+1013904223u;return state;};
    unsigned bias[32];
    for (auto& x:bias) x=random_word();
    auto index=[](unsigned s,unsigned u,unsigned i) {return (s*units+u)*vectors+i;};
    auto convert=[&](unsigned s,bool consume) {
        for (unsigned row=0;row<4;++row) for (unsigned col=0;col<12;++col) {
            unsigned unit=row*12+col;
            auto& cur=ring[(s%8)*units+unit];
            for (unsigned i=0;i<vectors;++i) {
                unsigned v[4];
                for (unsigned j=0;j<4;++j) {
                    auto z=cur[2*i+j/2];
                    unsigned p=unsigned(z>>(32*(j%2)));
                    auto& other=second[(s%8)*units+unit][2*i+j/2];
                    if(!consume || !dual) assert(other==0);
                    if(consume) p+=unsigned(other>>(32*(j%2)));
                    unsigned correction=16u*(j%2?odd:0x42c000u);
                    unsigned a=bias[head_pair_col(i)+j]-correction;
                    v[j]=p*tpow::Q_MUL+a*tpow::Q_MUL;
                }
                unsigned xy=select_bytes(v[0],v[1],0x3270);
                unsigned zw=select_bytes(v[2],v[3],0x3270);
                unsigned value=select_bytes(xy,zw,0x5713);
                assert(value==reference[index(s,unit,head_pair_word(i))]);
                packed[index(s,unit,i)]=value;
                if (consume) {
                    cur[2*i]=cur[2*i+1]=0;
                    auto& alt=second[(s%8)*units+unit];
                    alt[2*i]=alt[2*i+1]=0;
                }
            }
        }
    };
    for (unsigned s=0;s<turns;++s) {
        if (s>=Slots::lag) convert(s-Slots::lag,true);
        for (unsigned unit=0;unit<units;++unit) {
            auto& cur=ring[(s%8)*units+unit];
            for (unsigned lane=0;lane<32;++lane) for (unsigned k=0;k<8;++k) {
                const unsigned idx=32*k+lane;
                auto& alt=second[(s%8)*units+unit][idx];
                assert(cur[idx]==0 && alt==0);
                int32_t x=0,y=0;
                for (unsigned p=0;p<16;++p) {
                    auto draw=[&](){
                        return s==0?-4194304:s==1?4194304:int(random_word()%8388609)-4194304;
                    };
                    const int a=draw(),b=draw();
                    x+=a;y+=b;
                    const unsigned meta=(p<<4)|((unit/12u)<<2);
                    const unsigned extra=dual && s+Slots::lag<turns ? ((meta>>1u)&8u) : 0u;
                    auto& z=extra?alt:cur[idx];
                    z+=uint32_t(0x42c000u+a) | (uint64_t(odd+b)<<32);
                    ++seen;
                }
                unsigned i=idx/2, c=8*(k/2)+2*(lane%4), r=lane/4+8*(k%2);
                // Two adjacent lanes supply four bytes of one digest word.
                assert(head_pair_col(i)+2*(lane%2)==c);
                assert(head_pair_word(i)==r*8u+(k/2)*2u+(lane%4)/2u);
                unsigned& dest=reference[index(s,unit,head_pair_word(i))];
                dest|=(uint32_t(uint8_t(tpow::q(x,bias[c]))) |
                     (uint32_t(uint8_t(tpow::q(y,bias[c+1])))<<8))<<(16*(lane%2));
            }
        }
    }
    for (unsigned s=turns-Slots::lag;s<turns;++s) convert(s,false);
    std::array<unsigned,vectors> words{};
    for (unsigned f=0;f<vectors;++f) {
        unsigned g=(f&7u)|((f&24u)<<2)|((f&96u)>>2);
        assert(++words.at(head_pair_word(g))==1);
    }
    for (unsigned u=0;u<turns*units;++u)
        for (unsigned f=0;f<vectors;++f) {
            unsigned g=(f&7u)|((f&24u)<<2)|((f&96u)>>2);
            assert(packed[u*vectors+g]==reference[u*vectors+head_pair_word(g)]);
        }
    std::printf("Projection %s (odd offset %u), %u paired additions, %zu words OK\n",dual?"split":"single",odd,seen,packed.size());
}

// The per-column order only selects the time of an update, never
// its value or its destination. Check both the order and the packed sum.
static void head_orders() {
    constexpr unsigned offsets[8]={0,1,6,5,3,7,2,4};
    auto target=[](unsigned col,unsigned i) {
        constexpr unsigned seq[8]={0,1,6,5,3,7,2,4};
        return (col+seq[i])&7u;
    };
    unsigned sync=0, baseline=0, worst=0, adjacent=0;
    for(unsigned a=0;a<16u;++a) {
        bool seen[8]{};
        for(unsigned j=0;j<8u;++j) {
            unsigned k=target(a,j);
            assert(k==((a+offsets[j])&7u) && !seen[k]);
            seen[k]=true;
            for(unsigned b=0;b<a;++b) {
                ++baseline;
                sync+=k==target(b,j);
            }
        }
        for(unsigned b=0;b<16u;++b)for(unsigned d=1;d<8u;++d) {
            unsigned same=0;
            for(unsigned j=d;j<8;++j)same+=target(a,j)==target(b,j-d);
            if(same>worst)worst=same;
            if(d==1u && same>adjacent)adjacent=same;
        }
    }
    assert(sync==64u && baseline==960u && adjacent==1u && worst==2u);
    unsigned count=0,state=91344u;
    auto random_word=[&](){state=1664525u*state+1013904223u;return state;};
    for(unsigned home=0;home<2;++home)for(unsigned test=0;test<3u;++test)for(unsigned visit=0;visit<8;++visit) {
        for(unsigned u=0;u<48u;++u) {
            const unsigned blk=u/2u;
            const unsigned coord=((blk&7u)<<13)|((blk&8u)<<14)|((blk&16u)<<15);
            const unsigned aux=unsigned(__builtin_parity(coord&0xaa000u))^home;
            const unsigned warp=coord+(aux<<12)+((u&1u)<<11);
            const unsigned base=(visit&1u)*65536u+(visit&2u)*131072u+(visit&4u)*262144u;
            assert(!(base&warp));
            for(unsigned lane=0;lane<32u;++lane) {
                uint64_t z[8]{}, source[16][8]{};
                int32_t sx[8]{},sy[8]{};
                for(unsigned col=0;col<16u;++col)for(unsigned k=0;k<8u;++k) {
                    auto draw=[&](){return test==0?-4194304:test==1?4194304:int(random_word()%8388609u)-4194304;};
                    const int x=draw(),y=draw();
                    sx[k]+=x;sy[k]+=y;
                    source[col][k]=uint32_t(0x42c000u+x)|(uint64_t(0x2c000u+y)<<32);
                }
                for(unsigned t=0;t<8u;++t)for(unsigned i=0;i<16u;++i) {
                    unsigned col=(i*5u+t*3u)&15u;
                    unsigned packed=warp|(col&7u);
                    unsigned k=target(packed&7u,t);
                    unsigned addr=base+((packed&~7u)|(lane<<3))+k*256u;
                    assert(addr==base+warp+8u*(32u*k+lane) && addr+8u<=2097152u);
                    z[k]+=source[col][k];
                    ++count;
                }
                for(unsigned k=0;k<8u;++k) {
                    assert(uint32_t(z[k])-16u*0x42c000u==uint32_t(sx[k]));
                    assert(uint32_t(z[k]>>32)-16u*0x2c000u==uint32_t(sy[k]));
                }
            }
        }
    }
    assert(count==9437184u);
    std::printf("Head orders %u updates, equal-step pairs %u -> %u, worst lag %u OK\n",
                count,baseline,sync,worst);
}

// Model a dense K-major unsigned B. The low 24 bytes of bias bank 1
// are busy with L4 completion barriers. Check every possible aligned
// base that fits the shared descriptor and both neighbouring guards.
template<unsigned split> static void dense_fill() {
    constexpr unsigned active=231520, start=230656, stride=256;
    constexpr unsigned cols=24, products=4, width=cols/2, begin=split-products*width;
    constexpr unsigned offset=32u*192u*224u;
    static_assert(offset==0x150000u && begin%16==0 && begin>=16);
    static_assert(start>=230464+24 && start+cols*32+48<=231488);
    unsigned total=0,bases=0;
    for(unsigned base=0;base+active<=262144;base+=1024) {
        ++bases;
        const unsigned byte=base+start;
        uint64_t desc=(3ull<<62)|(16ull<<32)|(1ull<<16)|(byte>>4);
        std::array<unsigned char,1024> mem{};
        for(unsigned tid=0;tid<2*cols;++tid)
            for(unsigned j=0;j<16;++j) mem.at(192u+16u*tid+j)=224;
        std::array<unsigned,1024> touched{};
        for(unsigned i=0;i<cols;++i) {
            unsigned sum=0;
            for(unsigned k=0;k<32;++k) {
                unsigned row=(i/8)*unsigned((desc>>32)&0x3fffu)*16u+(i%8)*32u;
                unsigned p=unsigned(desc&0x3fffu)*16u+row+k;
                unsigned at=(p^((p>>3)&16u))-(base+230464);
                assert(++touched.at(at)==1);
                sum+=192u*mem.at(at);
            }
            assert(sum==offset);
        }
        for(unsigned k=0;k<1024;++k)
            assert(touched[k]==unsigned(k>=192u && k<192u+32u*cols));
        // Also check four interleaved views starting one 16 B vector
        // apart. All four reference immutable bytes of value 224 and use
        // distinct physical positions within their own 24x32 matrices.
        for(unsigned j=0;j<48;++j) mem.at(192u+32u*cols+j)=224;
        for(unsigned j=0;j<products;++j) {
            uint64_t d=(16ull<<32)|(8ull<<16)|((byte>>4)+j);
            touched.fill(0);
            for(unsigned r=0;r<cols;++r) {
                unsigned sum=0;
                for(unsigned k=0;k<32;++k) {
                    unsigned p=16u*unsigned(d&0x3fffu)+16u*(r%8)+k%16
                        +16u*((r/8)*unsigned((d>>32)&0x3fffu)+(k/16)*unsigned((d>>16)&0x3fffu));
                    unsigned at=p-(base+230464);
                    assert(++touched.at(at)==1);
                    sum+=192u*mem.at(at);
                }
                assert(sum==offset);
            }
            for(unsigned k=0;k<1024;++k)
                assert(touched[k]==unsigned(k>=192+16*j && k<192+16*j+32*cols));
        }
        assert(stride==16u*((desc>>32)&0x3fffu));
        for(unsigned lane=0;lane<384;++lane) {
            std::array<unsigned,128> visits{};
            for(unsigned i=split;i<128;++i)++visits[i];
            for(unsigned i=0;i<products;++i)for(unsigned j=0;j<width;++j) {
                ++visits.at(begin+i*width+j);
                ++total;
            }
            for(unsigned i=0;i<16;++i) {
                ++visits[i];
                for(unsigned j=0;j<(begin-16)/16;++j)++visits.at(16u+i*((begin-16)/16)+j);
            }
            for(auto v:visits)assert(v==1);
        }
    }
    unsigned state=381;
    auto random_word=[&](){state=1664525u*state+1013904223u;return state;};
    for(unsigned set=0;set<1024;++set) {
        int32_t x=0;
        for(unsigned i=0;i<4096;++i) {
            int32_t a=set<2?-128:int32_t(random_word()>>24)-128;
            int32_t b=set==0?127:set==1?-128:int32_t(random_word()>>24)-128;
            x+=a*b;
            uint32_t bias=random_word();
            uint32_t hi=(offset+uint32_t(x))*tpow::Q_MUL+(bias-offset)*tpow::Q_MUL;
            assert(int8_t(hi>>24)==tpow::q(x,bias));
        }
    }
    assert(bases==30 && total==384u*30u*48u);
    std::printf("Dense reset, %u bases, %u words, 4194304 prefixes OK\n",bases,total);
}

// Check the square L4 route, including the independent late W5 lookup.
static void closing_columns() {
    auto pick=[](unsigned group,unsigned local) {
        return (5u*group)^((0xdb60u>>(4u*local))&15u);
    };
    unsigned seen[4][16]{}, mask=0;
    for (unsigned g=0;g<4;++g) {
        unsigned hi=0,lo=0,h2=0,l2=0;
        for (unsigned c=0;c<4;++c) {
            unsigned k=pick(g,c), v=pick(c,g);
            hi|=1u<<(k/4); lo|=1u<<(k%4);
            h2|=1u<<(v/4); l2|=1u<<(v%4);
            assert(k<16 && !(mask&(1u<<k)));
            mask|=1u<<k;
        }
        assert(hi==15 && lo==15 && h2==15 && l2==15);
        for (unsigned id=0;id<16;++id) {
            unsigned row=(0xe44e4ee4u>>(2*id))&3u;
            unsigned local=(0x0f5aa5f0u>>(2*id))&3u;
            assert(++seen[row][pick(g,local)]==1u);
        }
    }
    assert(mask==65535);
    unsigned state=4387;
    auto word=[&](){state=1664525u*state+1013904223u;return state;};
    std::array<unsigned,4096> bias;
    std::vector<int8_t> proj(16*8192);
    for (auto& b:bias) b=word();
    for (auto& v:proj) v=int8_t(word()>>24);
    constexpr unsigned dbl[]={0,2,3,1};
    for (unsigned row=0;row<768;++row) {
        std::array<int,4096> acc;
        for (auto& a:acc) a=int(word()&0x7ffffffu)-0x4000000;
        int actual[32]{},ref[32]{};
        for (unsigned f=0;f<4096;++f)
            for (unsigned k=0;k<32;++k)
                ref[k]+=int(tpow::q(acc[f],bias[f]))*proj[f*32+k];
        for (unsigned g=0;g<4;++g)
            for (unsigned l=0;l<4;++l) {
                unsigned c=pick(g,l);
                unsigned metadata=(c<<4)|((row/192)<<2);
                unsigned late=4*(g^l)+(g^dbl[l]);
                assert(late==c && seen[row/192][late]==1);
                for (unsigned f=0;f<256;++f) {
                    unsigned j=(metadata>>4)*256+f;
                    int x=tpow::q(acc[j],bias[j]);
                    for (unsigned k=0;k<32;++k)
                        actual[k]+=x*proj[late*8192+f*32+k];
                }
            }
        for (unsigned k=0;k<32;++k) assert(actual[k]==ref[k]);
    }
    std::puts("Closing columns, 64 owners and 24576 exact projection sums OK");
}

// Check adjacent-rank multicasts and the per-pair head votes across
// repeated barrier phases. Use the actual packed square route words.
static void projection_pairs() {
    unsigned reads=0, votes=0;
    for(unsigned group=0;group<4;++group) {
        auto row=[](unsigned r){return (0xe44e4ee4u>>(2*r))&3u;};
        auto col=[&](unsigned r){return 4*group+((0x0f5aa5f0u>>(2*r))&3u);};
        unsigned expected[16]{}, sent[16]{}, ready[16]{}, cast[16]{};
        for(unsigned v=0;v<steps;++v) {
            unsigned active=0, targets=0;
            auto progress=[&](unsigned r) {
                unsigned first=r&14u;
                if((active&(3u<<first))!=(3u<<first)) return;
                unsigned mask=3u<<(first&14u);
                assert(!(targets&mask) && sent[first]==v+1);
                ++cast[first];
                assert(cast[first]==v+1);
                for(unsigned d=0;d<16;++d) if((mask>>d)&1u) {
                    assert(col(d)==col(first) && row(d)/2==row(first)/2);
                    assert(expected[d]==8192 && ready[d]==v);
                    expected[d]-=8192;
                    ++ready[d];
                    ++reads;
                }
                targets|=mask;
            };
            for(unsigned i=0;i<16;++i) {
                unsigned rank=(v+7*i)&15u, x=row(rank);
                assert(!(active&(1u<<rank)) && !expected[rank]);
                active|=1u<<rank;
                expected[rank]=8192;
                if(x&1u) {
                    unsigned lane=(x&2u)?6u:1u;
                    unsigned codes=(x&2u)?0x10ca6feu:0xfeca610u;
                    unsigned dest=rank^((codes>>(4*lane))&15u);
                    assert(dest==(rank^1u) && row(dest)==x-1 && col(dest)==col(rank));
                    assert(sent[dest]==cast[dest] && (sent[dest]&1u)==(v&1u));
                    ++sent[dest]; ++votes;
                }
                progress(rank);
            }
            assert(targets==65535);
        }
        for(unsigned r=0;r<16;++r) {
            assert(!expected[r] && ready[r]==steps);
            assert(sent[r]==cast[r] && cast[r]==((r&1u)?0u:steps));
        }
    }
    assert(reads==64u*steps && votes*2u==reads);
    std::printf("Paired projection, %u remote arrivals and %u destination completions OK\n",votes,reads);
}

// Leave the lower 56 KiB unchanged, place W before X in the upper
// 56 KiB. Check the normal and split arrivals and W5 overlap.
static void contiguous_weights() {
    unsigned reads=0,stages=0,slices=0;
    for(unsigned q=0;q<16;++q) {
        unsigned w[2][2]{};
        for(unsigned v=0;v<32;++v) {
            Tile tile={0u,q,0u,0u,!v,v!=0,false,true};
            unsigned covered=0;
            for(unsigned t=0;t<16;++t) {
                unsigned slot=t&1u;
                auto tx=transfer<true>(tile,v,t);
                unsigned k=tx.panel^30u;
                assert(!(k&1u) && k<32 && tx.x);
                covered|=3u<<k;
                unsigned units[28]{};
                auto deposit=[&](unsigned off,unsigned bytes,unsigned id){
                    assert(!(off%4096) && !(bytes%4096) && off+bytes<=114688);
                    for(unsigned i=off/4096;i<(off+bytes)/4096;++i) {
                        assert(units[i]==0);
                        units[i]=id;
                    }
                    ++slices;
                };
                if(t==15) {
                    // Early arrival replaces only the upper X and W.
                    for(unsigned bit=0;bit<2;++bit) {
                        deposit(90112u+bit*12288,12288,2);
                        deposit(57344u+bit*16384,16384,4);
                    }
                    for(unsigned i=0;i<28;++i) assert(bool(units[i])==(i>=14));
                    for(unsigned bit=0;bit<2;++bit) {
                        deposit(bit*12288,12288,1);
                        deposit(24576u+bit*16384,16384,3);
                    }
                } else {
                    for(unsigned rank=0;rank<4;++rank)
                        deposit((rank>>1u)*90112u+(rank&1u)*12288u,12288,1+(rank>>1u));
                    if(tx.w) deposit(24576u,65536u,5);
                }
                if(tx.w) for(unsigned p=0;p<2;++p)
                    w[slot][p]=1u+((k+p)*16u+q)*32768u;
                for(unsigned p=0;p<2;++p)
                    assert(w[slot][p]==1u+(k+p)*524288u+16u*q*2048u);
                for(unsigned i=0;i<28;++i) {
                    unsigned want=i<6?1:i>=22?2:t==15?(i<14?3:4):tx.w?5:0;
                    assert(units[i]==want);
                }
                for(unsigned wg=0;wg<3;++wg) {
                    bool upper=!(t==1||(t==15&&wg==1));
                    int ax=int(wg*512u)+(upper?5632:0),bw=1536+(upper?2048:0);
                    for(unsigned i=0;i<8;++i) {
                        if(i) {
                            ax+=i==4?(upper?-5632:5632)-258:i%2?2:254;
                            bw+=i==4?(upper?-2048:2048)-1536:512;
                        }
                        unsigned panel=unsigned(upper)^(i/4u);
                        unsigned j=i%4u;
                        assert(unsigned(ax)==panel*5632+wg*512+(j/2)*256+2*(j%2));
                        assert(unsigned(bw)==1536+panel*2048+j*512);
                        assert(ax>=0 && bw>=1536 && ax<7168 && bw+512<=5632);
                        ++reads;
                    }
                }
                if(t==15) {
                    // WG2 retires these last two sectors before W5.
                    unsigned addr=90112+2*8192;
                    assert(addr+8192==114688 && addr>=24576+65536);
                    for(unsigned off=0;off<8192;off+=16)
                        assert(units[(addr+off)/4096]==2);
                }
                ++stages;
            }
            assert(covered==~0u);
        }
    }
    std::printf("Contiguous W4, %u stages, %u requests, %u descriptor pairs OK\n",stages,slices,reads);
}

// The regular fourth layer doubles both received panels. All split
// arrivals act on the same logical portions as the paired W variant.
static void both_projection_tiles() {
    unsigned reads=0,stages=0,slices=0,rows=0,pairs=0;
    for(unsigned s=0;s<2;++s) {
        unsigned xs[4]{},ws[4]{};
        for(unsigned r=0;r<16;++r) {
            unsigned row=(0xe44e4ee4u>>(2*r))&3u,col=(0x0f5aa5f0u>>(2*r))&3u;
            bool x=(row^col)==2*s+1;
            bool w=(row>>1)==s && !((row^col)&1u);
            xs[row]+=x;
            ws[col]+=w;
            assert(!(w&&x));
            if(w) assert(!((row^(2*s))&2));
        }
        for(unsigned i=0;i<4;++i) assert(xs[i]==1 && ws[i]==1);
    }
    for(unsigned r=0;r<4;++r) {
        for(unsigned v=0;v<32;++v) {
            Tile a={r&1u,0u,0u,0u,!v,v!=0,false,true};
            for(unsigned t=0;t<16;++t) {
                unsigned k=transfer<true>(a,v,t).panel^30u;
                unsigned start=(r>>1)*(32u+ClosingRing::pitch)+(v&1u)*ClosingRing::pitch+k;
                unsigned y=12u*(r&1u);
                assert(start+1<128);
                for(unsigned panel=0;panel<2;++panel) for(unsigned j=0;j<12;++j) {
                    unsigned src=49152u*(start+panel)+2048u*(y+j);
                    assert(src==y3_regular_base(r,v)+act_offset_tile(k+panel,r&1)+2048u*j);
                    ++rows;
                }
            }
        }
    }
    for(unsigned q=0;q<16;++q) {
        unsigned w[2][2]{};
        for(unsigned v=0;v<32;++v) {
            Tile tile={0u,q,0u,0u,!v,v!=0,false,true};
            unsigned covered=0;
            for(unsigned t=0;t<16;++t) {
                unsigned slot=t&1u;
                auto tx=transfer<true>(tile,v,t);
                unsigned k=tx.panel^30u;
                assert(!(k&1u) && k<32 && tx.x);
                covered|=3u<<k;
                unsigned units[28]{};
                auto deposit=[&](unsigned off,unsigned bytes,unsigned id){
                    assert(!(off%4096) && !(bytes%4096) && off+bytes<=114688);
                    for(unsigned i=off/4096;i<(off+bytes)/4096;++i) {
                        assert(units[i]==0);
                        units[i]=id;
                    }
                    ++slices;
                };
                if(t==15) {
                    // Early arrival replaces only the upper X and W.
                    for(unsigned bit=0;bit<2;++bit) {
                        deposit(24576u+bit*12288,12288,2);
                        deposit(81920u+bit*16384,16384,4);
                    }
                    for(unsigned i=0;i<28;++i) assert(bool(units[i])==((i>=6 && i<12) || i>=20));
                    for(unsigned bit=0;bit<2;++bit) {
                        deposit(bit*12288,12288,1);
                        deposit(49152u+bit*16384,16384,3);
                    }
                } else {
                    if(t==1 && v) {
                        for(unsigned f : {1u,0u,2u,3u})
                            deposit(f*12288,12288,1+(f>>1u));
                    } else {
                        deposit(0,49152,6);
                        ++pairs;
                    }
                    if(tx.w) deposit(49152u,65536u,5);
                }
                if(tx.w) for(unsigned p=0;p<2;++p)
                    w[slot][p]=1u+((k+p)*16u+q)*32768u;
                for(unsigned p=0;p<2;++p)
                    assert(w[slot][p]==1u+(k+p)*524288u+16u*q*2048u);
                for(unsigned i=0;i<28;++i) {
                    unsigned want=i<12 ? (t==15 || (t==1 && v) ? 1+i/6 : 6) : t==15?(i<20?3:4):tx.w?5:0;
                    assert(units[i]==want);
                }
                for(unsigned wg=0;wg<3;++wg) {
                    bool upper=!(t==1||(t==15&&wg==1));
                    int ax=int(wg*512u)+(upper?1536:0),bw=3072+(upper?2048:0);
                    for(unsigned i=0;i<8;++i) {
                        if(i) {
                            ax+=i==4?(upper?-1536:1536)-258:i%2?2:254;
                            bw+=i==4?(upper?-2048:2048)-1536:512;
                        }
                        unsigned panel=unsigned(upper)^(i/4u);
                        unsigned j=i%4u;
                        assert(unsigned(ax)==panel*1536+wg*512+(j/2)*256+2*(j%2));
                        assert(unsigned(bw)==3072+panel*2048+j*512);
                        assert(ax>=0 && bw>=3072 && ax<3072 && bw+512<=7168);
                        ++reads;
                    }
                }
                if(t==15) {
                    // WG2 retires these last two sectors before W5.
                    unsigned addr=24576+2*8192;
                    assert(addr+8192==49152 && addr>=24576);
                    for(unsigned off=0;off<8192;off+=16)
                        assert(units[(addr+off)/4096]==2);
                }
                ++stages;
            }
            assert(covered==~0u);
        }
    }

    std::printf("Both projection tiles, %u stages, %u regions, %u joined, %u descriptor pairs, %u X rows OK\n",
                stages,slices,pairs,reads,rows);
}

// Seven pages for eighty fixed K256 locations in the regular Y3 ring.
// Include the exact ownership table and test both polarities on all pages.
static void seven_pages() {
    static_assert(kY3Overlap==12u && ClosingRing::pitch==8);
    constexpr unsigned off[2][12]={
        {4,13,20,34,44,53,130,140,149,164,173,180},
        {2,12,21,36,45,52,132,141,148,162,172,181}
    };
    unsigned writes=0,loads=0,overlap=0;
    for(unsigned pattern=0;pattern<128;++pattern) {
        unsigned origin[80]{};
        unsigned tag[10*512]{};
        for(unsigned i=0;i<80;++i) {
            unsigned k=4u*(i%20u)+i/20u,page=3u+k/12u;
            unsigned h=(pattern>>(page-3u))&1u;
            unsigned q=page*512u+off[h][k%12u];
            origin[i]=q;
            for(unsigned g=0;g<4;++g) for(unsigned wg=0;wg<3;++wg) {
                unsigned first=wg==0?0:wg==1?6:67;
                unsigned pos=q+first+(g/2u)*256u+(g%2u)*(wg==1?58:3);
                assert(pos/512==page && page>=3 && page<10 && !tag[pos]);
                assert(unsigned(__builtin_parity(pos&0xabu))==h);
                tag[pos]=1+i*12+6*(g>>1)+2*wg+(g&1);
                ++writes;
            }
        }
        for(unsigned r=0;r<4;++r) for(unsigned v=0;v<2;++v) {
            for(unsigned k=0;k<16;++k) {
                unsigned i=ClosingBands::index(r,v,k);
                assert(i<80);
                if(v&&k<12) {
                    assert(i==ClosingBands::index(r,0,k+4));
                    ++overlap;
                }
                for(unsigned slice=0;slice<4;++slice) {
                    unsigned s=origin[i]+(slice>>1)*256u+(slice&1u)*64u;
                    for(unsigned t=0;t<3;++t) {
                        assert(tag[s+t*3]==1+i*12+slice*3+t);
                        ++loads;
                    }
                }
            }
        }
    }
    std::printf("Seven pages, %u sectors, %u reads, %u shared positions OK\n",writes,loads,overlap);
}

// Four pitches form an exact placement of ten tiles in one half page.
// Replay the sector table in reader order and the three writer orders.
static void tight_projection() {
    unsigned reads=0,stores=0,holes=0,wrong=0,correct=0;
    for(unsigned pattern=0;pattern<16;++pattern) {
        unsigned tag[7*512]{};
        unsigned readers[80][4];
        for(unsigned i=0;i<80;++i) {
            unsigned page=3+i/20, base=512*page+256*((i/10)&1);
            unsigned near=(pattern>>(page-3))&1u;
            constexpr unsigned pitch[4] = {6,7,20,25};
            constexpr unsigned slot[4][10] = {
                {4,47,68,71,78,118,134,167,174,237},
                {19,30,94,97,136,149,169,190,209,224},
                {3,9,14,20,67,93,193,200,207,214},
                {0,13,64,73,102,120,139,160,194,203}
            };
            unsigned pos[12];
            for(unsigned b=0;b<4;++b) {
                unsigned q=slot[b][i%10];
                assert(q+2*pitch[b]<256);
                readers[i][b]=base+(near?255-q-2*pitch[b]:q);
                for(unsigned t=0;t<3;++t)
                    pos[3*b+t]=(readers[i][b]+pitch[b]*t)*4096;
            }
            for(unsigned w=0;w<3;++w) {
                unsigned addresses[]={pos[2*w],pos[2*w+1],pos[2*w+6],pos[2*w+7]};
                for(unsigned g=0;g<4;++g) {
                    unsigned sec=addresses[g]/4096;
                    assert(sec/256==base/256 && sec<3584 && sec>=1536 && !tag[sec]);
                    assert(unsigned(__builtin_parity(sec&0xabu))==near);
                    for(unsigned lane=0;lane<128;++lane) for(unsigned j=0;j<2;++j) {
                        unsigned row=(lane>>5)*16+((lane>>2)&7u);
                        unsigned byte=wire::xvec<64>(row,lane&3u)+j*512;
                        assert(byte+16<=4096);
                        ++stores;
                    }
                    tag[sec]=1+i*12+6*(g>>1)+2*w+(g&1);
                }
            }
        }
        for(unsigned page=3;page<7;++page) {
            for(unsigned h=0;h<2;++h) {
                unsigned used=0;
                for(unsigned k=0;k<256;++k)
                    used+=tag[page*512+h*256+k]!=0;
                assert(used==120);
                holes+=128-used;
            }
        }
        for(unsigned r=0;r<4;++r) for(unsigned v=0;v<2;++v)
            for(unsigned k=0;k<16;++k) for(unsigned slice=0;slice<4;++slice) {
                unsigned i=ClosingBands::index(r,v,k);
                unsigned stride=slice==0?6:slice==1?7:slice==2?20:25;
                for(unsigned t=0;t<3;++t) {
                    const unsigned q=readers[i][slice];
                    unsigned sec=q+t*stride;
                    // Replay both coordinate lists of the four-dimensional
                    // TMA, including both rows and both ends of each row.
                    for(unsigned y=0;y<2;y++) for(unsigned x:{0u,255u}) {
                        const unsigned dim[]={256,2,7*512,3};
                        const unsigned step[]={8,2048,4096,4096*stride};
                        const unsigned prior[]={x,q+y,0,t}, fixed[]={x,y,q,t};
                        unsigned addr=0, oob=0;
                        for(unsigned u=0;u<4;u++) {
                            oob+=prior[u]>=dim[u];
                            assert(fixed[u]<dim[u]);
                            addr+=step[u]*fixed[u];
                        }
                        assert(oob==1 && q+y>=2);
                        ++wrong;
                        assert(addr==4096u*sec+2048u*y+8u*x && addr+8<=7u*2097152u);
                        ++correct;
                    }
                    assert(tag[sec]==1+i*12+slice*3+t);
                    ++reads;
                }
            }
    }
    assert(wrong==98304u && correct==wrong);
    std::printf("Four-page projection, %u vectors, %u sectors read and %u free OK\n",stores,reads,holes);
    std::printf("Projection TMA boundaries, old coordinates out of bounds %u, corrected %u OK\n",wrong,correct);
}

int main() { tight_projection(); seven_pages(); both_projection_tiles(); contiguous_weights(); projection_pairs(); closing_columns(); dense_fill<96>(); dense_fill<128>(); head_orders(); pages(); intervals(); credits(); page_pair(); sums(false); sums(true); sums(false,0); sums(true,0); }
