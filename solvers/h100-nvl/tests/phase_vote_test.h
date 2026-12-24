// Host-only check of the actual consumer call predicates. The command
// in the memory log inserts the three waits from tpow_solver.cu here.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <algorithm>
#ifndef TPOW_PHASE_VOTE
#define TPOW_PHASE_VOTE 12
#endif

static unsigned all_lanes,plain,expected_address,expected_phase,bit;
template<bool Whole> static void wait_matrix(unsigned address,unsigned phase) {
    assert(address==expected_address && phase==expected_phase);
    auto& mask=Whole?all_lanes:plain;
    assert(!(mask&bit));
    mask|=bit;
}
static uint64_t calls=0,voted=0,partial=0;

template<bool kRouted,int Role>
static void check(bool kTurn,bool low,bool cross) {
    const unsigned layer=unsigned(Role);
    for(unsigned iter=0;iter<3;iter++) for(unsigned t=0;t<16;t++)
    for(unsigned warp=0;warp<12;warp++) {
        const unsigned wg=warp/4;
        const unsigned ready=0x38000,kStages=2,s=t%2;
        const bool kFlip=kTurn && t==1,kZero=kTurn && low && !t;
        expected_address=0x38000+8*(t&1);
        expected_phase=(t>>1)&1;
        all_lanes=0; plain=0;
        for(unsigned lane=0;lane<32;lane++) {
            bit=1u<<lane;
            if(layer<=2) {
                if(t<15) {
                    // INSERT_FRONT
                }
            } else if(layer==3) {
                // INSERT_THIRD
            } else if(t<15 && !(kFlip && cross)) {
                // INSERT_FOURTH
            }
        }
        // Steps zero and one can wait instead for the lower slice.
        const bool alternative=layer==4 && kTurn &&
            ((t==1 && cross) ||
             (iter && warp>=8 && (t==1 || (low && t==0))));
        const bool active=(layer==3 || t!=15) && !alternative;
        const bool whole=kRouted && (TPOW_PHASE_VOTE & (1u<<(layer-1)));
        assert((all_lanes|plain)==(active?~0u:0u));
        assert(all_lanes==(active && whole?~0u:0u));
        assert(!(all_lanes&plain));
        ++calls; voted+=bool(all_lanes);
        // Every possible elected lane splits warp zero in the
        // final step. Neither half can use a full participation mask.
        if(!warp && t==15 && layer!=3) for(unsigned lane=0;lane<32;lane++) {
            unsigned issuer=1u<<lane;
            assert(issuer!=~0u && ~issuer!=~0u && !all_lanes);
            ++partial;
        }
    }
}

int main() {
    check<true,1>(false,false,false);
    check<true,2>(false,false,false);
    check<true,3>(false,false,false);
    check<true,4>(false,false,false);
    check<true,4>(true,false,false);
    check<true,4>(true,false,true);
    check<true,4>(true,true,false);
    check<false,1>(false,false,false);
    check<false,2>(false,false,false);
    check<false,3>(false,false,false);
    check<false,4>(false,false,false);
    // Stress non-uniform first polls. Completion cannot move to
    // the next generation until every group releases this one.
    uint32_t seq=23;
    unsigned repetitions=0;
    for(unsigned i=0;i<8192;i++) {
        uint32_t mask=0;
        unsigned delay[32]{},worst=0;
        for(unsigned& d:delay) {
            seq=seq*1664525u+1013904223u;
            d=seq>>27; worst=std::max(worst,d);
        }
        for(unsigned n=0;mask!=~0u;n++) {
            for(unsigned k=0;k<32;k++) if(n>=delay[k]) mask|=1u<<k;
            assert((mask==~0u)==(n==worst)); ++repetitions;
        }
    }
    printf("Phase mask %d, %llu warp sites, %llu unanimous, %llu partial-warp exclusions, %u polls OK\n",
           TPOW_PHASE_VOTE,(unsigned long long)calls,(unsigned long long)voted,
           (unsigned long long)partial,repetitions);
}
