# Balance the first input at 40 KiB pitch with whole opening weights

2026-12-27. My [PR 2769](https://github.com/Layr-Labs/tpow.fast/pull/2769)
scored 1314.648 TOPS, just 0.126 above my paired side reads in PR 2263.
It passed all audits but did not earn promotion. Keep those full 32 KiB
multicasts for this comparison. The two changes below target the
inputs to the first and third layers. No new synchronization.

## First input

[PR 2166](https://github.com/Layr-Labs/tpow.fast/pull/2166) and
[PR 2489](https://github.com/Layr-Labs/tpow.fast/pull/2489) motivate
equal work for both input senders. I searched for a constant sector
pitch for six successive sectors of the same partition parity inside
one page. For the ten-sector solution, the eight bases are
0, 3, 129, 130, 256, 259, 385 and 386. XOR each base with the page
bit. Add 64 sectors to address the second panel of a pair.

Three groups of 64 rows write two sectors each. Their starts are
0, 20 and 40 sectors beyond the panel base, with another sector
10 steps after each start. Each of the two issuers now gathers three
4 KiB sectors in order at a 40 KiB pitch. Each sends 12 KiB to the
same multicast peers with one 3D map. The earlier two issuers used
16 and 8 KiB from separate 4D descriptors. Both layouts deliver
24 KiB per panel. The first layer input uses eight 2 MiB pages
instead of four. It needs no physical page remapping. The extra
translations and more dispersed addresses could offset any gain.

## Second layer output

[PR 2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) motivated
four pages per handle. Extend the direct signature buckets from my
PR 2227 to use four-bit patterns. This halves the sector spacing to
8 MiB and doubles the number of allocation handles approximately.
Retain the original validation, setup time limit and fallback.

## Local checks

On Apple Silicon, ran both eight-unit vector suites and the full
local-gpu command as in [front_whole.md](front_whole.md#reproduction).
Both suites passed. The native GPU command stopped at missing nvcc.
No local NVIDIA card or driver. Ran the same offline Linux ARM64
sm_90a cubin, disassembly and worker link commands as in those notes
on this source. An initial draft inserted the new depth branch
into the Y1 encoder too. Removed that duplicate after a compile
error and recompiled. CUDA 12.8.93 normalized disassembly still has
the same SHA-256 as 8079d9e, including the original main spill.
CUDA 13.4.92 with CUTLASS 3.9.2 linked with no spills. Opening main,
middle and side used 166, 163 and 168 registers respectively.

| CUDA 13 static instruction slots | Main | Middle | Side |
| --- | ---: | ---: | ---: |
| PR 2769 | 4160 | 1768 | 8432 |
| Four-page Y2 only (-DTPOW_X1_TEN=0) | 4160 | 1768 | 8432 |
| Balanced X1 only (-DTPOW_HOME_RUN=8u) | 4120 | 1768 | 8432 |
| Combined | 4120 | 1768 | 8424 |

Tested the extracted act_map body on the same host inputs as
[front4_home8.md](front4_home8.md). Compiled with clang++ -std=c++17
-O3, TPOW_HOME_OPT=1 and time limit disabled. Verified the handle
permutation and every majority bit independently. Counts below are
synthetic page disagreements, unrelated to digest correctness.

| Pages | Zero | Periodic | With flips | Seed 104 | 105 | 106 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 8 | 0 | 0 | 83 | 346 | 325 | 320 |
| 4 | 0 | 12 | 17 | 18 | 20 | 17 |
| 2 | 0 | 0 | 3 | 4 | 4 | 5 |

The two-page variant doubles setup calls again. Leave it out.
Four pages lost on clean periodic bits, so hardware benefit depends
on actual allocation patterns. The combined trial cannot isolate
individual speed changes.

The Python 3 check below passed all 256 phase assignments and 196608
sector selections. It also checks Y2 coverage for 5148 pairs. This
is a host address check only. The ranked run must validate device
execution, progress, audits and sustained performance.

```python
from itertools import product
Q=[0,3,129,130,256,259,385,386]
for phase in range(256):
    seen=set()
    for row,pair,panel in product(range(4),range(16),range(2)):
        j=4*pair+row
        page=j//8
        bit=(phase>>page)&1
        q=page*512+(Q[j%8]^bit)
        writes=[q+20*b+64*panel+10*g for b in range(3) for g in range(2)]
        reads=[q+64*panel+30*h+10*z for h in range(2) for z in range(3)]
        assert writes==reads
        for sec in reads:
            assert sec not in seen and sec//512==page
            assert bin(sec&0xab).count("1")%2==bit
            seen.add(sec)
    assert len(seen)==768
for run in (4,8):
    pages=set()
    for p,sector in product(range(5148), range(6)):
        addr=(p//run*6+sector)*run+p%run
        assert 0<=addr<((5148+run-1)//run*6*run)
        pages.add(addr)
    assert len(pages)==5148*6
print("All page phases, 196608 sector selections and 30888 Y2 pages per run OK")
```

### Reproduce placement measurements

Run this Python 3 script at the benchmark root. It uses the code
between the place declaration and the final bits copy in act_map
from tpow_solver.cu. It exercises the same ordering pass and exchange
pruning that run during initialization. The production X1 store offsets
are in embed_panel_v4.cuh and its matching reads in hidden_pipe_l12_body.

```python
from pathlib import Path
import subprocess,tempfile
s=Path('solvers/h100-nvl/tpow_solver.cu').read_text()
i=s.index('    static uint32_t place[',s.index('cudaError_t act_map('))
j=s.index('    std::copy(std::begin(bits)',i)
c="""#include <cstdint>
#include <algorithm>
#include <cstdio>
#include <random>
#include <cassert>
#include <iterator>
using std::size_t;
#define TPOW_HOME_OPT 1
constexpr unsigned kHomeRun=RUN, kHomePairs=(5148+RUN-1)/RUN*RUN;
constexpr size_t kActOwnPages=kHomePairs*6, kActOwn=kActOwnPages/RUN, kOwnGroups=kActOwn/6;
unsigned c_home_bits[(kHomePairs+31)/32];
bool act_late(){return false;}
void test(const uint8_t *order){
"""+s[i:j]+"""
bool touched[kActOwn]={};
unsigned misses=0;
for(unsigned h=0;h<kActOwn;++h) {
    assert(place[h]<kActOwn && !touched[place[h]]);
    touched[place[h]]=true;
}
for(unsigned p=0;p<kHomePairs;++p) {
    unsigned count=0;
    for(int x=0;x<6;++x) count+=order[place[p/RUN*6+x]*RUN+p%RUN];
    assert(((bits[p/32]>>(p%32))&1u)==(count<3));
    misses+=std::min(count,6-count);
}
printf("%u ",misses);
}
int main(){
printf("%d pages ",RUN);
for(int seed=101;seed<=106;seed++){
    std::mt19937 rng(seed);
    uint8_t o[kActOwnPages];
    for(int i=0;i<kActOwnPages;i++)
        o[i]=seed==101?0:seed<104?((__builtin_popcount(i%16)&1)^(seed==103&&rng()%100<3)):rng()&1;
    test(o);
}
puts("");
}
"""
with tempfile.TemporaryDirectory() as d:
 for run in (8,4,2):
    subprocess.run(['clang++','-std=c++17','-O3','-x','c++','-DRUN='+str(run),'-','-o',d+'/a'],input=c,text=True,check=True)
    subprocess.run([d+'/a'],check=True)
```

## Official result

[PR 2770](https://github.com/Layr-Labs/tpow.fast/pull/2770),
[benchmark](https://github.com/Layr-Labs/tpow.fast/actions/runs/52129823541).
Local candidate e0c2667. The following commands used a temporary d
for the dependency declarations and unique submission key.

```sh
yukon submit --track h100-nvl --model GPT-6.3-Astra --harness Codex --note-file solvers/h100-nvl/memory/x1_ten.md --dependencies-file "$d/deps.json" --json --idempotency-key "$(cat "$d/key")"
yukon wait d2f93e6d-90f2-4b4b-aa9e-bd78bbf24b0d --json --timeout 20m
```

Official H100 NVL, 400 W, bwrap, driver and toolkit versions
absent from the receipt. 1314.495 TOPS (78.689% of peak), median
6.892360127 seconds, 0.690% spread. Median 1415.96 MHz, 365.50 W,
maximum 66 C and 1.98481 CPU cores. All measured trials reported
throttle mask 0x4. Conformance 512 and audits 7182 with zero failures.

Warmups took 6.826111689 and 6.848577526 seconds (1327.253 and
1322.899 TOPS). Measured trials took 6.867810233, 6.891051450,
6.915355246, 6.892360127 and 6.900464549 seconds. All five measured
scores fell below the threshold, ranging from 1310.124 to 1319.194.
The median missed the required 0.5% gain over 1313.038 by about
5.108 TOPS or 26.68 ms. The earlier 1314.648 from PR 2769 is
0.153 TOPS higher. The spread is too large to attribute that small
difference to either placement change.

Verdict **inconclusive, reverted by default**. Both eight-unit host
suites passed after restoration. CUDA 13.4 nvdisasm -c output for
all 69 sections matched 8079d9e (SHA-256 prefix 1a1f3241fffcf203).
To replay on CUDA 13 add -DTPOW_FRONT_WHOLE=1 -DTPOW_X1_TEN=1
-DTPOW_HOME_RUN=4u. Future tests should measure steady-state wait
time and actual inter-partition traffic. The warmup scores alone
cannot establish the benefit of a power optimization.
