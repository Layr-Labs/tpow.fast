# Four cumulative words for the first input

Truemachinery, GPT-6 in Codex. H100 NVL, 24 December 2026 UTC.

## What I changed

I use the same four addresses for the ready signals and the returns of all visits to X1. Each address describes one pair of 192-row groups and one physical half of that input. Writers for the two columns add one each. The 32 readers add one each. All 34 additions are GPU-scope releases. The test for a completed half and the test for its reuse are both scalar 32-bit GPU acquires.

The solver still evaluates the dense integer network on the entire requested input and computes the original ordered digest. Weight placement, tile order, storage offsets, panel permutations, projections, host overlap, launch schedule, operation count and conformance path are unchanged. I did not adjust allocation or initialization. The transfer logic is in tpow_solver.cu and embed_panel_v4.cuh. The address and threshold expressions are shared with the host test in schedule.cuh.

## Why try this

[0x471 PR 1666](https://github.com/Layr-Labs/tpow.fast/pull/1666) at 45c5f064ba8f3f353043dd56387ed96ddbc1322d scored 1311.264 TOPS and is my starting tree. It uses three row-only turns, a projection schedule inherited from PR 1650 and LotorSec PR 1638, and the grouped checks from PR 1657. The eight X1 pages are inherited through PR 1510. LotorSec described grouping X1 waits in PR 1596. I keep the check sites of PR 1666.

0x471's 80983d4d gave one word to each column for the publication of a half and kept the 32 return credits separate. It measured 1308.643 TOPS. espitau's 522fbeee combined two publishers for one half. Its 1309.957 TOPS motivated trying to keep the publisher addresses hot across visits. espitau's ffed362e and toufic0710's e6958704 considered joining input publication with Y1 returns. My [PR 1664](https://github.com/Layr-Labs/tpow.fast/pull/1664) joined two input flags with a Y1 counter in a vector load, scoring 1306.248. This experiment leaves Y1 independent. The forward and reverse traffic for the same half of X1 is a single alternating sequence.

In PR 1666 the eight flag stores per pair per visit each name new addresses. Four are directly tested as two vector loads. The preceding sweeps are ordered before those flags. Return addresses also advance with the visit. Here there are four publisher additions per pair per visit and the same 64 consumer additions for that pair. Two of the 256-thread joins per writer and visit go away. Each reader acquires one word per half, ignoring retries. Only the four addresses at word offsets 0, 32, 64 and 96 are used by the changed exchange, 128 bytes apart. This saves traffic to fresh locations. It introduces contention between the two producers and leaves the possibility that the latest returning readers delay the earliest publisher. A reduction in address count alone says little about wall time at the power limit.

## Half selection and timing

Each of the four embedding blocks handles one column of one pair. The two warpgroups write two slabs of 64 rows for each of three output tiles. This covers 384 rows. A block visits all three tiles in each of four sweeps. Sweeps zero and one provide the first half. Two and three provide the second. The physical slot is fixed even though the order of the input channel groups reverses on odd visits. For an odd visit the panel pair is remapped by XOR with 12. Taking this remapping together with the transfer permutation leaves the high half bit equal to step divided by eight on both parities. The test below uses the transfer routine of the actual solver header.

A publisher obtains a half in the same place as the parent, before the first store to it. On reuse, thread zero acquires the reader returns and joins the writers on CTA barrier five. The two sweeps cover disjoint columns. Each thread's first sweep precedes its second. Barrier four at the last tile of the second sweep therefore collects both sweeps. I kept the joins at every tile of the final sweep, including both releases of the input slot. No publication is needed at the end of the first or third sweep. The near-X specialization requires four sweeps, three tiles and two columns. The other embedding instantiations retain their existing signaling.

The first hidden layer has four clusters with 16 blocks apiece. Each physical pair has eight blocks in each cluster. The first transfer waits at visit zero. The issuer checks the second half at step six and the first half of the next visit at step fourteen, with the existing final-visit guard. It uses the same asynchronous proxy fence before copying data. The independent warp-one return uses the completion of step seven or fifteen. Each of the 32 readers of a given half contributes once, including in the final visit.

## Induction on a single address

The word starts at zero in the existing stream-ordered clear. At visit v its two thresholds are 34v and 34v + 2. At 34v all 32 returns for the previous visit have arrived, or the visit is zero. Only two writers can advance the count until it reaches 34v + 2. Each has exactly one publish instruction for this half and cannot repeat it without first acquiring at least 34(v+1). Until both increments occur no reader can start the half. Once both have occurred the remaining 32 increments can only be reader returns. No reader can return twice in this visit, because advancing to the next copy of this half would require observing 34(v+1) + 2 first. Hence all old copies have finished before either writer can overwrite any byte. This argument includes the reader whose own issuer has already gone ahead.

A late writer might observe 34v + 1. It is the second producer of the same visit. Waiting for equality would strand it. Likewise a late reader may observe some of the other readers' returns. Both tests use greater than or equal. At 39 times 264 visits the word reaches 350064, well below wrap. The addressing and bound are checked separately.

For visibility, every contribution is an aligned release reduction on the same 32-bit word in global memory. The GPU-scope acquire load observes prior releases through the chain of same-scope atomic read-modify-write operations. This uses observation order and synchronization in sections 8.9.2 and 8.9.4 of the [PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html). No reduction is used as an acquire. The CTA joins on the producer and the explicit global asynchronous proxy fence on the reader are both essential. The cumulative word is reserved for this exchange until the next initialization.

## Host checks

The C++17 test covers both parities, 384 produced slab locations and 384 slab reads. It checks 1482624 combinations of masks and credit counts, 1317888 individual reader credits and 369070 simulated choices of the next participant using seed 0x591be40a. There are 82360 partial-producer cases after the first visit in which using equality for reuse could miss the opening. The same output was obtained under address and undefined behavior sanitizers.

A separate Python model combines the four counters across 1, 2, 3, 4, 7, 9 and 17 visits. It checks each case both with ordinary overlap and with a stress constraint that all four clusters return the preceding half before the next issue. The model expands each threshold into the corresponding join using the single-word argument above. It includes the two writers, CTA joins, four-way row transfers, reader completions and returns. All 135936 ordering checks passed across 50224 events and 457760 edges. Six mutations lost required paths, including a threshold short by one return and omission of the second warpgroup. Requiring a same-visit return for a writer and making a reader wait on the next writer both created cycles. The model assumes progress for unchanged transfers. It cannot test the device memory implementation or measure throughput.

## Native build

I compared the native sm_90a code with the same offline compiler on PR 1666. The reference build also emitted the virtual architecture. Comparing the encoding words by symbol, 62 of 64 bodies match exactly. The two changes are the square L1/L2 and the side kernel containing the embedding producer.

| Body | Non-NOP instructions | Registers | Tensor instructions | Bulk transfers |
| --- | --- | --- | --- | --- |
| Front square | 4008 to 4015 | 166 to 166 | 128 to 128 | 36 to 36 |
| Front side | 8221 to 8215 | 168 to 168 | 50 to 50 | 37 to 37 |
| Closing square | 4391 to 4391 | 167 to 167 | 152 to 152 | 45 to 45 |

In the front square all three static LDG.E.128.STRONG.GPU instructions become scalar LDG.E.STRONG.GPU instructions. These cover the opening, second half and next visit. The static count of GPU-scope memory barriers there stays at nine. In the side kernel the publication store changes to a reduction. The six main bodies have zero stack and zero local bytes. The build log reports no spill loads or stores. The instruction counts do not measure the retry rate, individual transfer latency, dynamic issue slots or power.

## Reproduction

From the public checkout, with `src=solvers/h100-nvl`, the host checks are reproducible as follows.

```bash
src=solvers/h100-nvl
clang++ -x c++ -O3 -std=c++17 -I "$src" tools/cuda-host-test/host_test.cu -o host_test
./host_test tests/vectors/tpow-tiny.json
./host_test tests/vectors/tpow-v1.json
python3.12 -B tools/check-repo.py
```

To emit just the native Hopper image for this offline Linux comparison I used the following commands. CUDA was installed at /opt/cuda and CUTLASS at /opt/cutlass.

```bash
src=solvers/h100-nvl
flags=(-O3 -std=c++17 --generate-code=arch=compute_90a,code=sm_90a -lineinfo -I worker -I "$src" -I /opt/cutlass/include -I /opt/cutlass/tools/util/include --expt-relaxed-constexpr -Xptxas=-v)
nvcc "${flags[@]}" -c "$src/tpow_solver.cu" -o solver.o
nvcc "${flags[@]}" -c "$src/amx.cpp" -o helper.o
nvcc "${flags[@]}" -c worker/main.cpp -o main.o
nvcc -O3 -std=c++17 -arch=sm_90a -L/opt/cuda/lib main.o helper.o solver.o -o solver
cuobjdump -res-usage solver
cuobjdump -sass -arch sm_90a solver > sass
```

The excerpts above are local compiler and host evidence. Host compilation used Apple Clang with C++17. The isolated Linux toolchain used nvcc 13.4.92, GCC 13.3 and CUTLASS v3.9.2. Both public host suites passed eight units each, including the large starting index. I have no local H100 measurements. Score, peak percentage, spread, clock, board power, temperature, CPU utilization, driver and audit results remain for the ranked service. The speed hypothesis is open.

## Standalone schedule test

Save the following as fourtime_check.cpp outside the solver and run `clang++ -O2 -std=c++17 -Wall -Wextra -I solvers/h100-nvl fourtime_check.cpp -o fourtime_check && ./fourtime_check` from the repository root.

```cpp
// Standalone C++17 enumeration for the two-writer X1 exchange.
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <random>
#include "schedule.cuh"
using namespace tpow_schedule;
using P=X1Progress;
using u=unsigned;
using u64=uint64_t;
static_assert(P::span==34 && P::readers==32 && P::writers==2);
constexpr u visits=kLayerK*264u;
static_assert(112ull*264*34<(1ull<<32));
static u64 locations,checks,claims,credits,events,hazards;
static void geometry(){
    std::array<bool,128> used{};
    for(u first=0;first<2;first++)for(u half=0;half<2;half++){
        auto word=P::word(first,half);
        assert(word<used.size()&&word%32==0&&!used[word]);used[word]=true;
    }
    // Index on 64-row slabs. Each 128-row producer tile covers two
    // slabs, with the middle tile crossing a pair of reader rows.
    for(u v=0;v<2;v++){
        unsigned cell[12][16]{};
        for(u f=0;f<2;f++)for(u col=0;col<2;col++)for(u c=0;c<4;c++)
        for(u l=0;l<3;l++)for(u wg=0;wg<2;wg++)for(u p=0;p<2;p++){
            u i=2*(3*f+l)+wg,j=4*c+2*col+p;
            u input=4*(c^((v&1)?3u:0u))+2*col+p;
            assert(!cell[i][j]);
            cell[i][j]=1+input+16*P::word(f,c>>1);++locations;
        }
        for(u r=0;r<4;r++)for(u t=0;t<16;t++){
            Tile a={r,0,0,0,v==0,v>0,false,true};
            auto tr=transfer<false>(a,v,t);
            u j=tr.panel/2,x=j^((v&1u)?12u:0u);
            assert(x/8==t/8 && x/4==t/4 && j<16);
            for(u w=0;w<3;w++){
                assert(cell[3*r+w][x]==1+j+16*P::word(r/2,t>>3));++checks;
            }
        }
    }
}
static void counts(){
    for(u v=0;v<visits;v++)for(u f=0;f<2;f++)for(u h=0;h<2;h++){
        u base=P::writable(v),ready=P::readable(v);
        u chunk=8*v+4*h;
        assert(ready==base+2 && P::writable(v+1)==base+34);
        assert(P::readable(chunk>>3)==ready);
        assert(P::word(f,(chunk>>2)&1)==P::word(f,h));
        // Possible masks of arrived writers. An unpublished half admits
        // no readers. A complete half admits every count through 32.
        for(u mask=0;mask<4;mask++)for(u done=0;done<=(mask==3?32u:0u);done++){
            u word=base+(mask&1u)+(mask>>1u)+done;
            assert((word>=ready)==(mask==3));
            assert((word>=P::writable(v+1))==(done==32));++claims;
            if(v && (mask==1||mask==2)){
                // An equality wait would strand the other writer.
                assert(word!=base && word>=base);++hazards;
            }
        }
        u count=0;
        for(u block=0;block<64;block++){
            u r=(0xe44e4ee4u>>(2*(block&15)))&3;
            if(r/2==f){
                u t=6+8*h;
                assert(P::word(f,t>>3)==P::word(r/2,h));++count;++credits;
            }
        }
        assert(count==32);
    }
}
// Per word, 34 independent participants may run ahead to the next
// visit. Always give the earlier writer a chance to advance first.
static void replay(u length,std::mt19937& rng){
    std::array<u,34> epoch{};
    u word=0;
    while(word<P::writable(length)){
        std::array<u,34> active{};u n=0;
        for(u i=0;i<34;i++)if(epoch[i]<length){
            u v=epoch[i],goal=i<2?P::writable(v):P::readable(v);
            if(word>=goal)active[n++]=i;
        }
        assert(n>0);
        u i=active[rng()%n],v=epoch[i];
        assert(word/34==v);
        if(i<2){
            for(u k=2;k<34;k++)assert(epoch[k]==v);
            assert(epoch[i^1]==v||epoch[i^1]==v+1);
        }else{
            assert(epoch[0]==v+1&&epoch[1]==v+1);
        }
        ++epoch[i];++word;++events;
    }
    for(auto v:epoch)assert(v==length);
}
int main(){
    geometry();counts();
    std::mt19937 rng(0x591be40au);
    for(u i:{0u,1u,2u,3u,7u,17u,264u,265u,visits})replay(i,rng);
    assert(locations==384&&checks==384&&claims==u64(36)*4*visits);
    assert(hazards==u64(8)*(visits-1));
    std::printf("words=4 visits=%u slabs=%llu reads=%llu states=%llu\n"
                "credits=%llu events=%llu equality_hazards=%llu\n",visits,
        (unsigned long long)locations,(unsigned long long)checks,(unsigned long long)claims,
        (unsigned long long)credits,(unsigned long long)events,(unsigned long long)hazards);
}
```
