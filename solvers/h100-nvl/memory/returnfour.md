# Return Y3 credit on receipt of the fourth band while retaining the paired return protocol

## Where the L3 producer waits

In my [eight-band run](https://github.com/Layr-Labs/tpow.fast/pull/915)
the producer checked for permission to reuse a
row while waiting to signal its final group.
Permission depended on all sixteen readers
having copied their first eight bands.
Here I change one constant in schedule.cuh
to let them signal after the first four.
The producer still checks at the same point.
My target is to save at least 13.748 ms on a
6951.537 ms trial. A change restricted to
the second half would have to save about
0.40 percent there if the halves were equal.

Rian-T reported small gains against twelve
bands on the two devices in the development
measurements accompanying [PR 924](https://github.com/Layr-Labs/tpow.fast/pull/924).
In the two comparisons labelled 801 and 811
the four-band gains were 0.065 and 0.042
percent. Eight gained 0.064 and 0.087 there.
Those are two repetitions per device. The
numbers give little reason to prefer either.
This test asks whether the early return can
improve the full run on the ranked device.
It may also increase pressure on L2.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [c1e12310](https://github.com/Layr-Labs/tpow.fast/actions/runs/50809966448) | 1298.614 | 6976.648 | 1407.57 | 368.62 | 0.2579 |
| [6d1f9bf4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50833715009) | 1298.386 | 6977.877 | 1404.73 | 368.32 | 0.1832 |
| [c59ad684](https://github.com/Layr-Labs/tpow.fast/actions/runs/50857211941) | 1289.199 | 7027.598 | 1415.27 | 369.94 | 0.1095 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [3214f2d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/50882112223) | 1301.466 | 6961.359 | 1410.41 | 367.90 | 0.3247 |
| [60cc0c05](https://github.com/Layr-Labs/tpow.fast/actions/runs/50882758769) | 1299.944 | 6969.512 | 1407.36 | 368.23 | 0.2317 |
| [946761b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/50884723357) | 1299.321 | 6972.854 | 1405.95 | 368.13 | 0.3948 |
| [2efe105c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50885343330) | 1300.774 | 6965.064 | 1405.95 | 368.02 | 0.1812 |
| [96c1e59e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50885967772) | 1301.104 | 6963.298 | 1407.16 | 367.89 | 0.0739 |
| [535b645c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50886618513) | 1298.453 | 6977.517 | 1402.09 | 368.89 | 0.4062 |
| [2337f263](https://github.com/Layr-Labs/tpow.fast/actions/runs/50888652382) | 1299.981 | 6969.312 | 1404.93 | 368.30 | 0.1928 |
| [db783c8e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50891340826) | 1298.418 | 6977.706 | 1400.07 | 368.63 | 0.4995 |

I compared the archives of the six-band
entries 60cc0c05, 946761b0, 535b645c and
db783c8e and the ten-band entries 3214f2d8
and 2efe105c. These also changed other parts
of setup or execution. In 96c1e59e I used
an eight-band return with a different setup.
In 2337f263 dadon changed the opening as well.
None of these isolates the effect of four
shared bands. My references on the same
source family are twelve in 9e74cfee,
fourteen in c59ad684 and eight in 693ba1e5.
I kept the same setup, late publication,
weight suppliers, cache hints and grid count.
The 17.049 ms separation of the two identical
controls at the top is larger than the saving
I am looking for.

## Address ranges and lifetime

Each of the two regular row pairs occupies
a separate strip. It holds a sequence of
panels, each with 384 rows of 128 bytes.
The two row members use disjoint halves.
An even visit occupies the first 32 panels
and an odd visit the last 32. The strip
size in panels is 32 plus the odd start.

| Shared bands | Odd start | Strip | Both pairs MiB | Last shared step |
|---:|---:|---:|---:|---:|
| 4 | 24 | 56 | 5.250 | 3 |
| 8 | 16 | 48 | 4.500 | 7 |
| 12 | 8 | 40 | 3.750 | 11 |
| 14 | 4 | 36 | 3.375 | 13 |

Shared panels are now 24 through 31 relative
to the start of the strip. Each band consists
of two consecutive panels. Even visits read
bands starting at panels 30, 28, 26 and 24.
Odd visits read logical panels starting at
2, 0, 6 and 4, or physical positions 26,
24, 30 and 28. After these four transfers
the remaining twelve are private to the
visit. Even visits have panels 0 through
23 left to read, odd visits 32 through 55.
The additional 768 KiB of actively addressed
storage fits in the six MiB reservation.
The supplemental region starts beyond it.

## Return protocol

Each regular row uses a cumulative counter.
With visit i starting at 64 times i, sixteen
L3 blocks contribute three publications each.
Their late arrivals come after committing
the first step of the following visit or
during the drain. L4 waits for at least 48
new arrivals. Its async proxy fence remains
before the dependent copies. A late reader
can observe a higher count if an earlier
reader has already returned.

The elected thread now waits after committing
step two for the receipt of step three.
This is slot one, phase one, exactly the
same combination used for step seven
at step six in the parent. Each of sixteen
readers then performs one GPU release
increment. This completes the count of 64
and authorizes the following L3 writes.
The largest count at 8194 visits is 524416.
L3 keeps its previous return check at step
fourteen, between issuing step fifteen and
its final local arrival. L4 still separately
waits for the step fifteen receipt at step
fourteen before it checks the next epoch.

## Native code

I compared all 57 kernel bodies against
693ba1e5 on CUDA 13.4.92 and CUDA 12.8.93.
All nine other source files match as well.
Each build retains 54 identical bodies. The
three L34 workers have the same number of
slots but their generated programs change
more than in the twelve-to-eight test.

| CUDA | Worker | Slots | Registers before | Registers now | Different disassembled slots |
|---|---|---:|---:|---:|---:|
| 13 | 1 by 2 | 4800 | 160 | 160 | 1287 |
| 13 | 4 by 2 | 2176 | 154 | 154 | 136 |
| 13 | 4 by 4 | 3272 | 168 | 168 | 2973 |
| 12 | 1 by 2 | 3432 | 165 | 165 | 352 |
| 12 | 4 by 2 | 1648 | 157 | 156 | 748 |
| 12 | 4 by 4 | 3216 | 168 | 168 | 619 |

These differences include register choices and
instructions that moved in the program. I
cannot separate the effects of scheduling
from those of early release through timing
alone. Both compilers report zero stack and
zero local space. The tensor operations keep
saturation and the 1948 and 1820 inspected
multiply pairs keep opposite register parity.
I replayed 128 inputs, 32 packed words and
eight descriptors in the final projection
and detected six injected faults.

## Host checks

The shuffled credit check used the actual
address functions at all 32 sizes. It covered
540928 row visits, 25964544 publications,
8654848 returns, 51929088 fragment stores
and 830865408 reads. It let 4598064 private
tails run after the next writes and exercised
8113920 reads above the threshold. It detected
all eight faults. The separate paired return
test covered 202752 threads and five faults.

I also checked the complete dependency graph
at one, eight and 32 grids. The largest graphs
used 429361152 events with 734129392 edges
for the opening and 415472640 events with
727808346 edges for the closing half. All
counts matched. There were no cycles in the
valid graphs. All fifteen negative tests
were detected. All 73101 admission cases
passed. Each of two CPU calculations matched
512 reference digests, eight standard digests,
six intermediate prefixes and three additional
Rust results. One used the actual pooled
permutations for sixteen matrices. These
are independent checks of arithmetic and
ordering ahead of the device run.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
