// Host model for three byte permutes. Optionally pipe cuobjdump -sass
// from the conventional 7373/7373/5410 build to reproduce the search.
// Compile as C++17 and keep assertions enabled.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <iostream>
#include <string>

using namespace tpow_schedule;

static unsigned nibble(unsigned mask, unsigned i) {
    unsigned src = (mask >> (i*4)) & 15;
    assert(src < 8);
    return src;
}

static uint32_t permute(uint32_t a, uint32_t b, unsigned mask) {
    uint64_t data = a | (uint64_t(b) << 32);
    uint32_t result = 0;
    for (unsigned i = 0; i < 4; ++i)
        result |= uint32_t((data >> (8*nibble(mask,i))) & 255) << (8*i);
    return result;
}

static unsigned preserved(unsigned side, unsigned mask, int a, int b, int merge) {
    unsigned score = 0;
    for (unsigned i = 0; i < 4; ++i) {
        const auto src = nibble(mask,i);
        if (src == i) score += a;
        if (src == 4+i) score += b;
    }
    // Count duplicate copies as well. A merge into the right input can
    // preserve its top two bytes even if the mask reads its lower two.
    if (nibble(mask,2*side) == 3) score += merge;
    if (nibble(mask,2*side+1) == 7) score += merge;
    return score;
}

struct Counts { int a=0, b=0, merge=0; };
static unsigned best(unsigned side, const Counts& c, unsigned current) {
    unsigned candidates = 0, maximum = 0;
    for (unsigned m = 0; m <= 65535; ++m) {
        if (m & 0x8888) continue;
        unsigned set = 0;
        for (unsigned i = 0; i < 4; ++i) set |= 1u << nibble(m,i);
        if (!(set & 8) || !(set & 128)) continue;
        ++candidates;
        maximum = std::max(maximum,preserved(side,m,c.a,c.b,c.merge));
    }
    assert(candidates == 590);
    const unsigned chosen = preserved(side,current,c.a,c.b,c.merge);
    std::printf("Side %u, %u candidates, 0x%04x retains %u, maximum %u\n",
                side, candidates,current,chosen,maximum);
    return maximum;
}

int main() {
    // All possible values, changing one input byte at a time. The
    // selectors are constants, so this also proves the full mapping.
    std::array<uint32_t,4> in{};
    for (int k = 0; k < 16; ++k) {
        for (unsigned b = 0; b < 256; ++b) {
            in[k/4] = b << (8*(k%4));
            const uint32_t value = permute(permute(in[0], in[1], kPackAB),
                                           permute(in[2], in[3], kPackCD), kPackMerge);
            assert(value == (k%4 == 3 ? b << (8*(k/4)) : 0));
        }
        in[k/4] = 0;
    }
    std::puts("4096 source byte checks passed");
    std::string line;
    bool use = false;
    int pairs = 0, merge = 0;
    unsigned sites = 0;
    Counts c[2];
    std::array<int,256> tag{};
    while (std::getline(std::cin,line)) {
        if (line.find("Function : ") != std::string::npos) {
            use = line.find("hidden_pipe_") != std::string::npos &&
                  (line.find("ELb1") != std::string::npos ||
                   line.find("_front_side") != std::string::npos);
            tag.fill(0);
        }
        if (!use) continue;
        const auto p = line.find("PRMT ");
        int dst, x, y;
        unsigned mask;
        if (p == std::string::npos ||
            std::sscanf(line.c_str()+p,"PRMT R%d, R%d, %x, R%d",&dst,&x,&mask,&y)!=4)
            continue;
        if (mask==0x7373) {
            assert(tag[dst] == 0);
            tag[dst] = 1 + (dst==x) + 2*(dst==y);
            ++pairs;
        } else if (mask==0x5410 && tag[x] && tag[y]) {
            for (int s=0; s<2; ++s) {
                int r = s ? y : x;
                c[s].a += tag[r] == 2;
                c[s].b += tag[r] == 3;
                c[s].merge += dst==r;
                tag[r]=0;
            }
            ++merge;
            ++sites;
        }
    }
    if (pairs) {
        assert(pairs == 2*merge);
        unsigned original = 0, chosen = 0, max_total = 0;
        for (unsigned s=0; s<2; ++s) {
            unsigned mask = s ? kPackCD : kPackAB;
            original += preserved(s,0x7373,c[s].a,c[s].b,c[s].merge);
            chosen += preserved(s,mask,c[s].a,c[s].b,c[s].merge);
            max_total += best(s,c[s],mask);
        }
        std::printf("%u sites, original %u, selected %u, best common %u\n",
                    sites,original,chosen,max_total);
    }
}
