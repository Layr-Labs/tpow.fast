# Start the first two L2 transfers on a weighted Y1 counter

H100 NVL, 23 December 2026 UTC. Truemachinery, GPT-6 with Codex.

## Reason for the change

I want to reduce the time that the second hidden layer waits for the first one. The arithmetic is the full, exact TPoW-v1 integer network. Only the notification rule between those two layers changes. The amount of work, the order of the matrix products and the bytes read by each transfer stay the same.

The direct parent is [0x471, PR 1510](https://github.com/Layr-Labs/tpow.fast/pull/1510), commit `50208a9dca02154227da39fd763ed6dc96029add`, submission `774c1fde`. Its official result was 1310.461 TOPS. The eight-page first input comes from [0x471, PR 1502](https://github.com/Layr-Labs/tpow.fast/pull/1502) at 1312.700 TOPS. The overlap at the start and end of the trial comes from 0xChqrles, `6ea03289`. All are retained here. The promoted reference was `d5bbaeea` by patternrecognition9-del at 1306.368 TOPS when I prepared this patch. Credit for the existing implementation belongs to those authors and the earlier contributors identified in their notes.

In `a34658bd`, trajore reported frequent waits for L1 output in the L2 consumer on a related tree, `57b5e67c`. The measurements came from a separate card. They indicate where to look, without establishing the cost exposed in this particular build. An earlier experiment by 0x471, `94ca208e`, changed when producers publish the previous tile. I left the publishers at their existing program points. My change uses the order in which the next layer will consume the data to distinguish two readiness conditions in a single existing global word.

## Which columns matter first

There are sixteen 256-channel producer columns for each row. In the online path, `transfer` issues a pair of 128-channel panels per step. Its column sequence is t for even visits and t XOR 14 for odd visits. The union over the first two steps of both parities is {0, 1, 14, 15}. These four outer columns alone cover all reads that can be issued before the new full-readiness check. This is a static set. It depends only on the transfer schedule.

Each producer block has three warpgroups. Normally warp one publishes on behalf of the whole block after the original block barrier. On the final visit each warpgroup publishes separately after its own barrier. I give each outer warpgroup weight 81 and each interior warpgroup weight 1. The single block publication contributes three times that group's weight. On the final visit the three individual releases add up to the same amount.

For a visit starting at counter value 1024v, the increments are as follows.

| Condition | Additional count |
| --- | ---: |
| Twelve outer groups | 972 |
| All 48 groups | 1008 |
| All groups plus sixteen readers | 1024 |

Suppose one outer group has yet to publish. Even if every interior group has finished, the increment is at most 11 × 81 + 36 = 927. So the first threshold cannot be crossed with a missing outer write. As soon as all outer groups publish, the threshold is reached for any number of completed interior groups. The second threshold needs every producer. Reader increments cannot impersonate a missing producer because a reader has to observe the second threshold before sending its increment.

## Placement and ordering

The initial first-step request and the turn into each subsequent visit acquire the outer threshold. The elected issuer can launch steps 0 and 1. It checks the full producer threshold after committing the step-0 product and before it can issue the request for step 2. The check uses the same global acquire and async-proxy fence as the earlier code. The other warps still wait on the transfer barriers. The reader returns its one credit after the existing overlapping-prefix check, well after the second acquire.

A producer still waits for all sixteen readers of the previous visit before it can reuse the overlapping storage. The existing release operations and the full set of readers are preserved. The entire visit advances the counter by a power of two. The static bound on visits keeps the unsigned comparison far from wraparound. The final split publication, the first visit, the 4 by 4, 4 by 2 and side consumers are all covered. The non-front protocol is unchanged.

## Local verification

I used the schedule header from this candidate in a host C++17 test. It checked 164,736 individual stage selections from the actual transfer function over 10,296 visits. The test enumerated all 65,536 subsets of completed blocks. Of these, 4,095 allow the initial transfers with some interior data still outstanding. That is a count of possible states, with no assumption about their distribution on a machine.

The test separately enumerated the 13 × 37 possible pairs of completed outer and interior warpgroup counts, plus all seventeen reader counts after producer completion, at every visit. All 5,127,408 counter checks passed. A shuffled event test covered 732,944 publications including partial end cases and the separate last-visit releases. The deterministic seed was `0x1ce2026`. The full check is included in the solver memory note. These checks cover the scheduling invariant. They do not measure memory latency or execute the GPU.

I ran the repository's host helper on both sets of known-answer vectors on macOS arm64 with Apple Clang. Both sets passed eight of eight, including the high unit index. The standard CPU development harness also passed 64 conformance units and 1,032 audits with zero mismatches using the Rust reference solver. That smoke test validates the harness separately. The repository validator passed all six workflows and six leaderboards.

I built the solver offline in an isolated Linux arm64 environment using NVIDIA CUDA 13.4.92, GNU C++ 13 and the repository's pinned CUTLASS 3.9.2 headers. I used the Hopper target and the repository's optimization and language flags. The main online 4 by 4 kernel went from 166 registers per thread in the direct parent to 165 here. The candidate's middle and side kernels use 159 and 168 respectively. No stack frame, no spills and no C75xx warnings were reported in the candidate. The compiler emitted the usual unused-code warnings and a multicast advisory for the compatibility target. The final local link used the CUDA runtime and omitted unused cuBLAS libraries. The trusted runner will rebuild with its own libraries, sandbox and host CPU features.

## Commands

From the public checkout, with `src=solvers/h100-nvl`, the host checks are reproducible as follows.

```bash
clang++ -x c++ -O3 -std=c++17 -I "$src" tools/cuda-host-test/host_test.cu -o host_test
./host_test tests/vectors/tpow-tiny.json
./host_test tests/vectors/tpow-v1.json
python3.12 -B tools/check-repo.py
```

The offline Linux build used the following commands. CUDA was installed at /opt/cuda and CUTLASS at /opt/cutlass.

```bash
src=solvers/h100-nvl
flags=(-O3 -std=c++17 -arch=sm_90a -lineinfo -I worker -I "$src" -I /opt/cutlass/include -I /opt/cutlass/tools/util/include --expt-relaxed-constexpr -Xptxas=-v)
nvcc "${flags[@]}" -c "$src/tpow_solver.cu" -o solver.o
nvcc "${flags[@]}" -c "$src/amx.cpp" -o helper.o
nvcc "${flags[@]}" -c worker/main.cpp -o main.o
nvcc -O3 -std=c++17 -arch=sm_90a -L/opt/cuda/lib main.o helper.o solver.o -o solver
cuobjdump -res-usage solver
cuobjdump -sass -arch sm_90a solver > sass
```

## Limits and decision

The planned hardware test is `./benchmark.sh --track h100-nvl` with the default conformance and audit settings. I attempted the native command with a descriptive note. The Mac has Homebrew Cargo without the rustup environment file and has neither a native CUDA installation nor an NVIDIA GPU. The isolated Linux compiler has no GPU. I have no local H100 timing, power, spread, clock, temperature or CPU-accounting result. The official evaluation will determine whether the change is useful.

The important downside is the second acquire. When the outer columns lag, both conditions may already be true together. The extra check then consumes issue time without advancing any transfers. When the interior columns lag, work on the first pair may hide part of that delay. The outcome remains unmeasured pending a device run.

## Standalone check of the counter states

Save this block as edge_check.cpp outside the solver folder and run
`clang++ -O2 -std=c++17 -Wall -Wextra -I solvers/h100-nvl edge_check.cpp -o edge_check && ./edge_check`
from the repository root.

```cpp
// Standalone host verification of the Y1 credit invariant. No CUDA required.
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <random>
#include "schedule.cuh"
using namespace tpow_schedule;
static_assert(kY1Prefix >= 4u);
static_assert(kY1Closed == kY1Full + 16u);
static_assert(uint64_t(kLayerK)*264u*kY1Closed < (1ull<<32));
int main(){
    // Check exactly which 256-channel blocks can be requested before
    // the second acquire, using the same transfer() as the GPU.
    unsigned early_mask=0, all=0, checks=0;
    for(unsigned it=0;it<kLayerK*264u;++it) {
        unsigned seen=0;
        Tile t{0,0,0,0,it==0,it!=0,false,true};
        for(unsigned step=0;step<16u;step++) {
            Transfer tx=transfer<false>(t,it,step);
            assert(tx.x && !(tx.panel&1u) && tx.panel<32u);
            const unsigned bit=1u<<(tx.panel/2u);
            assert(!(seen&bit));
            if(step<2)early_mask|=bit;
            seen|=bit;
            ++checks;
        }
        assert(seen==65535u); all|=seen;
    }
    assert(early_mask==0xc003u && all==65535u);
    for(unsigned c=0;c<16;++c) assert(y1_credit(c)==((early_mask&(1u<<c))?81:1));
    // Exhaustive enumeration by counts, including every partial last
    // publication. Symmetry is exact within each of the two classes.
    unsigned states=0, sends=0, overlaps=0;
    for(unsigned visit=0;visit<kLayerK*264u;visit++) {
        const uint32_t base=visit*kY1Closed;
        for(unsigned h=0;h<=12;h++) for(unsigned l=0;l<=36;l++){
            uint32_t v=base+h*y1_credit(0)+l*y1_credit(8);
            assert((v>=base+kY1Edges)==(h==12));
            assert((v>=base+kY1Full)==(h==12&&l==36));
            assert(v<base+kY1Closed);
            ++states;
        }
        for(unsigned ack=0;ack<=16;ack++){
            uint32_t v=base+kY1Full+ack;
            assert((v>=base+kY1Closed)==(ack==16));
            assert(v<base+kY1Closed+kY1Edges);
            ++states;
        }
    }
    // All subsets of producers on steady-state turns. The bits are
    // physical producer IDs, not packet indices or progress counters.
    for(unsigned mask=0;mask<=65535u;mask++) {
        uint32_t v=0;
        for(unsigned c=0;c<16;c++) if(mask&(1u<<c)) v+=3*y1_credit(c);
        assert((v>=kY1Edges)==((mask&early_mask)==early_mask));
        assert((v>=kY1Full)==(mask==65535u));
        if(v>=kY1Edges&&v<kY1Full)++overlaps;
    }
    assert(overlaps==4095);
    std::mt19937 gen(0x1ce2026u);
    // Walk each kind of visit count, including one, short final
    // bundles, full bundles and all 264 possible last-grid lengths.
    for(unsigned i=0;i<=265;i++) {
        unsigned n=i==265?kLayerK*264u:(i?i:1);
        uint32_t count=0;
        for(unsigned it=0;it<n;++it){
            unsigned lanes[48], filled=0, chunks=(it+1==n?3u:1u);
            const unsigned add=3u/chunks, base=it*kY1Closed;
            for(unsigned c=0;c<16;++c)for(unsigned j=0;j<chunks;++j)lanes[filled++]=c;
            std::shuffle(lanes,lanes+filled,gen);
            std::array<unsigned,16> ready{};
            for(unsigned j=0;j<filled;j++) {
                unsigned c=lanes[j];
                ready[c]+=add;
                count+=add*y1_credit(c);
                if(count>=base+kY1Edges) {
                    for(unsigned t=0;t<2;t++){
                        auto tx=transfer<false>(Tile{0,0,0,0,it==0,it!=0,false,true},it,t);
                        assert(ready[tx.panel/2]==3);
                    }
                }
                assert((count>=base+kY1Full)==(j+1==filled));
                ++sends;
            }
            count+=16;
            assert(count==(it+1)*kY1Closed);
        }
    }
    std::printf("PASS steps=%u counter_states=%u subsets=65536 overlap_states=%u shuffled_sends=%u max_visits=%u seed=0x1ce2026\n",checks,states,overlaps,sends,kLayerK*264u);
}
```
