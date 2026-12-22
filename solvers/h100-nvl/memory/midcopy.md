# Request the next input midway through the eight output reductions

## Hypothesis

There are two input stages. WG0 can
request the first one for the next
visit during the last L4 step. The
second must wait for the projection
returns, then PR 1198 delays it until
all eight reductions and resets.
Sending it midway through the eight
may overlap the transfer with useful
instructions. It also keeps the first
reductions ahead of a possible wait
for remote credits.

## Measured controls

I compared the top-level sources and
verified all five rates in each H100
NVL archive. The runs used the 400 W
setting, driver 595.112.07 and CUDA
13.4. The official median is the main
criterion. The later mean is the
comparison in PR 1191 by 0xChqrles.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [3b5e231e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51098088202) | 1305.386 | 1408.18 | 366.63 | 0.3536 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [d53f79ba](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099981326) | 1306.079 | 1407.16 | 366.96 | 0.2199 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |

| PR | First warmup s | Mean of trials three through five TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1195 | 6.884 | 1306.998 |
| 1197 | 6.885 | 1305.830 |
| 1198 | 6.873 | 1307.442 |
| 1199 | 6.900 | 1306.159 |
| 1200 | 6.899 | 1307.037 |

PR 1199 removes the joint exchange.
It trailed PR 1195 by 0.481 on median
and 0.839 on the later mean. PR 1197
used the assignment from PR 1185 and
also trailed PR 1195. I kept the pair
exchange from PR 1177.

PR 1200 released barrier nine after
the upper commit. PR 1198 beat that
version by 0.400 on median and 0.405
on the later mean. I used PR 1198 as
my parent, retaining only the earlier
release at barrier ten. The variation
in the warmups limits the strength of
these comparisons.

## Change since PR 1198

Only tpow_solver.cu differs. In the
CUDA 13 square L4 worker, the elected
thread of warp zero initiates the
next step one after four of the eight
paired reductions. The other four
reductions and the final accumulator
resets follow. The final visit makes
no such request. The CUDA 12 worker
keeps the original order.

Step one retains the same weights
as the preceding step fifteen. It
gets new X in four 12288-byte halves
per receiver. The copy may write
the old W5 slice. All three groups
wait for their projections and meet
through their lead warps at barrier
seven. The copy still waits for
the necessary peers on the original
empty stage. Its source is protected
by the original Y3 acquisition before
step zero. No reduction touches the
new X or W. It reads a pair of private
registers and adds to a disjoint
global output buffer.

## Native inspection

I compiled two orders and checked
the transfer predicates. I inspected
the eight reduction instructions,
the waiting warp, the projection
drain and the 2D input multicast.
The slots below are positions in
the square closing body.

| Order | Head drain | Join | Check empty | Copy | First and last reduction |
|---|---:|---:|---:|---:|---:|
| PR 1198 | 3318 | 3323 | 3492 | 3528 | 3344 and 3363 |
| Before all eight | 3352 | 3357 | 3364 | 3400 | 3420 and 3436 |
| After four | 3310 | 3315 | 3414 | 3450 | 3344 and 3466 |

Moving the copy before all eight
also moves the head drain 34 slots
later. Placing it in the middle keeps
the first reduction at the same slot
and advances the copy by 78 slots.
This does not predict elapsed cycles.

The two options keep 3776 instruction
slots and 168 registers. Each CUDA
13.4.92 build matches PR 1198 in 62
of 63 bodies, with no spills or
frames. I checked the 1190 plain
matrix instructions and 1936 mixes
at opposite register parity. On CUDA
12.8.93 all 63 bodies match PR 1198,
including its 24 and 56 byte frames.

## Host checks

I extracted the retained copy offsets
and masks, replacing GPU synchronization
and TMA by count and address checks.
For one complete 16-block cluster
over 16645 visits I checked 266304
requests and 1065216 destinations
against a separate row and column
calculation. Every receiver got four
distinct halves per active turn. I
caught ten faults, including a copy
past the end, a wrong peer, a wrong
phase offset and a bad last address.

I extended the regular address test
from 16644 to 16645 closing visits
to include the extra visit from the
current split of the last strips.
The test checked 17308160 activation
half-panels over 270440 rows and
163840 weight vectors. The generated
walk, host schedule, dirty buffer,
coverage and bias checks matched PR
1183. The credit and D4 checks matched
PR 1160 and PR 1181 respectively after
path normalization.

I extended the local ordering model
with eight reduction steps per group
and the retained copy at five positions.
I checked 45 schedules over 0, 1, 2,
3, 4, 17, 34, 65 and 264 visits. These
passed 55960 order checks on 163800
nodes and 231420 edges. The tests
detected 62 injected faults.

I also placed the actual retained
request after all stage returns and
before the next step zero in the
larger dependency graph, preserving
the multicast and credit edges. I
used 34, 264, 265, 511, 838 and 2112
input visits. The six clean schedules
had 199884672 nodes and 347952988
edges with zero cycles and correct
counts. I detected all 19 injected
cycles and count errors.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
