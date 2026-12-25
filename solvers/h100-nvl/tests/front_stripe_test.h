// Test the panel mapping, fallback masks and the previous 2D split.
// With TPOW_STRIPE_VMM the source of StripeAllocation is inserted below.
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>
using tpow_schedule::FrontStripe;

#ifdef TPOW_STRIPE_VMM
using CUdeviceptr = uintptr_t;
using CUmemGenericAllocationHandle = unsigned;
struct Prop {
    int type = 0, flags = 0;
    struct { int type = 0, id = 0; } location;
};
using CUmemAllocationProp = Prop;
using CUmemAccessDesc = Prop;
enum { CUDA_SUCCESS, CU_MEM_ALLOCATION_TYPE_PINNED, CU_MEM_LOCATION_TYPE_DEVICE,
       CU_MEM_ACCESS_FLAGS_PROT_READWRITE };
static constexpr CUdeviceptr base = 1u << 28;
static unsigned call, fault, num;
using OpeningLayout = tpow_schedule::SharedPairPlanes;
constexpr unsigned initial = OpeningLayout::candidates, keep = OpeningLayout::pages;
static bool reserved, have[initial+1], live[initial+1];
static unsigned mapping[initial];
static bool fail() { return ++call == fault; }
static int cuMemAddressReserve(CUdeviceptr* va, size_t bytes, size_t page, unsigned, unsigned) {
    assert(!reserved && page == (2u<<20) && bytes == page*initial);
    if (fail()) return 1;
    reserved = true;
    *va = base;
    return CUDA_SUCCESS;
}
static int cuMemCreate(unsigned* v, size_t bytes, Prop* p, unsigned) {
    assert(reserved && bytes == (2u<<20) && p->type == CU_MEM_ALLOCATION_TYPE_PINNED);
    if (fail()) return 1;
    assert(num < initial);
    *v = ++num;
    assert(!have[num]);
    have[num] = true;
    return CUDA_SUCCESS;
}
static unsigned slot(CUdeviceptr va, size_t bytes) {
    assert(reserved && bytes == (2u<<20) && va >= base && (va-base) % bytes == 0);
    const auto i = (va-base) / bytes;
    assert(i < initial);
    return unsigned(i);
}
static int cuMemMap(CUdeviceptr va, size_t bytes, size_t off, unsigned h, unsigned) {
    const unsigned i = slot(va, bytes);
    assert(!off && !mapping[i] && h >= 1 && h <= initial && have[h] && !live[h]);
    if (fail()) return 1;
    mapping[i] = h;
    live[h] = true;
    return CUDA_SUCCESS;
}
static int cuMemSetAccess(CUdeviceptr va, size_t n, Prop* p, int c) {
    assert(reserved && va == base && c == 1 && p->flags == CU_MEM_ACCESS_FLAGS_PROT_READWRITE);
    assert(n == (initial<<21) || n == (keep<<21));
    for (unsigned i = 0; i < n/(2u<<20); ++i) assert(mapping[i] && live[mapping[i]]);
    if (fail()) return 1;
    return CUDA_SUCCESS;
}
static int cuMemUnmap(CUdeviceptr va, size_t bytes) {
    const unsigned i = slot(va, bytes);
    assert(mapping[i] && live[mapping[i]]);
    if (fail()) return 1;
    live[mapping[i]] = false;
    mapping[i] = 0;
    return CUDA_SUCCESS;
}
static int cuMemRelease(unsigned h) {
    assert(h >= 1 && h <= initial && have[h]);
    have[h] = false;
    return CUDA_SUCCESS;
}
static int cuMemAddressFree(CUdeviceptr va, size_t bytes) {
    assert(va == base && bytes == (initial<<21) && reserved);
    for (auto v : mapping) assert(!v);
    reserved = false;
    return CUDA_SUCCESS;
}
// INSERT_VMM
static void lifecycle(unsigned stop) {
    unsigned char home[initial];
    for (unsigned i = 0; i < initial; ++i) home[i] = i%2;
    unsigned order[keep];
    OpeningLayout::group(home,order);
    call = num = 0;
    fault = stop;
    bool success;
    {
        StripeAllocation m;
        success = m.prepare() && m.clear() && m.map(order,keep);
        if (success) m.va = 0;
    }
    assert(success == (stop == 0));
    for (auto b : have) assert(!b);
    if (success) {
        for (unsigned i = 0; i < keep; ++i) {
            assert(mapping[i] == 1u+order[i]);
            assert(!cuMemUnmap(base + (i<<21),2u<<20));
        }
        cuMemAddressFree(base,initial<<21);
    }
    assert(!reserved);
    for (auto b : live) assert(!b);
}
#endif

// Independently reconstruct the eight scatter destinations for a
// 32 KiB request of the five-dimensional control. The coordinate
// change must preserve the address and copy size for every phase.
static unsigned prmt_bytes(unsigned a, unsigned b, unsigned pattern) {
    unsigned out=0;
    for (unsigned j=0;j<4;++j) {
        const unsigned k=(pattern>>(4*j))&7u;
        out |= (((k<4?a:b)>>(8u*(k&3u)))&255u)<<(8u*j);
    }
    return out;
}

static void quad_replay() {
    using P=tpow_schedule::OpeningPhase;
    // The full sector order in the 4D box is {w,v,a} from LSB
    // to MSB. Check the original two long-row microtiles against
    // the scatter address and the lane within a 32 KiB panel.
    uint64_t vectors=0;
    for(unsigned order:{0u,0xa53cu,65535u}) {
        unsigned key=P::quad_key(order);
        bool seen[8192]{};
        for(unsigned i=0;i<8192;++i) {
            unsigned half=i>>12,p=(i>>7u)&31u,c=(i>>3u)&15u;
            unsigned a=(i>>2)&1u;
            unsigned bit=((order>>(p/2))^__builtin_parity(c)^half)&1u;
            unsigned sector=(c%2)*2+bit
                 + ((c&2u)+a)*4u
                 + (((c&4u)>>1u)+(i&1u))*16u
                 + (4*p+((c&8u)>>2u)+((i>>1u)&1u))*64u;
            assert(sector<8192 && !seen[sector]);
            seen[sector]=true;
            unsigned y=P::quad_line(p,c,half,key)+8*a;
            unsigned w=((c&4u)>>1u)+(i&1u), v=(4*p+((c&8u)>>2u))+((i>>1u)&1u);
            assert(y+1u<32u && w<4u && v<128u);
            for(unsigned r=0;r<2;++r) for(unsigned x=0;x<256;x+=2) {
                unsigned get=2048*(y+r)+65536*w+262144*v+8*x;
                unsigned shared=16384*a+8192*(v&1u)+4096*(w&1u)+2048*r+8*x;
                assert(get==sector*4096u+2048*r+8*x);
                assert(shared==4096u*(i&7u)+2048*r+8*x);
                ++vectors;
            }
        }
        for(bool hit:seen) assert(hit);
    }
    // X1 changes the sector in steps of three and Y1 in steps
    // of four. Reinterpret the same 4096 bytes as 2 x 256 u64.
    for(unsigned j=0;j<4096;++j) {
        unsigned old=128*(j/128)+j%128;
        unsigned now=2048*(j/2048)+8*((j/8)%256)+j%8;
        assert(old==now);
    }
    for(unsigned pos=0;pos<128;++pos) {
        unsigned v[4]{};
        v[pos/32]=1u<<(pos%32);
        unsigned lo=prmt_bytes(v[0],v[1],0x3270), hi=prmt_bytes(v[2],v[3],0x3270);
        unsigned q=(v[0]>>24) | ((v[1]>>24)<<8) | ((v[2]>>24)<<16) | ((v[3]>>24)<<24);
        assert(prmt_bytes(lo,hi,0x5713)==q);
    }
    std::printf("Split Z verified %llu vectors, both row widths and all 128 PRMT input bits\n",
                (unsigned long long)vectors);
}

// A 32 KiB panel has two boxes. Reconstruct the issue sequence for
// alternating panels independently of the scatter address calculation.
static void issue_half_order() {
    using tpow_schedule::OpeningPhase;
    unsigned long long vectors=0;
    for (unsigned fixed: {0u,1u}) for (unsigned order: {0u,0xffffu,0xa55au,0x6996u}) {
        std::vector<unsigned> occupied(8192u,0u);
        for(unsigned p=0;p<32;++p) for(unsigned c=0;c<16;++c)
            for(unsigned role=0;role<2;++role) {
                unsigned char filled[2048]{};
                unsigned first=2;
                for(unsigned j=0;j<2;++j) {
                    const unsigned half=j^(p&1u);
                    const unsigned y=OpeningPhase::y(p,c,role,OpeningPhase::pack(order));
                    const unsigned z=c&2u, w=(c&4u)>>1;
                    const unsigned v=4*p+((c&8u)>>2)+half;
                    assert(v<128 && y+32<=128 && z+2<=4 && w+2<=4);
                    if(!j) first=half;
                    else assert(first!=half && (first^p)%2u==0);
                    for(unsigned k=0;k<1024;++k) {
                        unsigned dest = fixed ? j : half;
                        unsigned i=(role<<20)|(p<<15)|(c<<11)|(dest<<10)|k;
                        unsigned bit=((order>>(p/2))^unsigned(__builtin_popcount(c))^role)&1u;
                        unsigned sector=bit|((c&1u)<<1)|((i>>6u)&4u)|((c&2u)<<2)
                           |((i>>5u)&16u)|((c&4u)<<3)|((((i>>10u)^(fixed?p:0u))&1u)<<6)|((c&8u)<<4)|(p<<8);
                        unsigned src=128u*y+16384u*(z+((k>>8)&1u))
                            +65536u*(w+(k>>9))+262144u*v+(k%256u)*16u;
                        assert(src==sector*4096u+(i%256u)*16u && sector<8192u);
                        ++occupied[sector];
                        unsigned index=dest*1024u+k;
                        assert(index==i%2048u && !filled[index]++);
                        ++vectors;
                    }
                }
            }
        for(unsigned n:occupied) assert(n==256u);
    }
    std::printf("Alternating half order checked %llu vectors in both destinations\n",vectors);
}

static void phase_replay() {
    issue_half_order();
    using tpow_schedule::OpeningPhase;
    unsigned long long tested = 0;
    for (unsigned order = 0; order < 65536; ++order) {
        const unsigned key = OpeningPhase::pack(order);
        for (unsigned p = 0; p < 32; ++p) {
            for (unsigned c = 0; c < 16; ++c) {
                unsigned lo = 0;
                for (unsigned half = 0; half < 2; ++half) {
                    const unsigned bit = ((order >> (p/2)) ^ (0x6996u >> c) ^ half) & 1u;
                    const unsigned y = OpeningPhase::y(p,c,half,key);
                    if (half == 0) lo = y;
                    else assert((lo ^ y) == 32u);
                    assert(y == (c%2)*64u + 32u*bit);
                    assert(y+32u <= 128u);
                    const unsigned z=OpeningPhase::quad_line(p,c,half,OpeningPhase::quad_key(order));
                    assert(z==2u*bit+4u*(c%2)+8u*(c&2u));
                    ++tested;
                }
            }
        }
    }
    assert(tested == 67108864ull);
    for (unsigned m = 0; m < 2; ++m) {
        const unsigned order = m*65535u;
        const unsigned key = OpeningPhase::pack(order);
        bool seen[8192]{};
        for (unsigned i = 0; i < 8192; ++i) {
            const unsigned h = i >> 12, p = (i >> 7)&31u, c = (i >> 3)&15u;
            const unsigned bit = ((order >> (p/2)) ^ (0x6996u >> c) ^ h) & 1u;
            const unsigned put = (c%2)*2+bit
                 + ((c&2u)+(i&1u))*4
                 + (((c&4u)>>1u)+((i>>1)&1u))*16
                 + (4*p+((c&8u)>>2u)+((i>>2)&1u))*64;
            const unsigned y = OpeningPhase::y(p,c,h,key);
            const unsigned z = c&2u, w = (c&4u)>>1u, v = 4*p+((c&8u)>>2u);
            const size_t addr = 128u*y + 16384u*(z+(i%2u))
                + 65536u*(w+(i/2u)%2u) + 262144u*(v+(i/4u)%2u);
            // The first four sectors use tail, the second four use tail + 4.
            // Their shared offsets must also be exactly consecutive.
            const unsigned a = (i >> 2u) & 1u;
            const unsigned u = OpeningPhase::tail(p,c) + a*4u;
            assert(u + 2u <= 512u && u == w + (v + a)*4u);
            const size_t addr4 = 128u*y + 16384u*(z+(i%2u))
                + 65536u*(u+(i/2u)%2u);
            assert(addr4 == addr);
            assert(16384u*a + 4096u*(i&3u) == 4096u*(i&7u));
            assert(addr == 4096u*put && put < 8192 && !seen[put]);
            seen[put] = true;
        }
    }
    std::puts("67108864 phase coordinates and 16384 packed 4D/5D sectors OK");
}

// The last four pairs use the same fixed columns and alternate the
// order of panel pairs. Each 16 KiB request must leave both X areas intact.
static void replay_fixed_side() {
    using namespace tpow_schedule;
    using O = OpeningPhase;
    unsigned copies = 0, kept = 0, sectors = 0;
    for (unsigned order : {0u, 65535u, 0x4dc3u, 0xe7d2u})
        for (unsigned c : {14u, 15u})
            for (unsigned mode : {1u, 2u}) {
                const unsigned key = O::pack(order);
                int shared[2][28];
                for (auto& s : shared)
                    for (int& v : s) v = -1;
                for (unsigned it = 0; it < 9u; ++it) {
                    const Tile tile{it & 1u,c,0,0,!it,it != 0,false,true};
                    for (unsigned t = 0; t < 16; ++t) {
                        auto tx = transfer<false>(tile,it,t);
                        auto& stage = shared[t&1u];
                        const unsigned p = tx.panel;
                        assert(!(p&1u) && p<32);
                        if (tx.w) {
                            for (unsigned phase=0; phase<4; ++phase) {
                                unsigned written = 0;
                                for (unsigned j = 0; j < 4; ++j) {
                                    const unsigned q = (j+(phase&(mode == 1 ? 2u : 3u)))&3u;
                                    const unsigned d = kXBytes + O::side_offset(q);
                                    const unsigned u = (p<<4u) + 10u + O::side_block(q);
                                    const unsigned y = O::y(p,c,1u,key);
                                    assert(u+2<=512 && d+16384<=kStageBytes);
                                    assert(d%4096==0 && y%32==0);
                                    for (unsigned w=0; w<4; ++w) {
                                        const unsigned slot = d/4096u + w;
                                        assert(slot%14u >= 6u && !(written&(1u<<slot)));
                                        written |= 1u<<slot;
                                        const unsigned a = p + slot/14u, b = slot%14u-6u;
                                        const unsigned bit = ((order>>(a/2))^__builtin_parity(c)^1u)&1u;
                                        const unsigned put = (c%2)*2+bit
                                            + ((c&2u)+(b&1u))*4
                                            + (((c&4u)>>1u)+((b>>1)&1u))*16
                                            + (4*a+((c&8u)>>2u)+(b>>2u))*64;
                                        const unsigned get = y/32u + 4*(2+w%2u) + 16*(u+w/2);
                                        assert(put==get && get<8192);
                                        stage[slot] = int(a*8u + b);
                                        ++sectors;
                                    }
                                    ++copies;
                                }
                                assert(written==((255u<<6) | (255u<<20)));
                            }
                        } else ++kept;
                        for (unsigned i=0; i<28; ++i)
                            assert(stage[i] == (i%14<6 ? -1 : int((p+i/14)*8+i%14-6)));
                    }
                }
            }
    std::printf("Side quarter replay OK, %u requests, %u sectors, %u retained pairs\n",
                copies,sectors,kept);
}

// Try every population of zeros and ones and all circular shifts.
// The selection must finish even with exactly 128 bits in the majority.
static void replay_planes() {
    using tpow_schedule::PanelPlanes;
    constexpr unsigned count = PanelPlanes::candidates;
    static_assert(count == 255 && PanelPlanes::pages == 128);
    unsigned char order[count];
    unsigned take[128];
    for (unsigned ones = 0; ones <= count; ++ones)
        for (unsigned s = 0; s < count; ++s) {
            for (unsigned i = 0; i < count; ++i)
                order[i] = static_cast<unsigned char>(((i*31u+s)%count) < ones);
            const unsigned h = PanelPlanes::group(order,take);
            assert(h == unsigned(ones >= 128));
            for (unsigned i = 0; i < 128; ++i) {
                assert(take[i] < count && order[take[i]] == h);
                assert(i == 0 || take[i-1] < take[i]);
            }
        }
    for (unsigned bits = 0; bits < 65536; ++bits)
        for (unsigned p = 0; p < 32; ++p)
            for (unsigned c = 0; c < 16; ++c) {
                const unsigned line = PanelPlanes::line(p,c,0,bits);
                assert((line ^ 2u) == PanelPlanes::line(p,c,1,bits));
                assert((line & 1u) == (p & 1u));
                assert((line >> 2u) == c*8u);
                assert(PanelPlanes::z(p) == (p/2u)*16u);
                assert(line == PanelPlanes::line(p&1u,c,0,bits));
            }
    // Check both parities of the actual transfer schedule. The full
    // load uses the fixed row for X and the pair index for Y.
    unsigned long long visits = 0;
    for (unsigned it = 0; it < 4; ++it)
        for (unsigned r = 0; r < 4; ++r)
            for (unsigned f = 0; f < 2; ++f)
                for (unsigned c = 0; c < 16; ++c) {
                    const tpow_schedule::Tile tile{r,c,0,0,false,it!=0,false,true};
                    for (unsigned t = 0; t < 16; ++t) {
                        auto tx = tpow_schedule::transfer<false>(tile,it,t);
                        if (!tx.w || (r >> 1u) != (t & 1u)) continue;
                        const unsigned p = tx.panel + (r & 1u);
                        assert(p < 32u && !(tx.panel&1u));
                        assert(PanelPlanes::z(p) == (tx.panel<<3u));
                        assert(PanelPlanes::line(p,c,f,0x6996u) == PanelPlanes::line(r,c,f,0x6996u));
                        ++visits;
                    }
                }
    assert(visits == 3712u);
    std::puts("3712 scheduled senders with fixed within-row coordinates OK");
    std::vector<unsigned> image((256u<<20)/16u);
    for (unsigned h = 0; h < 2; ++h) {
        const unsigned bits = PanelPlanes::columns(h);
        for (unsigned i = 0; i < (32u<<20)/16u; ++i) {
            const unsigned f = i>>20, p = (i>>15)&31u, c = (i>>11)&15u;
            const unsigned row = PanelPlanes::line(p,c,f,bits);
            const unsigned z = PanelPlanes::z(p) + ((i>>7u)&15u);
            const unsigned at = (z<<16u) | (row<<7u) | (i&127u);
            assert(at < image.size() && !image[at]);
            image[at] = i+1u;
        }
        // Recover a complete panel from its origin and 2D tensor box.
        for (unsigned f = 0; f < 2; ++f)
            for (unsigned p = 0; p < 32; ++p)
                for (unsigned c = 0; c < 16; ++c) {
                    const unsigned x = PanelPlanes::line(p,c,f,bits)*256u;
                    const unsigned z = PanelPlanes::z(p);
                    assert(x+256 <= 131072 && z+16 <= 256);
                    unsigned tag = ((f*32+p)*16+c)*2048;
                    for (unsigned v = 0; v < 16; ++v) {
                        const unsigned start = (z+v)*1048576u + x*8u;
                        assert((start>>24) == (p>>1u));
                        assert((unsigned(__builtin_parity(start&0xab000u)) ^ h) == f);
                        for (unsigned j = 0; j < 128; ++j) {
                            unsigned& val = image[start/16+j];
                            ++tag;
                            assert(val == tag);
                            val = 0;
                        }
                    }
                }
    }
    std::puts("65280 page distributions, 65536 fallback phases and 4194304 panel vectors OK");
}

// The folded coordinate uses two independent groups of eight
// physical pages. Check all classifications and both phase bits.
static void replay_folded() {
    using tpow_schedule::FoldedPlanes;
    constexpr unsigned count = FoldedPlanes::candidates;
    static_assert(count == 23 && FoldedPlanes::pages == 16);
    unsigned char order[count];
    unsigned take[16];
    for (unsigned m = 0; m < (1u<<count); ++m) {
        for (unsigned i = 0; i < count; ++i) order[i] = (m>>i)&1u;
        const unsigned homes = FoldedPlanes::group(order,take);
        unsigned seen = 0;
        for (unsigned i = 0; i < 16; ++i) {
            assert(take[i] < count && !(seen & (1u<<take[i])));
            seen |= 1u<<take[i];
            assert(order[take[i]] == ((homes >> (i/8)) & 1u));
        }
    }
    for (unsigned bits = 0; bits < 65536; ++bits)
        for (unsigned p = 0; p < 32; ++p)
            for (unsigned c = 0; c < 16; ++c) {
                const unsigned line = FoldedPlanes::line(p&~1u,p,c,0,bits);
                assert((line ^ 2u) == FoldedPlanes::line(p&~1u,p,c,1,bits));
                assert((line & 1u) == (p & 1u));
                assert((line >> 5u) == p/2);
                assert((((line>>2u)^(p>>2u))&7u) == c%8u);
                assert(((line>>1u)&1u) == ((bits>>c)&1u));
                assert(FoldedPlanes::z(c) == (c/8u)*16u);
            }
    std::vector<unsigned> image((32u<<20)/16u);
    for (unsigned h = 0; h < 4; ++h) {
        const unsigned bits = FoldedPlanes::columns(h);
        for (unsigned i = 0; i < image.size(); ++i) {
            const unsigned f = i>>20, p = (i>>15)&31u, c = (i>>11)&15u;
            const unsigned row = FoldedPlanes::line(p&~1u,p,c,f,bits);
            const unsigned z = FoldedPlanes::z(c) + ((i>>7u)&15u);
            const unsigned at = (z<<16u) | (row<<7u) | (i&127u);
            assert(at < image.size() && !image[at]);
            image[at] = i+1u;
        }
        // Two cold visits, so every panel is returned in each
        // direction. The second visit clears the vector marks.
        for (unsigned it = 0; it < 2; ++it)
            for (unsigned role = 0; role < 2; ++role)
                for (unsigned c = 0; c < 16; ++c)
                    for (unsigned t = 0; t < 16; ++t) {
                        unsigned z = FoldedPlanes::z(c);
                        const tpow_schedule::Tile tile{0,c,0,0,false,false,false,true};
                        const auto tx = tpow_schedule::transfer<false>(tile,it,t);
                        assert(tx.w && (tx.panel&1u)==0);
                        for (unsigned member = 0; member < 2; ++member) {
                            const unsigned r = member + (t%2u)*2u;
                            const unsigned x = FoldedPlanes::line(tx.panel,r,c,role,bits)*256u;
                            assert(x+256 <= 131072 && z+16 <= 32);
                            unsigned tag = ((role*32+tx.panel+member)*16+c)*2048;
                            for (unsigned v = 0; v < 16; ++v) {
                                const unsigned start = (z+v)*1048576u + x*8u;
                                const unsigned near = unsigned(__builtin_parity(start&0xab000u))
                                                    ^ ((h>>(start>>24u)) & 1u);
                                assert(near == role);
                                for (unsigned j = 0; j < 128; ++j) {
                                    unsigned& val = image[start/16+j];
                                    ++tag;
                                    assert(val == tag);
                                    if (it) val = 0;
                                }
                            }
                        }
                    }
        for (auto v : image) assert(!v);
    }
    std::puts("8388608 fold selections, 65536 fallback phases and 16777216 W1 and W2 reads OK");
}

static void replay_layer_maps() {
    using tpow_schedule::SharedPairPlanes;
    unsigned char order[47];
    unsigned take[32];
    unsigned long long state = 0xafe765310988bc9eull;
    for (unsigned test = 0; test < 48u*47u + 16384u; ++test) {
        state = state*6364136223846793005ull + 1;
        for (unsigned i = 0; i < 47; ++i)
            order[i] = test < 48u*47u ? unsigned((13*i+test%47u)%47u < test/47u)
                                       : unsigned((state>>(i+17u))&1u);
        const unsigned homes = SharedPairPlanes::group(order,take);
        unsigned long long seen = 0;
        for (unsigned i = 0; i < 32; ++i) {
            assert(take[i] < 47 && !(seen & (1ull<<take[i])));
            seen |= 1ull<<take[i];
            assert(order[take[i]] == ((homes >> ((i/8u)%2u)) & 1u));
        }
    }

    constexpr unsigned map_size = 1u << 21u;
    std::vector<unsigned> image(2*map_size);
    for (unsigned h = 0; h < 4; ++h) {
        const unsigned bits = SharedPairPlanes::columns(h);
        for (unsigned i = 0; i < map_size; ++i) {
            const unsigned f = i>>20, p = (i>>15)&31u, c = (i>>11)&15u;
            const unsigned row = SharedPairPlanes::line(p&~1u,p,c,f,bits);
            const unsigned z = SharedPairPlanes::z(c) + ((i>>7u)&15u);
            const unsigned at = (z<<16u) | (row<<7u) | (i&127u);
            assert(at < map_size && !image[at] && !image[at+map_size]);
            image[at] = i+1u;
            image[at+map_size] = ((3u-f)<<20) + (i & 0xfffffu)+1u;
        }
        for (unsigned layer = 0; layer < 4; ++layer)
            for (unsigned it = 0; it < 2; ++it)
                for (unsigned c = 0; c < 16; ++c)
                    for (unsigned t = 0; t < 16; ++t) {
                        const tpow_schedule::Tile tile{0,c,0,0,false,false,false,true};
                        auto tx = layer == 3 ? tpow_schedule::transfer<true>(tile,it,t)
                                             : tpow_schedule::transfer<false>(tile,it,t);
                        if (layer==3) tx.panel ^= 30u;
                        assert(tx.w && (tx.panel&1u)==0);
                        const unsigned home = (layer==1 || layer==2);
                        const unsigned z = SharedPairPlanes::z(c);
                        for (unsigned m = 0; m < 2; ++m) {
                            const unsigned x = SharedPairPlanes::line(tx.panel,m,c,home,bits)*256u;
                            const unsigned p = 2u*(t^(it*14u)^(layer==3?15u:0u))+m;
                            assert(x+256 <= 131072 && z+16 <= 32);
                            unsigned tag = ((layer*32+p)*16+c)*2048;
                            for (unsigned v = 0; v < 16; ++v) {
                                const unsigned start = (layer/2)*(32u<<20)+(z+v)*1048576u+x*8u;
                                const unsigned near = unsigned(__builtin_parity(start&0xab000u))
                                                    ^ ((h>>((start>>24u)&1u))&1u);
                                assert(near == home);
                                for (unsigned j = 0; j < 128; ++j) {
                                    unsigned& val = image[start/16+j];
                                    ++tag;
                                    assert(tag == val);
                                    if (it) val = 0;
                                }
                            }
                        }
                    }
        for (auto v : image) assert(!v);
    }
    std::puts("18640 joint selections and 33554432 W1 through W4 panel reads OK");
}

// The same sender may issue one or both consecutive portions. Reconstruct the
// unmodified linear weight matrix, independently of the order of completion.
static void closing_requests() {
    unsigned reads = 0;
    for (unsigned count : {1u,2u})
        for (unsigned rev=0;rev<count;++rev)
            for (unsigned layer=3;layer<=4;++layer)
                for (unsigned k=0;k<32;++k) for (unsigned col=0;col<16;++col) {
                    const unsigned block = (layer-3)*512+k*16+col;
                    const unsigned rows = 16/count;
                    unsigned shared[2048]{}, bytes=0;
                    for (unsigned i=0;i<count;++i) {
                        const unsigned h = rev^i;
                        const unsigned y = block*16+h*rows;
                        assert(y+rows <= 16384);
                        for (unsigned j=0;j<rows*128;++j) {
                            const unsigned dst = h*rows*128+j;
                            assert(dst<2048 && !shared[dst]);
                            shared[dst] = y*128+j+1;
                            ++reads;
                        }
                        bytes += rows*2048;
                    }
                    assert(bytes==32768);
                    const unsigned start = ((layer-3)*4096*4096 + (k*4096+col*256)*128)/16;
                    for (unsigned j=0;j<2048;++j) assert(shared[j]==start+j+1);
                }
    assert(reads==6291456);
    std::printf("W3/W4 closing multicast and unicast, %u vectors OK\n",reads);
}

static void slab_replay() {
    using Plane=tpow_schedule::ClosingSlab;
    constexpr unsigned count=1u<<21;
    static_assert(Plane::pages*Plane::page==16u*count);
    unsigned bits[4]={Plane::columns(0),Plane::columns(1),0,0x293fu};
    for (unsigned ones=0;ones<=31;++ones)
        for (unsigned rotation=0;rotation<31;++rotation) {
            unsigned char orientation[31]{};
            for (unsigned i=0;i<ones;++i) orientation[(13*i+rotation)%31]=1;
            unsigned pick[16]{},seen=0;
            const auto group=Plane::group(orientation,pick);
            assert(group==unsigned(ones>=16));
            for (auto index:pick) {
                assert(index<31 && (seen>>index&1u)==0 && orientation[index]==group);
                seen|=1u<<index;
            }
        }
    // Even an arbitrary choice of the phase from the fallback slab
    // must keep every sender distinct.
    for (unsigned b=0;b<65536;++b) {
        uint64_t set[16]{};
        for (unsigned p=0;p<32;++p)
            for (unsigned c=0;c<16;++c)
                for (unsigned h=0;h<2;++h) {
                    const unsigned x=Plane::line(p&~1u,p,c,h,b);
                    const unsigned x0=Plane::line(0,0,c,0,b)<<8u;
                    const unsigned offset=(p&~1u)*(34u<<8u);
                    assert((x0^offset^((h*2u+(p&1u))<<8u))==x*256u);
                    assert(x<1024 && (x>>6)==p/2 && (x&1u)==(p&1u));
                    const uint64_t flag=uint64_t(1)<<(x&63u);
                    assert((set[x>>6]&flag)==0);
                    set[x>>6]|=flag;
                }
        for (auto x:set) assert(~x==0);
    }
    std::vector<unsigned> image(count,0);
    for (unsigned k=0;k<4;++k) {
        for (unsigned i=0;i<count;++i) {
            const unsigned v=Plane::vector(i,bits[k]);
            assert(v<count && !image[v]);
            image[v]=i+1;
        }
        // Decode TMA independently. The upper 4 bits of the sector
        // select a K pair and the lower nibble also contains c.
        for (unsigned r=0;r<1024;++r) {
            const unsigned pair=r>>6u;
            const unsigned col=pair^((r>>2)&15u);
            const unsigned layer=((r>>1)^(bits[k]>>col))&1u;
            const unsigned panel=2u*pair+(r&1u);
            const unsigned begin=((layer*32+panel)*16+col)*2048;
            const unsigned x=256u*Plane::line(2*pair,r&1u,col,layer,bits[k]);
            assert(x==r*256u && x+256u<=262144u);
            for (unsigned row=0;row<16;++row) {
                const unsigned address=row*2097152u+x*8u;
                if (k<2) assert((k^__builtin_parity(address&0xab000u))==layer);
                for (unsigned j=0;j<128;++j) {
                    unsigned& v=image[address/16+j];
                    assert(v==begin+row*128+j+1u);
                    v=0;
                }
            }
        }
    }
    std::puts("Closing 992 page assignments, 67108864 lines, 8388608 tagged vectors OK");
}

static void fixed_rows() {
    using Slot=tpow_schedule::PairedInputPage;
    constexpr unsigned count=2*4*16+4*22;
    static_assert(count==216 && 16*14>=count);
    unsigned long long vectors=0;
    for (unsigned pattern=0;pattern<4;++pattern) {
        auto bit=[&](unsigned page) {
            return pattern<2u ? pattern : ((0x2743u>>(page%14u))^pattern)&1u;
        };
        std::vector<unsigned> image(14u*512u*256u);
        auto slot=[&](unsigned id) {
            unsigned k=id<128u ? ((id&64u)+(id%16u)*4u+(id/16u)%4u)
                                : 128u+((id-128u)%22u)*4u+(id-128u)/22u;
            return Slot::start(k,bit(k/16u));
        };
        for(unsigned id=0;id<count;++id) {
            const unsigned origin=slot(id);
            assert((origin<4096)==(id<128));
            for(unsigned g=0;g<3;++g) for(unsigned m=0;m<2;++m)
                for(unsigned h=0;h<2;++h) {
                    const unsigned s=origin+Slot::row(g)+64u*m+4u*h;
                    assert(s<14u*512u && s/512u==origin/512u);
                    assert(unsigned(__builtin_parity(s&0xabu))==bit(s/512u));
                    for(unsigned vec=0;vec<256;++vec) {
                        auto& q=image[256*s+vec];
                        assert(q==0);
                        q=((id*2u+m)*6u+2u*g+h)*256u+vec+1u;
                    }
                }
        }
        // Recover the two TMA boxes from the actual step and strides.
        for(unsigned id=0;id<count;++id) for(unsigned c=0;c<4;++c) {
            const unsigned m=c>>1u, tail=c&1u;
            const unsigned z=slot(id)+64u*m+256u*tail;
            const unsigned dst=(c>>1u)*57344u+tail*16384u;
            unsigned bytes=0;
            for(unsigned w=0;w<2u-tail;++w) for(unsigned i=0;i<5;i+=4)
                for(unsigned row=0;row<2;++row) for(unsigned v=0;v<128;++v) {
                    const unsigned address=(z+i)*4096u+w*65536u+row*2048u+v*16u;
                    auto& q=image[address/16u];
                    const unsigned pos=(dst+bytes-m*57344u)/16u;
                    assert(q==(id*2u+m)*1536u+pos+1u);
                    q=0; bytes+=16; ++vectors;
                }
            assert(bytes==(tail?8192:16384));
        }
        for(unsigned v:image) assert(!v);
        for(unsigned turn=0;turn<2;++turn) for(unsigned r=0;r<4;++r)
            for(unsigned col=0;col<16;++col) {
                unsigned n=128u+22u*r+6u*(turn^1u)+col;
                assert(n<count);
                for(unsigned i=0;i<3;++i) {
                    unsigned kept=slot(n)+256u*(i>>1u);
                    unsigned store=kept*4096u+((i*128u&128u)<<9u);
                    assert(store==(slot(n)+Slot::row(i))*4096u);
                }
            }
    }
    assert(vectors==4ull*count*3072u);
    std::printf("Fixed rows: %llu vectors in %u tiles and 14 pages OK\n",vectors,count);
}

static void three_sectors() {
    using Slot=tpow_schedule::InputTriplet;
    constexpr unsigned count=216, pages=18;
    static_assert(pages*12==count);
    unsigned long long written=0, read=0;
    for (unsigned pattern=0;pattern<4;++pattern) {
        auto bit=[&](unsigned page) {
            return pattern<2u ? pattern : ((0x1374bu>>page)^pattern)&1u;
        };
        auto slot=[&](unsigned id) {
            const unsigned j=id<128u ? ((id&64u)+(id%16u)*4u+(id/16u)%4u)
                                     : 128u+((id-128u)%22u)*4u+(id-128u)/22u;
            return Slot::start(j,bit(j/12u));
        };
        std::vector<unsigned> image(pages*512u*256u);
        for(unsigned id=0;id<count;++id) {
            const unsigned q=slot(id);
            for(unsigned tid=0;tid<384;++tid) {
                unsigned row=(tid>>5u)*16u+((tid&31u)>>2u);
                unsigned group=id<128u ? (row+192u*(id%4u))/64u%3u : tid>>7u;
                for(unsigned piece=0;piece<8;++piece) {
                    const unsigned g=piece/2u, m=g/2u;
                    const unsigned base=q+Slot::row(group);
                    const unsigned s=base+m*256u+(g&1u)*Slot::split(group);
                    assert(s<pages*512u && s/512u==q/512u);
                    assert(unsigned(__builtin_parity(s&0xabu))==bit(s/512u));
                    const unsigned a=(row%64u)*64u+(tid&3u)*16u;
                    const unsigned v=(a ^ ((a>>3)&48u))/16u+(piece&1)*32u;
                    auto& target=image[256u*s+v];
                    assert(!target);
                    target=1u+((id*2u+m)*6u+group*2u+(g&1u))*256u+v;
                    ++written;
                }
            }
        }
        // Square reads one box. Middle and side read two adjacent triplets.
        for(unsigned per:{1u,2u}) for(unsigned id=0;id<count;++id) {
            if(per==2 && id<128) continue;
            const unsigned q=slot(id);
            for(unsigned c=0;c<4u/per;++c) {
                const unsigned k=c*per, m=k/2u;
                const unsigned z=q+m*256u+(k&1u)*64u;
                const unsigned dst=m*57344u+(k&1u)*12288u;
                unsigned bytes=0;
                for(unsigned w=0;w<per;++w) for(unsigned i=0;i<9;i+=3)
                    for(unsigned r=0;r<2;++r) for(unsigned u=0;u<128;++u) {
                        unsigned src=(z+i)*4096u+w*262144u+r*2048u+u*16u;
                        auto& got=image[src/16u];
                        const unsigned want=1u+(id*2u+m)*1536u+(dst+bytes-m*57344u)/16u;
                        assert(got==want);
                        if(id<128u || per==2u) got=0;
                        ++read;
                        bytes+=16;
                    }
                assert(bytes==12288u*per);
            }
        }
        for(unsigned x:image) assert(x==0u);
    }
    assert(written==4ull*count*3072u && read==4ull*(count+88u)*3072u);
    std::printf("Triplets checked %llu writes, %llu reads, %u pages OK\n",written,read,pages);
}

// Replay all 4096 clock residues for every adjacent side pair. An entry
// labels one entire 4096-byte sector, preserving all 256 uint4 offsets.
static void replay_side_arc() {
    constexpr unsigned origin[] = {9, 10, 13, 14, 136, 139, 140, 143};
    for (unsigned near_a = 0; near_a < 2; ++near_a) {
        unsigned entry[128], image[16 * 512]{};
        for (unsigned id = 0; id < 128; ++id) {
            const unsigned page = id / 8;
            const unsigned base = page * 512 + (origin[id % 8] ^ (1u ^ near_a));
            entry[id] = ((base / 40) << 8) | (base % 40);
            for (unsigned sector = 0; sector < 8; ++sector) {
                unsigned addr = base + sector * 40;
                assert(addr / 512 == page && addr / 40 < 204 && !image[addr]);
                assert(unsigned(__builtin_parity(addr & 0xabu)) == (near_a ^ 1u));
                const unsigned src = ((id & 63) >> 1) * 16 + 14 + (id & 1);
                image[addr] = (id / 64 * 512 + src) * 8 + sector;
            }
        }
        for (unsigned layer = 0; layer < 2; ++layer)
            for (unsigned even = 0; even < 32; even += 2)
                for (unsigned col = 14; col < 16; ++col)
                    for (unsigned tick = 0; tick < 4096; ++tick) {
                        unsigned filled[28]{}, bytes = 0;
                        const unsigned pos = tick * 112, p = (pos >> 15) & 1;
                        unsigned q = ((pos & 32767) + 2048) >> 12;
                        q = q < 1 ? 1 : q > 7 ? 7 : q;
                        auto copy = [&](unsigned panel, unsigned first, unsigned count) {
                            assert(count >= 1 && count <= 8 && first + count <= 8);
                            const unsigned id = layer * 64 + 2 * even + (col & 1) + 2 * panel;
                            const unsigned code = entry[id];
                            for (unsigned j = first; j < first + count; ++j) {
                                unsigned slot = panel * 14 + 6 + j;
                                unsigned x = code & 255, y = (code >> 8) + j;
                                assert(x < 40 && y < 204 && !filled[slot]);
                                filled[slot] = image[x + y * 40];
                            }
                            bytes += count * 4096;
                        };
                        copy(p,q,8-q);
                        copy(p^1,0,8);
                        copy(p,0,q);
                        assert(bytes == 65536);
                        for (unsigned j = 0; j < 28; ++j) {
                            const unsigned i = (layer * 32 + even + j / 14) * 16 + col;
                            assert(filled[j] == (j % 14 < 6 ? 0u : i * 8 + j % 14 - 6));
                        }
                    }
    }
    std::puts("524288 side weight pairs, exact sectors and transfer bytes OK");
}

// The page XOR acts on one panel within a column. Check the home bit
// independently of the scatter and replay the entire descriptor.
template<bool Mask, bool Split = false>
static void page_fan() {
    using tpow_schedule::OpeningPhase;
    for (unsigned order : {0u, 65535u, 0x729au, 0xc653u}) {
        unsigned tag[8192]{};
        for (unsigned i = 0; i < 8192; ++i) {
            unsigned half = i >> 12, lp = (i >> 7) & 31, lc = (i >> 3) & 15;
            unsigned c = ((lc & 3) << 2) | (lc >> 2);
            unsigned p = Mask ? lp ^ ((c << 1) ^ ((lp & 1) << 2)) : (((lp & 15) ^ c) << 1) | (lp >> 4);
            if (Split) p ^= (i & 4u) >> 1u;
            unsigned bit = ((order >> (p >> 1)) ^ (0x6996u >> c) ^ half) & 1;
            unsigned sector = (p << 8) | ((c & 8) << 4) | ((i & 4) << 4)
                            | ((c & 4) << 3) | ((i & 2) << 3) | ((c & 2) << 2)
                            | ((i & 1) << 2) | ((c & 1) << 1) | bit;
            assert(sector < 8192 && !tag[sector]);
            tag[sector] = i+1;
        }
        for (unsigned step = 0; step < 16; ++step) {
            unsigned counts[16]{};
            for (unsigned group = 0; group < 4; ++group) {
                unsigned pages[2]{};
                for (unsigned u = 0; u < 2; ++u)
                    for (unsigned sender = 0; sender < (Split ? 16u : 8u); ++sender) {
                        unsigned j = sender % 8u, h = sender / 8u;
                        unsigned panel = ((step + u) % 16)*2 + j % 2, col = 4*group + j/2;
                        unsigned key = Mask ? panel/2 ^ ((panel % 2)*2) : panel % 16;
                        unsigned page = key ^ group ^ ((col % 4) * 4) ^ h;
                        assert(!(pages[u] & (1u << page)));
                        pages[u] |= 1u << page;
                        if (u) continue;
                        counts[page]++;
                        const unsigned c = group + 4*(col % 4);
                        const unsigned p = page * 2 + (Mask ? panel % 2 : panel / 16);
                        for (unsigned role = 0; role < 2; ++role) {
                            unsigned y = OpeningPhase::y(p,c,role,OpeningPhase::pack(order));
                            for (unsigned k = h*4; k < (Split ? (h+1)*4 : 8); ++k) {
                                unsigned z = (c & 2) + k % 2;
                                unsigned w = 2*((c / 4) & 1) + (k/2) % 2;
                                unsigned v = p*4 + (c / 8)*2 + k/4;
                                unsigned addr = 128*y + 16384*z + 65536*w + 262144*v;
                                assert((addr & 4095u) == 0 && (addr >> 21) == page);
                                unsigned home = __builtin_parity(addr & 0xab000u) ^ ((order >> page)&1);
                                assert(home == role);
                                assert(tag[addr / 4096] == 1 + ((32*role+panel)*16 + col)*8 + k);
                            }
                        }
                    }
                if (Split) assert(pages[0] == 65535u && pages[1] == 65535u);
                else assert((pages[0] ^ pages[1]) == 65535u);
            }
            for (unsigned n : counts) assert(n == (Split ? 4u : 2u));
        }
    }
    if (Split) std::puts("Complementary halves, 32768 weight sectors and 256 adjacent steps OK");
    else std::puts("Opening page fan, 32768 weight sectors and 256 adjacent steps OK");
}

static void phase_words() {
    for (unsigned order = 0; order < 65536; ++order)
        for (unsigned col = 0; col < 16; ++col)
            for (unsigned role = 0; role < 2; ++role)
                for (unsigned index = 0; index < 4; ++index) {
                    const unsigned j = index & 1, h = index >> 1;
                    const unsigned meta = col * 16 + 4*j + 1-role;
                    const unsigned c = (((meta >> 4) & 3u) << 2) | (meta >> 6);
                    const unsigned start = j ^ ((c << 1) ^ ((meta >> 2 & 1u) << 2));
                    unsigned line = 0;
                    for (unsigned i = 0; i < 16; ++i) {
                        unsigned home = ((order >> (i ^ (start >> 1) ^ h)) ^ (0x6996u >> c) ^ ((meta & 1) ^ 1)) & 1;
                        line |= (home | ((c & 1u) << 1)) << (2*i);
                    }
                    const unsigned key = (line << 5) | (line >> 27);
                    const unsigned v0 = (start << 2) | ((c & 8u) >> 2);
                    for (unsigned step = 0; step < 16; ++step) {
                        unsigned s = 2*step;
                        unsigned y = ((key >> s) | (key << ((32u-s)&31))) & 96u;
                        unsigned v = (s << 2) ^ v0 ^ (h ? 9u : 0u);
                        unsigned page = step ^ ((col % 4) * 4 + col / 4) ^ (j * 2) ^ h;
                        unsigned phase = ((order >> page) ^ __builtin_parity(col) ^ role) & 1;
                        assert(y == (col & 4u)*16 + phase*32);
                        assert(v == page*8 + j*4 + (col & 2u) + h);
                    }
                }
    std::puts("134217728 packed page choices and 5D coordinates OK");
}

template<class Slot,unsigned First,unsigned Second>
static void equal_halves() {
    unsigned long long written=0, read=0;
    for (unsigned pattern=0;pattern<256;++pattern) {
        auto slot=[&](unsigned id) {
            unsigned j=(id&64u)+(id%16u)*4u+(id/16u)%4u;
            return Slot::start(j,(pattern>>(j/16u))&1u);
        };
        // Prove disjoint placement for every vector under each of the
        // four page patterns below and for all sectors under all 256.
        bool seen[8*512]={};
        for (unsigned id=0;id<128;++id) {
            const unsigned q=slot(id);
            for (unsigned c=0;c<4;++c) for (unsigned r=0;r<3;++r) {
                unsigned k=Slot::origin(q,c)+r*((c&1u) ? Second : First);
                assert(k<4096 && !seen[k] && k/2048==id/64);
                assert(unsigned(__builtin_parity(k&171u))==((pattern>>(k/512u))&1u));
                seen[k]=true;
                unsigned n=3u*(c&1u)+r, g=n/2u;
                int store=int(Slot::row(q,g)+(c/2u)*256u)+int(n&1u)*Slot::delta(q,g);
                assert(int(k)==store);
            }
        }
        if(pattern!=0 && pattern!=255 && pattern!=105 && pattern!=150) continue;
        std::vector<unsigned> image(8*512u*256u);
        for(unsigned id=0;id<128;++id) {
            unsigned q=slot(id);
            for(unsigned tid=0;tid<384;++tid) {
                unsigned row=192u*((id/16u)%4u)+(tid>>5u)*16u+((tid&31u)>>2u);
                unsigned group=(row/64u)%3u;
                unsigned a=(row%64u)*64u+(tid&3u)*16u;
                for(unsigned piece=0;piece<8;++piece) {
                    unsigned g=piece/2u, m=g/2u;
                    int sector=int(Slot::row(q,group)+m*256u)+int(g&1u)*Slot::delta(q,group);
                    unsigned v=(a ^ ((a>>3)&48u))/16u+(piece&1)*32u;
                    auto& target=image[256*sector+v];
                    assert(!target);
                    target=1u+((id*2u+m)*6u+group*2u+(g&1u))*256u+v;
                    ++written;
                }
            }
        }
        for(unsigned id=0;id<128;++id) for(unsigned c=0;c<4;++c) {
            unsigned z=Slot::origin(slot(id),c), m=c/2u;
            unsigned step=(c&1u) ? Second : First, depth=3u*step;
            unsigned dst=m*57344u+(c&1u)*12288u, bytes=0;
            for(unsigned i=0;i<depth;i+=step)
                for(unsigned r=0;r<2;++r) for(unsigned u=0;u<128;++u) {
                    unsigned src=(z+i)*4096u+r*2048u+u*16u;
                    auto& got=image[src/16u];
                    const unsigned want=1u+(id*2u+m)*1536u+(dst+bytes-m*57344u)/16u;
                    assert(got==want);
                    got=0;
                    ++read;
                    bytes+=16;
                }
            assert(bytes==12288u);
        }
        for(unsigned v:image) assert(!v);
    }
    assert(written==4ull*128u*3072u && read==written);
    std::printf("Equal halves at strides %u and %u checked %llu vector writes and reads, 256 page patterns OK\n",First,Second,written);
}

static void fill_gaps() {
    using Slot=tpow_schedule::CrossTriples;
    unsigned long long reads=0;
    for(unsigned pattern=0;pattern<2048;++pattern) {
        auto bit=[&](unsigned page) {return (pattern>>page)&1u;};
        unsigned data[11*512]={};
        auto store=[&](unsigned k, unsigned id) {
            assert(k<11*512u && !data[k] && unsigned(__builtin_parity(k&171u))==bit(k/512u));
            data[k]=id;
        };
        for(unsigned j=0;j<128u;++j) {
            unsigned q=Slot::start(j, bit(j/16u));
            for(unsigned c=0;c<4;++c) for(unsigned r=0;r<3;++r)
                store(Slot::origin(q,c)+r*((c&1u)?17u:15u),~0u);
        }
        auto first=[&](unsigned k) {
            unsigned page=8u+k/32u, window=(k/8u)%4u;
            unsigned even=(k^(k>>1u)^(k>>2u)^window^bit(page))&1u;
            return page*512u+window*128u+(k&3u)+((k&4u)<<1u)+(even<<5u);
        };
        for(unsigned i=0;i<88u;++i) {
            unsigned n=i%22u*4u+i/22u, page=n&7u, order=n/8u;
            unsigned main=first(n), tail=Slot::gap(page,order,bit(page));
            assert(main/512u>=8u && tail/512u==page);
            for(unsigned wg=0;wg<3u;++wg) {
                unsigned first_write=wg==2u?tail:main+16u*wg;
                for(unsigned g=0;g<4u;++g)
                    store(first_write+g/2u*64u+(g&1u)*4u,
                          1u+12u*i+6u*(g/2u)+2u*wg+(g&1u));
            }
        }
        for(unsigned i=0;i<88u;++i) for(unsigned c=0;c<4;++c) {
            unsigned n=i%22u*4u+i/22u, page=n&7u, order=n/8u;
            unsigned base=(c&1u?Slot::gap(page,order,bit(page)):first(n))+c/2u*64u;
            unsigned d=4u, groups=(c&1u)?1u:2u, dst=(c&1u)*4u;
            for(unsigned w=0;w<groups;++w) for(unsigned t=0;t<d+1u;t+=d) {
                unsigned k=base+w*16u+t;
                assert(data[k]==1u+12u*i+6u*(c/2u)+dst++);
                data[k]=0u;
                ++reads;
            }
        }
        unsigned x=0;
        for(auto v:data) { assert(!v || v==~0u); x+=v!=0u; }
        assert(x==1536u);
    }
    assert(reads==2048u*1056u);
    std::printf("Y1 gaps %llu sectors, 2048 placements OK\n",reads);
}

static void x1_full_panels() {
    unsigned sectors=0,steps=0;
    for(unsigned home=0;home<2;++home) {
        bool seen[16*512]{};
        for(unsigned j=0;j<128;++j) {
            unsigned q=(j>>3)*512+(j&7u)*32+4+(((home^j^(j>>2))&1u)<<3);
            for(unsigned p=0;p<2;++p) for(unsigned g=0;g<6;++g) {
                unsigned src=q+3*g+p*256, dst=(p*6+g)*4096;
                assert(src/512==j/8 && !seen[src]);
                seen[src]=true;
                assert(unsigned(__builtin_popcount(src&0xabu)%2)==home);
                unsigned cc=p*2+g/3;
                assert(src==q+(cc>>1)*256+(cc&1u)*9+(g%3)*3);
                assert(dst==24576*p+8192*(g/2)+4096*(g&1u));
                ++sectors;
            }
        }
    }
    for(unsigned rank=0;rank<16;++rank)
        assert(((rank>>2u)&1u)==(((0xe44e4ee4u^0x0f5aa5f0u)>>(2*rank+1u))&1u));
    for(unsigned v=0;v<10296;++v) {
        tpow_schedule::Tile tile={0u,0u,0u,0u,!v,v!=0,false,true};
        unsigned visited=0;
        for(unsigned t=0;t<16;++t) {
            auto tx=tpow_schedule::transfer<false>(tile,v,t);
            unsigned origin=(tx.panel ^ ((v&1u)?24u:0u))>>1;
            assert(!(visited&(1u<<origin)));
            visited|=1u<<origin;
            for(unsigned wg=0;wg<3;++wg) {
                unsigned ax=512u*wg,bw=3072u;
                for(unsigned j=0;j<8;++j) {
                    if(j) {
                        ax+=j==4?1278u:j%2?2u:254u;
                        bw+=512u;
                    }
                    assert(ax==512u*wg+1536u*(j>>2)+256u*((j>>1)&1u)+2u*(j&1u));
                    assert(bw==3072u+2048u*(j>>2)+512u*(j&3u));
                    assert(ax<3072u && bw+512<=7168u);
                }
            }
            ++steps;
        }
        assert(visited==65535u);
    }
    std::printf("Full opening transfer, %u sectors, %u steps OK\n",sectors,steps);
}

// A 32 MiB opening weight pack in 32 virtual 1 MiB planes. The
// member bit selects the first or last sixteen planes. Column bit
// three selects half of a 4096-byte sector instead.
static void stacked_front() {
    using F=tpow_schedule::FoldedPlanes;
    unsigned words=0,loads=0,sectors=0;
    for(unsigned home=0;home<2;++home) {
        const unsigned bits=F::columns(home*3u);
        std::vector<unsigned> source(2u<<20,~0u);
        for(unsigned i=0;i<source.size();++i) {
            unsigned panel=(i>>15)&31u,c=(i>>11)&15u;
            unsigned line=F::line(panel&~1u,c>>3,c,i>>20,bits);
            unsigned z=((panel&1u)<<4)+((i>>7u)&15u);
            unsigned at=(z<<16u)|(line<<7u)|(i&127u);
            assert(at<source.size() && source[at]==~0u);
            assert((unsigned(__builtin_popcount((at>>8u)&0xabu)&1)^home)==i>>20);
            source[at]=i;
            ++words;
        }
        // Invert the layout using the independent tensor strides.
        for(unsigned role=0;role<2;++role) for(unsigned c=0;c<16;++c)
            for(unsigned k=0;k<32;k+=2) {
                unsigned x=F::line(k,c>>3,c,role,bits)*256u;
                assert(x+256u<=131072);
                for(unsigned z=0;z<32;++z) for(unsigned j=0;j<128;++j) {
                    unsigned from=(z*1048576u+x*8u+j*16u)/16u;
                    unsigned panel=k+z/16;
                    unsigned want=((role*32+panel)*16+c)*2048u+(z%16u)*128u+j;
                    assert(source[from]==want);
                    unsigned middle=(panel%2*16u+z%16u)*65536u+x/2+j;
                    assert(middle==from);
                    unsigned dst=49152u+z*2048u+j*16u;
                    assert(dst/16u==3072u+(panel%2u)*2048u+(z%16u)*128u+j);
                    ++loads;
                }
            }
        bool used[27*512]{};
        for(unsigned i=0;i<88;++i) {
            unsigned j=128u+(i%22u)*4u+i/22u;
            unsigned q=(j>>3)*512+(j&7u)*32+4+(((home^j^(j>>2))&1u)<<3);
            for(unsigned p=0;p<2;++p) for(unsigned g=0;g<6;++g) {
                unsigned at=q+3*g+256*p;
                assert(at>=16*512 && at<27*512 && !used[at]);
                used[at]=true;
                assert(unsigned(__builtin_popcount(at&0xabu)&1)==home);
                unsigned writer=q*4096u+(g/2u)*24576u+p*1048576u+(g&1u)*12288u;
                assert(writer==at*4096u);
                ++sectors;
            }
        }
    }
    std::printf("Stacked maps, %u vectors, %u receives, %u Y1 sectors OK\n",words,loads,sectors);
}

// A 3D load reads the same 4 KiB sector on three pages separated
// by the common pitch. Reconstruct addresses from the tensor axes.
static void page_progressions() {
    using M=tpow_schedule::InputProgressions;
    unsigned count[5]{}, vectors=0, cases=0;
    for(unsigned mask=0;mask<=M::full;++mask) {
        const auto m=M::find(mask);
        assert(m.pitch && m.pitch<=4u);
        ++count[m.pitch];
        unsigned used=0;
        for(unsigned start:m.bank) for(unsigned i=0;i<3;i++) {
            const unsigned p=start+m.pitch*i;
            assert(p<21 && !((used>>p)&1));
            used|=1u<<p;
            assert((((mask>>p)^(mask>>start))&1u)==0);
        }
        for(unsigned p:m.middle) {
            assert(p<21 && !((used>>p)&1));
            used|=1u<<p;
        }
        assert(__builtin_popcount(used)==11);
    }
    assert(count[1]==1833472 && count[2]==175278 && count[3]==87282 && count[4]==1120);
    for(unsigned pitch=1;pitch<=4;pitch++)for(unsigned page=0;page+2*pitch<21;page++)
    for(unsigned home=0;home<2;home++)for(unsigned turn=0;turn<2;turn++) {
        M map{};
        map.pitch=pitch;map.bank[turn]=page;
        unsigned hit[3][512]{};
        for(unsigned r=0;r<4;r++)for(unsigned p=0;p<16;p++) {
            // A physical input channel on odd visits goes into
            // the opposite slot, undone by the reader's XOR of 24.
            unsigned logical=(p^(12*turn))+r*16u+64*turn;
            unsigned j=(logical&~63u)+(logical%16)*4u+((logical>>4)&3u);
            const unsigned q=map.start(j,home<<page);
            assert(q/512==page);
            for(unsigned c=0;c<4;c++) {
                const unsigned k=(2*p+c/2)^(turn*24u);
                assert(k/2==logical%16);
                const unsigned src=map.start(turn*64u+(k/2)*4u+r,home<<page)+256*(c/2)+4*(c&1);
                const unsigned y=2*(src&511), z=src>>9;
                assert(y+1<1024 && z==page);
                for(unsigned pos=0;pos<3;pos++){
                    const unsigned g=(pos+3*(c&1))/2, h=(pos+3*(c&1))&1;
                    const unsigned idx=3*(logical&~15u)+16*g+(logical&15u);
                    assert(idx==turn*192+(r*3+g)*16+(p^(12*turn)) && idx<384);
                    const unsigned pack=(q+map.first(g))|(unsigned(map.next(g))<<16);
                    assert((int(pack)>>16)==map.next(g));
                    unsigned dst=(pack&65535u)+256*(c/2);
                    if(h) dst=unsigned(int(dst)+(int(pack)>>16));
                    unsigned a=z+pos*pitch;
                    assert(a<21 && dst/512==a);
                    assert((__builtin_popcount(dst&171)&1u)==home);
                    assert(!hit[pos][dst%512]++);
                    for(unsigned off=0;off<4096;off+=16) {
                        const unsigned global=a*2097152u+(y+off/2048u)*2048u+(off%2048u);
                        assert(global==dst*4096u+off);
                        const unsigned shared=c*12288u+pos*4096u+off;
                        assert(shared==(c/2)*24576u+g*8192u+h*4096u+off);
                        ++vectors;
                    }
                }
            }
        }
        for(auto& row:hit)for(unsigned x=0;x<512;x++)
            assert(row[x]==unsigned((__builtin_popcount(x&171)&1u)==home));
        ++cases;
    }
    std::printf("Input triples, %u masks, %u placements, %u exact vectors OK\n",M::full+1,cases,vectors);
}

// A 3D load reads the same 4 KiB sector on three pages separated
// by the common pitch. Reconstruct addresses from the tensor axes.
static void page_planes() {
    using M=tpow_schedule::InputProgressions;
    unsigned vectors=0, cases=0;
    for(unsigned pitch=1;pitch<=4;pitch++)for(unsigned page=0;page+2*pitch<21;page++)
    for(unsigned home=0;home<2;home++)for(unsigned turn=0;turn<2;turn++) {
        M map{};
        map.pitch=pitch;map.bank[turn]=page;
        unsigned hit[3][512]{};
        for(unsigned r=0;r<4;r++)for(unsigned p=0;p<16;p++) {
            // A physical input channel on odd visits goes into
            // the opposite slot, undone by the reader's XOR of 24.
            unsigned logical=(p^(12*turn))+r*16u+64*turn;
            unsigned j=(logical&~63u)+(logical%16)*4u+((logical>>4)&3u);
            const unsigned q=map.start(j,home<<page);
            assert(q/512==page);
            for(unsigned c=0;c<4;c++) {
                const unsigned k=(2*p+c/2)^(turn*24u);
                assert(k/2==logical%16);
                const unsigned src=map.start(turn*64u+(k/2)*4u+r,home<<page)+256*(c/2)+4*(c&1);
                const unsigned y=2*(src&511), z=src>>9;
                assert(y+1<1024 && z==page);
                for(unsigned pos=0;pos<3;pos++){
                    const unsigned g=pos, h=(c&1);
                    const unsigned idx=3*(logical&~15u)+16*g+(logical&15u);
                    assert(idx==turn*192+(r*3+g)*16+(p^(12*turn)) && idx<384);
                    unsigned dst=q+pitch*512u*g+256*(c/2)+4*h;
                    unsigned a=z+pos*pitch;
                    assert(a<21 && dst/512==a);
                    assert((__builtin_popcount(dst&171)&1u)==home);
                    assert(!hit[pos][dst%512]++);
                    for(unsigned off=0;off<4096;off+=16) {
                        const unsigned global=a*2097152u+(y+off/2048u)*2048u+(off%2048u);
                        assert(global==dst*4096u+off);
                        const unsigned shared=c*12288u+pos*4096u+off;
                        assert(shared==(c/2)*24576u+g*4096u+h*12288u+off);
                        // Descriptor units are 16 bytes. Recreate both K128 panels.
                        unsigned da=g*256;
                        for(unsigned i=0;i<2;++i)for(unsigned j2=0;j2<4;++j2) {
                            if(i && !j2) da+=2814;
                            else if(j2==2) da+=766;
                            else if(j2) da+=2;
                            assert(da<3584*(i+1));
                            if(i==c/2 && j2/2==h)
                                assert(da*16==shared-off+32768u*i+(j2&1)*32);
                        }
                        ++vectors;
                    }
                }
            }
        }
        for(auto& row:hit)for(unsigned x=0;x<512;x++)
            assert(row[x]==unsigned((__builtin_popcount(x&171)&1u)==home));
        ++cases;
    }
    std::printf("Planar inputs, %u placements, %u exact vectors OK\n",cases,vectors);
}

// Check all channel positions for every possible placement of the
// two first pages. A common shift of all pages cancels out of the map.
static void contiguous_planes() {
    using M=tpow_schedule::InterleavedPages;
    unsigned ways=0, pieces=0;
    for(unsigned d=2;d<=11;d++) for(unsigned gap=1;gap<d && gap+2*d<30;gap++)
    for(unsigned a=0;a+gap+2*d<30;a++) for(unsigned colors=0;colors<4;colors++){
        const unsigned b=a+gap,span=gap+1, mask=((colors&1)<<a)|((colors>>1)<<b);
        M map{}; map.pitch=d; map.bank[0]=a; map.bank[1]=b;
        unsigned hit[2][512]{};
        for(unsigned t=0;t<2;t++)for(unsigned r=0;r<4;r++)for(unsigned p=0;p<16;p++){
            const unsigned logical=(t*64)+r*16+(p^(12*t)), bank=map.bank[t];
            const unsigned q=map.start(64*t+(logical%16)*4+r,mask);
            const unsigned first=2*(q-512*a);
            assert(q/512==bank);
            for(unsigned c=0;c<4;c++){
                const unsigned k=(2*p+c/2)^(24*t);
                assert(logical==64*t+16*r+k/2);
                const unsigned y=first+512*(c/2)+8*(c&1);
                assert(y+1<1024*span && span<=d);
                assert(!hit[t][(y/2)%512]++);
                for(unsigned pos=0;pos<3;pos++){
                    const unsigned place=q+d*512*pos;
                    const unsigned dst=place*4096u+(c/2)*1048576u+(c&1)*16384u;
                    const unsigned src=a*2097152u+y*2048u+d*2097152u*pos;
                    assert(dst==src && src/2097152u==bank+pos*d && src+4096<=30*2097152u);
                    assert((__builtin_popcount((dst/4096u)&171)&1u)==((colors>>t)&1));
                    ++pieces;
                }
            }
        }
        ++ways;
    }
    // Complementing every bit preserves every position in the search.
    unsigned counts[12]{};
#ifdef TPOW_CHECK_ALL_INTERLEAVED
    constexpr unsigned end=M::full/2;
#else
    constexpr unsigned end=(1u<<19)-1;
#endif
    for(unsigned i=0;i<=end;i++){
#ifdef TPOW_CHECK_ALL_INTERLEAVED
        const unsigned mask=i;
#else
        const unsigned mask=(i*2246822519u)&M::full;
#endif
        const M m=M::find(mask);
        const unsigned a=m.bank[0], b=m.bank[1], d=m.pitch;
        assert(d>=2 && d<=11 && a<b && b<a+d && b+2*d<30);
        ++counts[d];
        unsigned taken=0;
        for(unsigned base:m.bank)for(unsigned j=0;j<3;j++){
            const unsigned k=base+j*d;
            assert(!(taken&(1u<<k)) && !(((mask>>base)^(mask>>k))&1));
            taken|=1u<<k;
        }
        for(unsigned k:m.middle) {
            assert(k<30 && !(taken&(1u<<k)));
            taken|=1u<<k;
        }
    }
#ifdef TPOW_CHECK_ALL_INTERLEAVED
    const unsigned frequency[12]={0,0,656505984,316797754,76503034,20202030,3056322,576328,81984,17110,1190,88};
    for(unsigned i=2;i<=11;i++)assert(2*counts[i]==frequency[i]);
#endif
    unsigned sum=0;
    for(unsigned n:counts) sum+=n;
    assert(sum==end+1);
    std::printf("Interleaved planes, %u masks tested, %u arrangements, %u sectors OK\n",sum,ways,pieces);
}

// Reader forms four tensor coordinates. Writer enumerates SW32 vectors.
// Include panel 31 so the last selector in a 32-bit phase word is checked.
static void stacked_weights() {
    unsigned sectors=0,vectors=0,words=0;
    for(unsigned j=0;j<2;j++)for(unsigned repeat=0;repeat<2;repeat++) {
        const unsigned side=(0x96a6a55au>>(repeat*8))^(j?~0u:0u);
        unsigned lines[32]{};
        for(unsigned i=0;i<32;i++) for(unsigned p=0;p<32;p++)
            lines[i]|=((1u^i^(i>>2)^(i>>4)^(side>>p))&1u)<<p;
        unsigned hit[32*512]{};
        for(unsigned i=0;i<(2u<<20);i++) {
            const unsigned role=i>>20, p=(i>>15)&31u,c=(i>>11)&15u;
            const unsigned bit=lines[c+16*role], s=2u+2u*((bit>>p)&1);
            const unsigned f=(i>>8)&7, q=p*512+c*32+s+3*(f&3)+16*(f>>2);
            const unsigned at=q*256+(i&255);
            assert(q/512==p && q/32==16*p+c);
            if(!(i&255)) {
                assert(!hit[q]++);
                assert(((__builtin_popcount(q&171)&1)^role)==((side>>p)&1));
                ++sectors;
            }
            const unsigned layer=role?3:4, second=layer==4;
            const unsigned base=p&~1u, member=p&1u;
            const unsigned v=32*(base+member)+2*c;
            const unsigned z=2+2*((lines[c+16*!second]>>(base+member))&1);
            const unsigned r=i%2048, row=(r/128)%2, x=(r%128)*2;
            const unsigned plane=(r/256)%4, bank=r/1024;
            assert(x+1<256 && row<2 && z+3*plane<16 && v+bank<1024);
            const unsigned src=x*8+row*2048+(z+3*plane)*4096+(v+bank)*65536;
            assert(src==16*at);
            ++vectors;
        }
        for(unsigned count:hit)assert(count<=1);
        words+=32;
    }
    std::printf("Paired closing planes, %u words, %u sectors, %u vectors OK\n",words,sectors,vectors);
}

int main() {
    stacked_weights();
    contiguous_planes();
    page_planes();
    page_progressions();
    stacked_front();
    x1_full_panels();
    fill_gaps();
    equal_halves<tpow_schedule::InterleavedTriplets,3u,5u>();
    equal_halves<tpow_schedule::CrossTriples,15u,17u>();
    phase_words();
    page_fan<false>();
    page_fan<true>();
    page_fan<true,true>();
    replay_side_arc();
    three_sectors();
    fixed_rows();
    slab_replay();
    closing_requests();
    replay_layer_maps();
    replay_folded();
    replay_planes();
    phase_replay();
    quad_replay();
    replay_fixed_side();
    for (unsigned m = 0; m < (1u<<19); ++m) {
        unsigned char order[19];
        for (unsigned i = 0; i < 19; ++i) order[i] = (m>>i)&1u;
        unsigned choice[16], seen = 0;
        const unsigned homes = FrontStripe::group(order,choice);
        for (unsigned i = 0; i < 16; ++i) {
            assert(choice[i] < 19);
            const unsigned v = 1u<<choice[i];
            assert(!(seen&v));
            seen |= v;
            assert(order[choice[i]] == ((homes >> (i/4))&1u));
        }
    }

    // The fallback may use any 16-bit phase. Each column and panel
    // owns two adjacent sectors that the phase can only exchange.
    for (unsigned bits = 0; bits < (1u<<16); ++bits)
        for (unsigned p = 0; p < 32; ++p)
            for (unsigned c = 0; c < 16; ++c) {
                unsigned x = FrontStripe::sector(p,c,0,bits);
                assert(FrontStripe::coordinate(p,c,0,bits) == (x<<9));
                assert(FrontStripe::coordinate(p,c,1,bits) == ((x^1u)<<9));
                assert((x>>1) == 4*p+c%4);
                assert((x^1u) == FrontStripe::sector(p,c,1,bits));
            }

    constexpr unsigned size = (32u<<20)/16u;
    std::vector<unsigned> image(size);
    for (unsigned group = 0; group < 16; ++group) {
        const unsigned bits = FrontStripe::columns(group);
        for (unsigned i = 0; i < size; ++i) {
            const unsigned f = i>>20, p = (i>>15)&31u, c = (i>>11)&15u;
            const unsigned sector = FrontStripe::sector(p,c,f,bits);
            const unsigned row = (sector << 1u) | ((i >> 10u) & 1u);
            const unsigned z = FrontStripe::z(c) + ((i>>7u)&7u);
            const unsigned at = (z<<16u) | (row<<7u) | (i&127u);
            assert(at < size && !image[at]);
            image[at] = i+1u;
        }
        // The same CTA posts two copies, to consecutive halves of the
        // shared panel. Check both potential completion orders.
        for (unsigned f = 0; f < 2; ++f)
            for (unsigned p = 0; p < 32; ++p)
                for (unsigned c = 0; c < 16; ++c) {
                    const unsigned z = FrontStripe::z(c);
                    const unsigned tag = ((f*32+p)*16+c)*2048;
                    unsigned shared[2048]{}, bytes = 0;
                    for (unsigned order = 0; order < 2; ++order) {
                        const unsigned half = order ^ (group & 1u);
                        const unsigned x = FrontStripe::coordinate(p,c,f,bits) + half*256u;
                        assert(x+256 <= 131072 && z+8 <= 32);
                        for (unsigned v = 0; v < 8; ++v) {
                            const unsigned start = (z+v)*1048576u + x*8u;
                            assert((start>>23) == c/4);
                            const unsigned near = (__builtin_parity(start&0xab000u)^
                                                   (group>>(start>>23)))&1u;
                            assert(near == f);
                            // Same footprint as the eight planes of the 3D panel.
                            assert((start >> 12) == (c/4*8+v)*256u +
                                                    FrontStripe::sector(p,c,f,bits));
                            for (unsigned j = 0; j < 128; ++j) {
                                unsigned& observed = image[start/16+j];
                                assert(observed);
                                shared[half*1024+v*128+j] = observed;
                                observed = 0;
                            }
                            bytes += 2048;
                        }
                    }
                    assert(bytes == 32768);
                    for (unsigned j = 0; j < 2048; ++j)
                        assert(shared[j] == tag+j+1u);
                }
    }
#ifdef TPOW_STRIPE_VMM
    for (unsigned i = 0; i <= 176; ++i) lifecycle(i);
    std::puts("VMM ownership and rollback at 176 construction operations OK");
#endif
    std::puts("524288 page patterns, 65536 phases and 33554432 W1/W2 vectors OK");
}
