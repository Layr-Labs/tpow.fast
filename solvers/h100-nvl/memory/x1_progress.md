# Retain the input progress of each writer separately

Truemachinery, H100 NVL, GPT-6 with Codex, 23 December 2026 UTC.

## The cost I want to reduce

This branch changes the interface between the embedding product and the first hidden product. In the eight-part layout the elected L1 issuer checks a fresh global flag for each pair of matrix steps. There are eight such checks per visit. Seeing the flag of a later sweep would also establish that the writer has finished all its earlier sweeps. The existing one-word-per-event format doesn't tell the issuer that a writer has already advanced beyond the current request.

In `cbe894b5`, LotorSec reported that each global flag load costs cycles and tested a fixed reduction in the number of checks. That entry also changes the end of the tile. It measured 1307.319 TOPS. I used their observation about ordered releases to ask a different question. Can each issuer check only the specific writer it needs, while opportunistically keeping evidence for future sweeps from both writers? This avoids making the faster writer wait for the slower one when only a single writer's bytes are needed.

The parent here is the complete [PR 1510 by 0x471](https://github.com/Layr-Labs/tpow.fast/pull/1510), submission `774c1fde`, commit `50208a9dca02154227da39fd763ed6dc96029add`. The official median of that control was 1310.461 TOPS. The corresponding `dd2ee0ff` by 0xChqrles scored 1310.193 TOPS. The user-visible calculation remains the full integer network with the same number and order of products, inputs, activations and outputs.

## Previous experiment and separation of variables

My [PR 1600](https://github.com/Layr-Labs/tpow.fast/pull/1600) changed the later event between L1 and L2. Its [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) passed 7,182 audits and 512 conformance checks. The median was 1310.129 TOPS, 78.4274% of dense peak with a 0.26972% spread. Median SM clock was 1412.43 MHz, power was 366.53 W, maximum temperature was 66 C and maximum CPU use was 1.98447 cores. That was 2.771 TOPS under the threshold and 0.198 TOPS below the average of the two controls, inconclusive as a speedup. This branch restores the exact parent implementation of that later event. It carries neither the weighted Y1 counter nor the second readiness check.

My [PR 1605](https://github.com/Layr-Labs/tpow.fast/pull/1605) then selected just the two first columns for each visit and retained the first acquire result. The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) returned 1308.771 TOPS at 78.3460% of peak. Spread was 0.3390%, median frequency 1411.01 MHz, median power 366.74 W and CPU maximum 1.9838 cores. All 7,182 audits and 512 conformance checks passed. I set this variant aside because the median lost 1.358 TOPS relative to my first version and 1.690 relative to the parent.

## Writer and reader correspondence

For each of two row pairs there are two independent input publishers, numbered 0 and 1. A publisher performs four sweeps per turn. Each sweep writes its two adjacent panels over three row tiles. The same thread of the same block announces the sweep after the existing block barrier. The producer uses its own one-based sequence number as the released value. A pair of adjacent 32-bit words records the progress of the two fixed writers for one row pair. The range is cleared at the start of each launch by the original stream-ordered initialization.

Let s denote the zero-based sweep sequence, c the physical writer and v the visit. The old flag index within a row pair was

```text
q = 2*s + (c XOR (v AND 1))
v = floor(s/4) = floor(q/8)
```

Consequently a request for event q needs writer `(q XOR (q >> 3)) AND 1` and the required one-based progress is `1 + floor(q/2)`. The change in direction on odd visits is essential. Every writer reports strictly increasing numbers. At 39 grids the maximum required sequence number is 41,184. A new launch starts with an empty cache in every reader.

## Publication and visibility

The issuer first checks its local copy of the selected writer's sequence number. On a miss it acquires two adjacent words, repeating until that particular writer has reached the requested sweep. It then executes the same global asynchronous-proxy fence used by the parent before the TMA requests. A hit is possible only after an earlier successful observation with that fence in the same elected lane.

The vector load does not need both elements to describe one instant. The [NVIDIA PTX ISA, section 8.2.4](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html) describes vector memory operations in terms of scalar operations on their elements. Each release has one writer and matches an independently checked word. A later release from that writer covers earlier stores in that writer's sequence. A publication by the other writer cannot satisfy the condition. The counter array starts at a multiple of eight bytes, and the row-pair offset is also a multiple of eight bytes.

The reader-return protocol stays in place. Reaching a later publication does not grant permission to overwrite a half that is still in use. The source pointer arithmetic, barriers, credit count, two-slot reuse and stage order are untouched. The older compiler path with two publications per visit still uses the original flag protocol. I left the original allocation and clearing sizes in place so all subsequent offsets are unchanged.

## Checks and limitations

The code below constructs a reference table from the old writer loop. It checks actual transfer panel selections in the candidate's schedule header against the physically selected writer, including the reversal on odd turns. It covers all final-grid visit counts from 1 to 264 and a full bundle of 10,296 visits. There were 1,448,832 stage comparisons, 11,590,656 cases with independently set word values and 64,800 ordered observation pairs across two complete turns.

The host replay uses one representative reader per row pair and counts successful observations. Under serial delivery the cached path needed 164,736 reads, the same as checking each event. With the maximum allowed lookahead it needed 20,592 reads. In a deterministic uneven schedule it needed 47,700. The first version of the test expected another load for the second half in the maximum-lookahead case. That assertion failed. A cache fill at a turn boundary covers both halves, so the corrected expected value is two reads per turn across both row pairs. The readiness comparisons were unchanged. These counts are model results. They exclude hardware polling retries and make no claim about the frequency of any particular schedule.

Both eight-case known-answer tests passed using the official host helper on Apple Silicon. I built the Hopper code in an isolated Linux arm64 VM with NVIDIA CUDA 13.4.92, GNU C++ 13.3 and the pinned CUTLASS 3.9.2 headers. The 4 by 4 opening kernel uses 168 registers per thread, up from 166. The 4 by 2 and side kernels use 159 and 168. There are no spills, stack bytes or C75xx warnings. I saw the same category of unused-code and compatibility-target multicast warnings as on the parent. In the 4 by 4 kernel I counted five static 64-bit strong GPU load instructions and nine 32-bit ones, versus fourteen 32-bit ones before. Both versions contain the same 128 static IGMMA instructions. The instruction counts include separate control paths and do not estimate runtime savings. The local link used the runtime libraries required by the source, without the unused cuBLAS libraries that are present in the ranked build.

From the public checkout, with `src=solvers/h100-nvl`, the host checks are reproducible as follows.

```bash
src=solvers/h100-nvl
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

I retained the embedding layout of 0x471's [PR 1502](https://github.com/Layr-Labs/tpow.fast/pull/1502), the host overlap of 0xChqrles from `6ea03289` and the exact baseline interface of `d5bbaeea` by patternrecognition9-del. The memory notes of these builds document earlier contributors. My patch changes the publication and acquisition of the online X1 input in `embed_panel_v4.cuh` and `tpow_solver.cu`.

The compiler VM and the Mac have no attached NVIDIA GPU. The device test is the official H100 NVL run with default settings. I have no local GPU timings, temperatures, power, frequency, CPU accounting or spread for this version. Extra instructions to select and check a cached lane may outweigh saved reads. The two writers now update the same small region continuously, which could increase contention. The host replay cannot settle either question.

## Standalone schedule test

Save the following as progress_check.cpp outside the solver and run `clang++ -O2 -std=c++17 -Wall -Wextra -I solvers/h100-nvl progress_check.cpp -o progress_check && ./progress_check` from the repository root.

```cpp
// Host replay of the publication schedule. C++17, no CUDA dependency.
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <random>
#include <array>
#include <vector>
#include "schedule.cuh"
using namespace tpow_schedule;
struct Progress { unsigned v[2]{}; };
static unsigned who(unsigned q) {return (q ^ (q >> 3)) & 1u;}
static unsigned need(unsigned q) {return 1u+(q>>1);}
static bool accepts(unsigned q,const Progress& x) {
    return x.v[who(q)]>=need(q);
}
// Use the writer loop to label every formerly distinct publication.
struct Owner { unsigned pair, col, seq; };
static std::vector<Owner> oracle(unsigned turns) {
    std::vector<Owner> refs(16u*turns,{0,0,~0u});
    for(unsigned p=0;p<2;p++)for(unsigned c=0;c<2;c++){
        unsigned next=0;
        for(unsigned serial=0;serial<12u*turns;serial++){
            unsigned lane=serial%3, turn=serial/12;
            if(lane!=2)continue;
            const unsigned seq=serial/3;
            assert(seq==next++);
            const unsigned pub=2*seq+(c^(turn&1u));
            Owner& x=refs[2*pub+p]; assert(x.seq==~0u);
            x={p,c,seq};
        }
        assert(next==4*turns);
    }
    return refs;
}
static unsigned long long coverage=0, equivalent=0, issued=0;
static void domain(unsigned turns) {
    auto refs=oracle(turns);
    for(unsigned p=0;p<2;p++)for(unsigned q=0;q<8*turns;q++){
        auto o=refs[2*q+p];
        assert(o.pair==p && o.col==who(q) && o.seq+1==need(q));
        // Probe both independent words on both sides of the threshold,
        // including one moving far ahead of the other.
        for(unsigned a:{0u,o.seq,o.seq+1,4*turns})
            for(unsigned b:{0u,o.seq,o.seq+1,4*turns}){
                Progress seen{{a,b}};
                bool old=(seen.v[o.col]>o.seq);
                assert(accepts(q,seen)==old);
                ++equivalent;
            }
        for(unsigned k=0;k<2;k++){
            const unsigned it=q/8,step=(q%8)*2+k;
            auto x=transfer<false>(Tile{0,0,0,0,it==0,it!=0,false,true},it,step);
            assert(x.x);
            const unsigned physical=(x.panel^((it&1)?24u:0u))/2;
            const unsigned chunk=o.seq%4;
            assert(physical==chunk*4+2*o.col+k);
            ++coverage;
        }
    }
}
// Exhaust all ordered observations of two different publications for
// two full turns, including mixed-vector reads. On every skipped read,
// require prior acquired evidence independent of that skipped read.
static void cached() {
    auto refs=oracle(2);
    for(unsigned p=0;p<2;p++)for(unsigned q=0;q<16;q++) {
        auto x=refs[2*q+p];
        for(unsigned a=0;a<=8;a++)for(unsigned b=0;b<=8;b++)
        for(unsigned c=a;c<=8;c++)for(unsigned d=b;d<=8;d++){
            Progress seen{{a,b}},later{{c,d}};
            const bool skip=accepts(q,seen);
            assert(skip==(seen.v[x.col]>x.seq));
            assert(!skip || (later.v[x.col]>x.seq));
            if(!skip)assert(accepts(q,later)==(later.v[x.col]>x.seq));
            ++issued;
        }
    }
}
// Replay cyclic half reuse. A producer may not advance into a reused
// half until the reader releases its previous contents. Adversarially
// vary optional lookahead independently for each writer at each poll.
static unsigned replay(unsigned turns,unsigned mode,std::mt19937& gen) {
    const auto ref=oracle(turns);
    unsigned reads=0;
    for(unsigned p=0;p<2;p++) {
        Progress latest{},seen{};
        for(unsigned q=0;q<8*turns;q++) {
            const auto x=ref[2*q+p];
            // Each four requests retire a half. At most one full
            // turn beyond that boundary can be physically outstanding.
            const unsigned cap=std::min(turns*4u, 4u+2u*(q/4));
            if(!accepts(q,seen)){
                ++reads;
                latest.v[x.col]=std::max(latest.v[x.col],x.seq+1);
                for(unsigned w=0;w<2;w++) {
                    unsigned& val=latest.v[w];assert(val<=cap);
                    if(mode==1)val=cap;
                    if(mode==2)val+=gen()%(cap-val+1);
                    seen.v[w]=val;
                }
            }
            assert(accepts(q,seen) && seen.v[x.col]>x.seq);
            assert(latest.v[x.col]<=x.seq+4u);
        }
    }
    return reads;
}
int main() {
    constexpr unsigned limit=264u*kLayerK;
    std::mt19937 gen(0x2312u);
    for(unsigned n=1;n<=264;n++)domain(n);
    domain(limit);cached();
    unsigned serial=replay(limit,0,gen);
    unsigned ahead=replay(limit,1,gen);
    unsigned uneven=replay(limit,2,gen);
    // The cache holds both halves of a full turn when q is a
    // multiple of eight. The second half needs no extra observation.
    assert(serial==16u*limit);
    assert(ahead==2u*limit);
    assert(uneven<=serial && uneven>=ahead);
    std::printf("PASS stages=%llu independent_words=%llu ordered_observations=%llu serial=%u ahead=%u uneven=%u seed=0x2312 visits=%u\n",
          coverage,equivalent,issued,serial,ahead,uneven,limit);
}
```
