#ifdef TPOW_PAGE_TEST
#ifdef NDEBUG
#error Run with assertions enabled
#endif
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <iterator>
#include <random>
#include <vector>
constexpr unsigned kHomeRun=16, kHomePairs=5152, kHomeRunLog=4, kPipeMaxSteps=10296;
constexpr size_t kHomePage=2u<<20, kHomeStride=kHomeRun*kHomePage, kHomeGroup=6*kHomeStride;
constexpr unsigned TPOW_HOME_MASK=0xab000u, TPOW_HOME_FLIP=0;
constexpr bool TPOW_WARM_TLB=false, kThree=true;
#define __popc __builtin_popcount
#define TPOW_HOME_TRIPLE 1
#define TPOW_ONE_PAGE 1
// INSERT_PAGE_CODE

void replay(const uint8_t* order) {
    constexpr unsigned kActOwnPages=kRowPages, kActOwn=kActOwnPages/kHomeRun, kActHandles=kActOwn;
    // PAGE_BITS
    for(unsigned i=0;i<kActOwn;++i) assert(place[i]==i);
    std::copy(std::begin(bits),std::end(bits),c_home_bits);
    // FILL_FLIPS
    std::copy(std::begin(row_flip),std::end(row_flip),c_row_flip);
    static_assert(kRowPages==41184);
    constexpr size_t limit=kRowPages*kHomePage;
    std::vector<uint8_t> sectors(limit/4096u);
    uint64_t count=0;
    for (unsigned strip=0; strip<kPipeMaxSteps; ++strip)
        for (unsigned q=0; q<4; ++q) {
            unsigned page=4*strip+q;
            unsigned vote=order && !order[page];
            assert(((bits[page/32]>>(page%32))&1u)==vote);
            for (unsigned p=0; p<32; p+=2) {
                unsigned fix=home_cta(p,q);
                size_t writer=(home_group(strip)+home_line_at(fix,strip))*128ull;
                for (unsigned i=0; i<2; ++i) {
                    unsigned line=home_group(strip)+home_line(strip,p+i,q);
                    size_t distance=(i?34:14)*4096ull;
                    size_t pitch=(i?6:20)*4096ull;
                    for (unsigned w=0; w<3; ++w) for (unsigned h=0; h<2; ++h) {
                        auto center=int64_t(writer+w*kHomeRow+kHomeHalf/2);
                        auto ptr=center+(h?int64_t(kHomeHalf/2):-int64_t(kHomeHalf/2));
                        const size_t dst=size_t(ptr+next_y2_panel(int(2*i+h),w));
                        assert(dst<limit && !(dst%4096) && !sectors[dst/4096]++);
                        assert(dst/kHomePage==page);
                        assert((__builtin_popcount(unsigned(dst)&0xab000u)&1u)==vote);
                        // 4 by 4 uses one 3D request per half. 1/4 by 2
                        // use a full 4D box with K64 varying before w.
                        unsigned otherLine=line+h*unsigned(distance/128);
                        assert(128ull*otherLine+w*pitch==dst);
                        assert(128ull*line+h*distance+w*pitch==dst);
                        ++count;
                    }
                }
            }
        }
    for (size_t i=0;i<sectors.size();i+=2) assert(sectors[i]+sectors[i+1]<=1);
    // Compare 16-byte vector positions for every lane and reduction.
    unsigned vectors=0;
    for(unsigned N : {2,4}) for(unsigned g=0;g<3;++g) {
        const unsigned wgStep=N==2?512u:kHomeAx, halfStep=N==2?256u:kHomeX64;
        unsigned offset=g*wgStep;
        for(unsigned i=0;i<2;++i) for(unsigned j=0;j<4;++j) {
            if(i && !j) offset+=3582-halfStep;
            else if(j==2) offset+=halfStep-2;
            else if(j) offset+=2;
            assert(offset==i*3584+g*wgStep+(j/2)*halfStep+(j%2)*2);
            for(unsigned r=0;r<64;++r) for(unsigned a=0;a<2;++a) {
                unsigned low=16*offset+4*64*(r/4)+64*(r%4)+16*a;
                unsigned physical=low^((low>>3)&48);
                unsigned ref=57344*i+(N==2?2*g+j/2:3*(j/2)+g)*4096+r*64+32*(j%2)+16*a;
                assert(physical==(ref^((ref>>3)&48)));
                ++vectors;
            }
        }
    }
    assert(vectors==6144);
    assert(count==uint64_t(kPipeMaxSteps)*4u*192u);
    std::printf("Y2 %llu unique local sectors on %u pages, %llu bytes reserved\n",
               (unsigned long long)count,kRowPages,(unsigned long long)limit);
}
int main() {
    replay(nullptr);
    std::vector<uint8_t> v(kRowPages,0);
    replay(v.data());
    std::mt19937 gen(37);
    for(auto& x:v) x=gen()&1u;
    replay(v.data());
}
#endif
// END_PAGE_TEST

#ifdef TPOW_THREE_TEST
#ifdef NDEBUG
#error Run with assertions enabled
#endif
#include "schedule.cuh"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <iterator>
#include <numeric>
#include <vector>
#include <random>
constexpr size_t kHomeRun=16, kHomePairs=5152, kOwnGroups=kHomePairs/kHomeRun;
constexpr size_t kHandlePages=16, kActOwn=kOwnGroups*6;
constexpr unsigned kHomeRunLog=4;
constexpr size_t kHomePage=2u<<20, kHomeStride=kHomeRun*kHomePage, kHomeGroup=6*kHomeStride;
constexpr unsigned TPOW_HOME_MASK=0xab000u, TPOW_HOME_FLIP=0;
constexpr bool TPOW_Y3_SPARE=false, kThree=true;
#define __popc __builtin_popcount
#define TPOW_HOME_TRIPLE 1
// INSERT_TRIPLE_CODE

template<bool Three>
unsigned run(const uint8_t* order) {
    constexpr bool kThree=Three;
    unsigned c_home_bits[kHomePairs*(Three?2:1)/32];
    // TRIPLE_CHOICE
    bool seen[kActOwn]{};
    for(size_t h=0;h<kActOwn;++h) {
        assert(place[h]<kActOwn && !seen[place[h]]);
        if(!order) assert(place[h]==h);
        seen[place[h]]=true;
    }
    unsigned remote=0;
    for(unsigned z=0;z<kHomePairs*(Three?2:1);++z) {
        const unsigned width=Three?3:6;
        unsigned ones=0;
        for(unsigned j=0;j<width;++j) {
            unsigned page=width*(z/16)*16+16*j+(z%16);
            if(order) ones+=order[place[page/16]*16+page%16];
        }
        assert(((bits[z/32]>>(z%32))&1u)==unsigned(order && 2u*ones<width));
        remote+=std::min(ones,width-ones);
    }
    return remote;
}
static void layout() {
    std::mt19937 gen(9);
    for(auto& k:c_home_bits) k=gen();
    auto* bits=c_home_bits;
    // INSERT_STRIP_TABLE
    std::copy(std::begin(lines),std::end(lines),c_strip_line);
    constexpr size_t limit=kHomePairs*6*kHomePage;
    std::vector<uint8_t> sectors(limit/4096);
    uint64_t count=0;
    for(unsigned strip=0;strip<kHomePairs*2;++strip) {
        unsigned page0=48*(strip/16)+strip%16;
        assert(128ull*(c_strip_line[strip]&~32u)==page0*kHomePage);
        const unsigned home=c_home_bits[strip/32]>>(strip%32);
        for(unsigned p=0;p<32;p+=2)
            for(unsigned q=0;q<4;++q) {
                unsigned fix=home_cta(p,q);
                size_t writer=(home_group(strip)+home_line_at(fix,strip))*128ull;
                for(unsigned i=0;i<2;++i) {
                    unsigned line=home_group(strip)+home_line(strip,p+i,q);
                    for(unsigned g=0;g<3;++g) for(unsigned h=0;h<2;++h) {
                        size_t center=writer+g*kHomeRow+kHomeHalf/2;
                        size_t dst=(h?center+kHomeHalf/2:center-kHomeHalf/2)+i*16384;
                        assert(dst<limit && !(dst%4096) && !sectors[dst/4096]++);
                        assert(dst/kHomePage==page0+16*g);
                        assert((__builtin_popcount(unsigned(dst)&0xab000u)&1u)==(home&1u));
                        size_t src=(line+h*8192ull)*128u+g*kHomeStride;
                        assert(src==dst);
                        unsigned pos=3*h+g;
                        assert(4096*pos==16*(g*kHomeAx+h*kHomeX64));
                        assert(4096*(2*g+h)==16*(512*g+256*h));
                        ++count;
                    }
                }
            }
    }
    for(size_t i=0;i<sectors.size();i+=2) assert(sectors[i]+sectors[i+1]==1);
    // Compare 16-byte vector positions for every lane and reduction.
    unsigned vectors=0;
    for(unsigned N : {2,4}) for(unsigned g=0;g<3;++g) {
        const unsigned wgStep=N==2?512u:kHomeAx, halfStep=N==2?256u:kHomeX64;
        unsigned offset=g*wgStep;
        for(unsigned i=0;i<2;++i) for(unsigned j=0;j<4;++j) {
            if(i && !j) offset+=3582-halfStep;
            else if(j==2) offset+=halfStep-2;
            else if(j) offset+=2;
            assert(offset==i*3584+g*wgStep+(j/2)*halfStep+(j%2)*2);
            for(unsigned r=0;r<64;++r) for(unsigned a=0;a<2;++a) {
                unsigned low=16*offset+4*64*(r/4)+64*(r%4)+16*a;
                unsigned physical=low^((low>>3)&48);
                unsigned ref=57344*i+(N==2?2*g+j/2:3*(j/2)+g)*4096+r*64+32*(j%2)+16*a;
                assert(physical==(ref^((ref>>3)&48)));
                ++vectors;
            }
        }
    }
    std::printf("Y2 %llu unique sectors and %u vector offsets through all L3 descriptors OK\n",
                (unsigned long long)count,vectors);
}
int main() {
    layout();
    assert(!run<true>(nullptr) && !run<false>(nullptr));
    constexpr size_t pages=kActOwn*kHomeRun;
    uint8_t order[pages];
    std::mt19937 gen(80853);
    for (unsigned mode = 0; mode < 6; ++mode) {
        unsigned a = 0, b = 0, wins = 0, ties = 0;
        for (unsigned t = 0; t < 16; ++t) {
            for (size_t h = 0; h < pages / 16; ++h) {
                unsigned pattern = mode == 0 ? 0u : (gen()&1) ? 0x6996u : 0x9669u;
                if (mode == 2) pattern ^= 1u << (gen()&15);
                if (mode == 3) pattern ^= (1u << (gen()&15)) | (1u << (gen()&15));
                if (mode == 4) pattern = gen();
                if (mode == 5) pattern = (pattern & 255) | ((gen()&1) ? 0x6900u : 0x9600u);
                for (unsigned q = 0; q < 16; ++q) order[h*16+q] = (pattern >> q) & 1u;
            }
            unsigned x = run<false>(order), y = run<true>(order);
            assert(y<=x);
            a += x; b += y; wins += y < x; ties += y == x;
        }
        std::printf("Patterns %u, minority totals %u -> %u of %zu, better %u same %u\n",
                    mode,a,b,16*pages,wins,ties);
    }
}
// END_TRIPLE_TEST
#else
#ifdef TPOW_SPLIT_TEST
// Inject both versions of the host grouping loop per memory/README.md.
// No CUDA needed. Check addresses through the unchanged virtual layout.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "schedule.cuh"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <iterator>
#include <random>
constexpr size_t kHomeRun = 16, kHomePairs = 5152;
constexpr size_t kOwnGroups = kHomePairs / kHomeRun;
constexpr size_t pages = 6 * kHomePairs;
// INSERT_REFINE
template<unsigned Width>
static unsigned score(const uint8_t* order) {
    constexpr size_t kHandlePages = Width, kHandlesPerPlane = kHomeRun / Width;
    constexpr size_t kActOwn = pages / kHandlePages;
    constexpr unsigned c_home_bits[kHomePairs/32]{};
    // INSERT_CHOICE
    bool seen[kActOwn]{};
    for (size_t j = 0; j < kActOwn; ++j) {
        assert(place[j] < kActOwn && !seen[place[j]]);
        assert(order || place[j] == j);
        seen[place[j]] = true;
    }
    unsigned votes[kHomePairs]{};
    for (size_t q = 0; q < pages; ++q) {
        size_t pair = q / (6*kHomeRun)*kHomeRun + q % kHomeRun;
        size_t h = place[q/Width];
        if (order) votes[pair] += order[h*Width+q%Width];
    }
    unsigned remote = 0;
    for (unsigned j = 0; j < kHomePairs; ++j) {
        assert(((bits[j>>5] >> (j&31)) & 1u) == unsigned(order && votes[j] < 3));
        remote += std::min(votes[j],6-votes[j]);
    }
    return remote;
}
int main() {
    assert(!score<8>(nullptr) && !score<16>(nullptr));
    uint8_t order[pages];
    std::mt19937 gen(80853);
    for (unsigned mode = 0; mode < 6; ++mode) {
        unsigned a = 0, b = 0, wins = 0, ties = 0;
        for (unsigned t = 0; t < 16; ++t) {
            for (size_t h = 0; h < pages / 16; ++h) {
                unsigned pattern = mode == 0 ? 0u : (gen()&1) ? 0x6996u : 0x9669u;
                if (mode == 2) pattern ^= 1u << (gen()&15);
                if (mode == 3) pattern ^= (1u << (gen()&15)) | (1u << (gen()&15));
                if (mode == 4) pattern = gen();
                if (mode == 5) pattern = (pattern & 255) | ((gen()&1) ? 0x6900u : 0x9600u);
                for (unsigned q = 0; q < 16; ++q) order[h*16+q] = (pattern >> q) & 1u;
            }
            unsigned x = score<16>(order), y = score<8>(order);
            a += x; b += y; wins += y < x; ties += y == x;
        }
        std::printf("Patterns %u, minority totals %u -> %u of %zu, better %u same %u\n",
                    mode,a,b,16*pages,wins,ties);
    }
}
// END_SPLIT_TEST
#else
// Compile as instructed in memory/README.md. Use the actual host mapping
// loop twice, with and without the post-pass. No CUDA allocation required.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "schedule.cuh"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <random>
using namespace tpow_schedule;

constexpr unsigned kHomeRun = 16, kHomePairs = 5152;
constexpr unsigned kOwnGroups = kHomePairs / kHomeRun;
constexpr unsigned kActOwn = kOwnGroups * 6;
struct Map {
    unsigned c_home_bits[kHomePairs/32];
    unsigned handles[kActOwn];
    unsigned remote = 0;
    unsigned swaps_gain = 0;
};
template<bool Exchange>
static Map arrange(const uint8_t* order) {
    Map out{};
    unsigned (&c_home_bits)[kHomePairs/32] = out.c_home_bits;
    // INSERT_ORDER
    bool found[kActOwn]{};
    for (unsigned j = 0; j < kActOwn; ++j) {
        const unsigned p = place[j];
        assert(p < kActOwn && !found[p]);
        found[p] = true;
        out.handles[j] = p;
        if (!order) assert(j == p);
    }
    for (unsigned i = 0; i < kHomePairs; ++i) {
        unsigned ones = 0;
        if (order) for (unsigned x = 0; x < 6; ++x) {
            unsigned h = place[(i/kHomeRun)*6+x];
            ones += order[kHomeRun*h+i%kHomeRun];
        }
        unsigned bit = (bits[i/32] >> (i%32)) & 1;
        assert(bit == unsigned(order && ones < 3));
        out.remote += std::min(ones,6-ones);
        c_home_bits[i/32] = bits[i/32];
    }
    return out;
}

static void check_gain() {
    // All choices of observed bits for two complete groups, including ties.
    for (unsigned word = 0; word < 4096; ++word) {
        unsigned a = word & 1, b = (word >> 6) & 1;
        int x = __builtin_popcount((word>>1) & 31);
        int y = __builtin_popcount(word>>7);
        auto cost = [](int s){ return std::min(s,6-s); };
        int change = cost(x+a)+cost(y+b)-cost(x+b)-cost(y+a);
        assert(change == 2*HomeExchange::gain(a,b,x>=3,y>=3));
    }
}

int main() {
    check_gain();
    auto none = arrange<true>(nullptr);
    assert(none.remote == 0);
    uint8_t order[kActOwn*kHomeRun]{};
    std::mt19937 gen(15561);
    for (unsigned mode = 0; mode < 5; ++mode) {
        unsigned before = 0, after = 0;
        for (unsigned trial = 0; trial < 5; ++trial) {
            for (unsigned h = 0; h < kActOwn; ++h) {
                unsigned pattern = mode == 0 ? 0u : (gen()&1) ? 0x6996u : 0x9669u;
                if (mode == 2) pattern ^= 1u << (gen()%16);
                if (mode == 3) pattern ^= ((1u << (gen()%16)) | (1u << (gen()%16)));
                if (mode == 4) pattern = gen();
                for (unsigned i = 0; i < 16; ++i) order[h*16+i] = (pattern >> i)&1;
            }
            const auto prior = arrange<false>(order);
            const auto post = arrange<true>(order);
            assert(post.remote <= prior.remote);
            assert(prior.remote-post.remote == post.swaps_gain);
            if (prior.remote == post.remote)
                assert(std::equal(prior.handles,prior.handles+kActOwn,post.handles));
            before += prior.remote;
            after += post.remote;
        }
        if (mode >= 2) assert(after < before);
        std::printf("Synthetic page pattern %u, minority pages %u -> %u of %u\n",
                    mode,before,after,5*kActOwn*kHomeRun);
    }
}
#endif
#endif
