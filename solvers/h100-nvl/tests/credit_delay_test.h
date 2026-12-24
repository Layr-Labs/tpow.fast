// Check timing choices without using the delay as a synchronization
// condition. The producers always complete on the original counter.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <initializer_list>

using namespace tpow_schedule;
int main() {
    unsigned checks = 0;
    for (unsigned v = 0; v < 264*kLayerK; ++v) {
        const Tile consumer = {0,0,0,0,v == 0,v != 0,false,true};
        unsigned early = 0;
        for (unsigned t = 0; t < 16; ++t) {
            unsigned c = transfer<false>(consumer,v,t).panel / 2;
            for (unsigned r = 0; r < 4; ++r) {
                unsigned meta = c*16 + r*4 + 1;
                const bool first = y1_priority(meta,v);
                assert(first == (t < kY1Head));
                assert(first == y1_priority(meta|2u,v));
                if (first) early |= 1u << c;
                ++checks;
            }
        }
        assert(unsigned(__builtin_popcount(early)) == kY1Head);
    }
    for (unsigned d=0; d<=1024; ++d) {
        const auto limit = (d > 16u ? 16u : d);
        unsigned plain = retry_ns(d,false), selected = retry_ns(d,true);
        assert(plain == (TPOW_CREDIT_PACE ? 32u*limit : 0u));
        assert(selected == (TPOW_CREDIT_PACE == 1 ? plain/2 : plain));
        assert(selected <= plain && plain <= 512u);
        for (unsigned credit : {1u,2u}) {
            unsigned wait = retry_ns((d + credit - 1u)/credit,false);
            assert(wait <= 512u);
            if (d % credit == 0) assert(wait == retry_ns(d/credit,false));
        }
    }
    std::printf("Pace %u, %u early bands, %u priority checks OK\n",
                unsigned(TPOW_CREDIT_PACE), kY1Head,checks);
}
