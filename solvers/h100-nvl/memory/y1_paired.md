# Return both Y1 banks after the odd visit

2026-12-27, single H100 NVL 400 W track. The control at c25ce8f2
has the CUDA 13 device code of [PR 2227](https://github.com/Layr-Labs/tpow.fast/pull/2227),
1312.067 TOPS. My [PR 2775](https://github.com/Layr-Labs/tpow.fast/pull/2775)
scored 1311.235 and is disabled. The opening and closing weight paths,
quantization, CPU suffix and all digest work remain at control settings.

## Hypothesis

Reducing global releases and polling may lower wait time and power in
the opening. In a full bundle of 10296 visits the 64 readers issue
329472 global returns instead of 658944. The 64 writers also skip the
recycle poll on odd visits. The downside is another 1.875 MiB of live
Y1 data and later returns. Cache pressure, reader skew or an exposed
last copy can erase the savings. The earlier shared-opening study
(efc9d94c) tested a smaller footprint and an earlier return on another
control. My design retains the current selected page parity and
publishes each visit separately. No claim of measured speedup.

## Implementation and safety

In tpow_solver.cu, TPOW_Y1_PAIR_MODE=2 selects this experiment on the
CUDA 13 online row path. Mode 1 isolates the six-page placement. Mode 0
restores the control. CUDA 12, mixed-edge and standalone launches keep
their existing protocols.

Use two disjoint 16-pair banks per row. The main and tail lookup
tables cover 128 entries. Six 2 MiB pages supply 1536 selected 4 KiB
sectors. The head page moves with the end of the Y1 allocation.
Reuse words 0, 8 and 16 of each existing 32-word row. At pair j
each parity has a separate publication threshold of 48 times (j+1).
This prevents early odd writers from satisfying an even wait. The
terminal three warpgroup posts use the last visit's parity.

On odd visits the reader issuer launches stage 15, acquires stage 14
then waits for stage 15 before releasing one credit. This precedes
the acquire of the next publication. At even visit 2j with j positive,
the producer publishes the previous visit at step 0 and acquires
16j reader credits at step 14 before overwriting the pair. Its local
barrier arrival is unconditional on parity. An unpaired final even
visit never needs a later reuse gate. No changes to head ordering or
Y3 releases. The existing reset covers every counter on direct and
graph launches.

## Local checks

Both host vector suites passed eight units. The host screen in
memory/y1_pair_screen.md checked 98304 sector addresses, 2417 credit
states per protocol and 10296 visit counts. An additional Linux
ASan/UBSan test extracted the active C++ address and threshold
expressions, checked all 64 six-page phase patterns and checked each
of the four rows through all 10296 visits.

Offline Linux ARM64, CUTLASS 3.9.2, CUDA 13.4.92, sm_90a. The full worker
linked without spills. Main, middle and side used 166, 167 and 168
registers and 4288, 1824 and 8496 instruction slots. All three
disassemblies showed the phase wait, release, next-publication poll
and async proxy fence in that order. Mode 0 matched all 69 control
sections. Mode 1 and the mixed-edge fallback also compiled. CUDA
12.8.93 matched the old 68-section hash prefix 751819c283f08104
including the existing C7519 and 88/120 spill bytes.

The Mac lacks an NVIDIA device and native nvcc. The local GPU command
stopped at that check. Device progress, conformance and timing require
the official run. The 512-unit conformance request exercises the
short fallback. Long measured trials and their audits exercise the
online schedule when admitted. They cannot establish coverage of all
odd tails or forced admission failure.

```sh
for name in tiny v1; do
  TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-$name.json 8
done
TPOW_SOLVER_SRC=solvers/h100-nvl ./benchmark.sh --track local-gpu
```

In a scratch copy with /repo and /tools mounted read-only, use
the following CUDA 13 commands. Repeat the cubin step with
-DTPOW_Y1_PAIR_MODE=0, -DTPOW_Y1_PAIR_MODE=1 or -DTPOW_MIXED_EDGE=1
for the checks above. For CUDA 12 substitute /tools/cuda128/bin/nvcc
and the two Bookworm include directories as in memory/paired_rows.md.

```sh
nv=/tools/cuda/bin/nvcc
flags="-O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v"
$nv $flags -cubin tpow_solver.cu -o w.cubin
/tools/cuda/bin/nvdisasm -c w.cubin >sass
$nv -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -c /repo/worker/main.cpp -o /tmp/main.o
$nv $flags /tmp/main.o amx.cpp tpow_solver.cu -L/tools/cuda/lib -o /tmp/worker
```

### Reproduce the independent placement and threshold checks

Run from the repo root in mode 2. The extraction below takes the
device indexing, table builder, publication and return offsets, and
threshold expression from the solver. It tests unique addresses,
mapping parity, separation of row words and exact threshold crossings.
It assumes stage completion and eventual publication. To isolate a
regression on H100 compare modes 0, 1 and 2 with the same seed series
and power cap. Include 1584, 1585, 1632 and 1633 units around the
short path boundary, plus full bundles with pending output.

```sh
python3 - <<'PY' | docker run --rm -i --network none golang:1.26 sh -c 'g++ -O2 -std=c++17 -fsanitize=address,undefined -x c++ - -o /tmp/test && /tmp/test'
from pathlib import Path
src = Path('solvers/h100-nvl/tpow_solver.cu').read_text()
def part(a,b):
    i = src.index(a)
    return src[i:src.index(b,i)]
print(r"""
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <initializer_list>
#define __host__
#define __device__
constexpr bool kY1Paired=true, kY1Disjoint=true;
constexpr unsigned kX1Pages=4, kY3CounterStride=32;
"""+part('constexpr unsigned kY1Shift', '__constant__ unsigned c_y1_sector')+
part('__host__ __device__ constexpr unsigned y1_publish_word', 'static_assert(y1_return_word')+
r"""
template<bool Read> unsigned goal(unsigned visit) {
    constexpr unsigned epoch=64;
"""+part('const unsigned goal = kY1Paired', 'unsigned seen;')+r"""
    return goal;
}
int main() {
    unsigned count=0;
    for(unsigned sig=0;sig<64;sig++) {
        uint8_t near_a[kX1Pages+6]={};
        for (unsigned i=0;i<6;i++) near_a[kX1Pages+i]=(sig>>i)&1;
        unsigned ring_y1[kY1Entries];
"""+part('auto four = [&](unsigned k)', 'if (cudaMemcpyToSymbol(c_y1_tail')+r"""
        bool seen[6*512]={};
        for (unsigned p=0;p<2;p++) for (unsigned r=0;r<4;r++)
        for (unsigned t=0;t<16;t++) for (unsigned panel=0;panel<2;panel++)
        for (unsigned g=0;g<6;g++) {
            unsigned i=y1_index(r,p,t^(p?14:0));
            unsigned x=(g<4?ring_y1[i]:tail_y1[i])+64*panel+4*(g&1)+(g==2||g==3?16:0);
            assert(x/512>=kX1Pages && x/512<kX1Pages+6);
            assert(__builtin_parity(x&0xab)==near_a[x/512]);
            unsigned b=x-512*kX1Pages;
            assert(!seen[b]); seen[b]=true; count++;
        }
    }
    bool reserved[128]={};
    for (unsigned r=0;r<4;r++) {
        unsigned w[128]={};
        for (auto idx : {y1_publish_word(r,0),y1_publish_word(r,1),y1_return_word(r)}) {
            assert(idx<128 && !reserved[idx]); reserved[idx]=true;
        }
        for (unsigned v=0;v<10296;v++) {
            auto &pub=w[y1_publish_word(r,v)], &done=w[y1_return_word(r)];
            if (v && !(v&1)) assert(done==goal<false>(v-1));
            for(unsigned c=0;c<48;c++) { assert(pub<goal<true>(v)); ++pub; }
            assert(pub==goal<true>(v));
            if (v&1) {
                for(unsigned c=0;c<16;c++) { assert(done<goal<false>(v)); ++done; }
                assert(done==goal<false>(v));
            }
        }
    }
    printf("%u sectors and four rows of 10296 visits passed\n",count);
}
""")
PY
```
