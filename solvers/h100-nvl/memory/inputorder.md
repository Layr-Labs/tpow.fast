# Input channel ordering, 2026-12-20 UTC

0xChqrles' public note for `b2bca8b4` proposed ordering
W0 and evaluating distances on a 256-bit half. Its reported
power and time changes were private measurements. At the
start of this test Yukon was still evaluating that entry.
Our starting point is [w1036](registertile.md). Test the
[4096-row search](parallelrows.md) on all 64 bytes.
The initial target was a reduction of 24 changed bits
from 256 on a directed surrogate, with under 300 microseconds
of setup. Only the bit counts were measured here.

## Order search

Compare orders on eight pilot matrices and 32 further,
disjoint matrices of 4,096 by 64 bytes. Each sample uses the
same unsigned 64-bit MT19937 words across methods, seeded
with `0x641749 + index`. Sample indices are 0 to 7 for
the pilot and 1701 to 1732 for validation. Each order is
checked for bijectivity and scored over all 512 bits.

For a quartet q of rows, measure mean bit changes between
positions 0 to 1, 1 to 2, 2 to 3, 3 to 0 with weights
3240, 2960, 3160, 2270. In each block of 64 quartets join
q to q+2 modulo 64. Use weight 917 on successor positions
and 214 on the same position, summed across all four
sources. Divide by the total weight. This tests the same
surrogate used for the square layers. The device may
give different significance to the links.

| Objective | Rounds | Rows left before cleanup | Low half | High half | Weighted bits | Sample SD |
|---|---:|---:|---:|---:|---:|---:|
| Original | — | — | 128.045 | 128.033 | 256.051 | 0.142 |
| First 32 bytes | 7 | 278.50 | 103.824 | 128.019 | 235.016 | 0.102 |
| All bytes | 7 | 296.38 | 110.936 | 110.945 | 226.509 | 0.049 |
| All bytes | 11 | 52.25 | 110.866 | 110.869 | 226.412 | 0.045 |
| Extra sign weight | 7 | 285.12 | 111.067 | 111.016 | 226.689 | 0.057 |

The two half columns measure within-quartet links only.
For all bytes, store the Hamming distance minus 128 clamped
to [0,255]. The sign variant clips (3 times Hamming distance
plus sign distance minus 416) divided by 3. It improves
the sign distance from 27.720 to 26.538 but loses a little
on the full objective. Keep 11 rounds to reuse the existing
search and limit serial cleanup. Seven rounds remain worth
a hardware comparison.

## Distance kernels

Twenty-four XOR implementations i1749 to i1772 on CUDA
13.4.92 emitted subroutine calls for emulated 256-bit XOR.
At 256 threads the first variant had 110 registers, 1,120
static instructions and 32 calls. In i1773 to i1808 use
native binary AND matrix instructions, popcount each input
row, then recover the distance as a+b−2ab, where ab counts
set bits in the intersection. Compare four warp geometries,
three ways to compute counts, and three clamping sequences.

i1774 uses 2 by 4 warps and two 256-bit reductions per tile.
Each group of four lanes sums its local loads using shuffles.
A fused signed min and ReLU instruction saturates the final
byte. There are 528 triangular blocks of 128 by 128 outputs.
The generated function had 78 registers, 600 instructions,
32 native binary products, four global loads and no calls
on both compilers. i1777 had 552 instructions but 20 loads
and needed a count table. A 512-thread kernel reached 376
instructions per thread and a 128-thread one 1,008. Warp
counts and useful parallel work differ across these choices.

## Integration and tests

i1809 extends the label array by 8,192 bytes at the end for
P0. The final activation page holds an additional 278,528
bytes for raw W0 and biases. The input graph has 100 nodes
and reuses the first square distance table and search state.
It runs after the original model generator on the main stream.
64 blocks of 256 threads write ordered 16-byte vectors and
their corresponding biases. W1 reads its input columns using
P0. The subsequent 102-node side graph resets all four states
before reuse and can overlap input generation. Only W1 through
W4's combined repack changes among the existing 29 kernels.
i1810 then substitutes the [g1293](inputgroups.md) asynchronous
two-slot input kernel. It is the only further kernel change.
Both have 31 device kernels and no spills on CUDA 12.8.93
or 13.4.92 targeting sm_90a with CUTLASS 3.9.2.

The host replay compared all 100,663,296 distances on six
matrices to direct XOR and checked stores, addresses and
transposes. It caught deliberate fragment, transpose and
count defects. Both workers produced identical extracted
dispatch code. With graph capture independently enabled or
disabled for both orders and for the bundle, the dispatch
model checked 811,008 schedules over all 101,376 positive
bundle lengths, 2,433,024 bundles and 55,148,544 grid
launches. All six broken schedules were caught. In each
worker the arithmetic replay checked matching row and
column order, bias placement, eight reference outputs,
six prefixes, three extra Rust cases, and all 512 public
outputs. No CPU fallback, producer of input words, final
digest or unit order changed.

```sh
cd power
sed 's/Plan\&u,int bad=0) {/Plan\&u,int bad=0,U nr=rounds) {/;s/round<rounds/round<nr/' preplay.h >ipreplay.h
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -fopenmp -fno-strict-aliasing -I../w1036 ipower.cpp -o ipower
OMP_NUM_THREADS=5 ./ipower 0 8 0 >ipilot.csv
OMP_NUM_THREADS=4 ./ipower 1701 1733 1 >ival.csv
python3 istats.py ival.csv
cd ..
python3 i1749gen.py
python3 i1773gen.py
bash idprobe.sh i1774 13
python3 i1809gen.py
python3 iverify.py i1809
ulimit -c 0; cd power;g++ -std=c++17 -I../i1809 -O3 -march=native -fopenmp -Wall -Wextra -Werror -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all itest.cpp -o itest >ilog 2>&1 || { head -10 ilog;exit 1; };export OMP_NUM_THREADS=3; ./itest;for f in 1 2 3;do rc=0; ./itest "$f" >"itbad$f.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "itbad$f.log" || exit 1;done
cd ..
ulimit -c 0;python3 istreamgen.py i1809;g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -Ipower -Ii1809 -Ihdiag -fopenmp -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all istream.cpp -o istream >istream.log 2>&1 || { head -10 istream.log;exit 1; };./istream;for f in {1..6};do rc=0; ./istream "$f" >"inof$f.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "inof$f.log" || exit 1;done
bash iordermath.sh i1809
bash iordermath.sh i1810
```

These are scratch replay commands on the Broadwell host.
The test did not use an H100 or local runtime driver.
Time, score, efficiency, spread, clock, board power, maximum
temperature and timed host load remain unmeasured. Keep both
workers for integration, with throughput still inconclusive.
