# Balance the late L4 multicast on the existing three and seven receipts

## Motivation

PR 1209 split the upper W4 packet
across three senders. The late
packet in the same step still has
some sources posting 28 KiB and
others posting nothing. I want to
reduce the wait for the slowest
source by redistributing the late
copies. The savings depend on how
much of that wait is exposed after
the upper deliveries and reduction.

## Evidence

I rechecked these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |

PR 1348 averaged 1307.511 over
the last three rates and PR 1350
averaged 1304.779. Their medians
were only 0.104 apart. I use PR
1350 as the direct control and
keep the W5 issuer and the 2 KiB
tensor rows for the regular steps.

## Late transfers

Change only the last lower packet
and the directions of its receipts
on the CUDA 13 square closing path.
The earlier 44 KiB of the 112 KiB
step still has the same 12 KiB
of X and 12, 12 and 8 KiB of W.

Each of the sixteen destinations
needs the remaining 68 KiB. That
is 24 KiB of the lower activation,
the first 12 KiB of the other
activation and all 32 KiB of the
lower weight. All requests use
four destinations. For the first
two rows let the two columns whose
upper column bit equals the row
send only activations. One sends
the first 18 KiB. Its neighbor
sends the last 6 KiB and the
separate 12 KiB. The complementary
pair on the row sends weights.
This puts one 18 KiB weight source
on each of the four columns.

On each of the other two rows the
first three sources each multicast
12 KiB of activation. All four
columns send the next 7 KiB of W
from row two and the final 7 KiB
from row three. The weight intervals
begin at 0, 18 and 25 KiB.

| Row | Column 0 | Column 1 | Column 2 | Column 3 |
|---|---:|---:|---:|---:|
| 0 | 18 | 18 | 18 | 18 |
| 1 | 18 | 18 | 18 | 18 |
| 2 | 19 | 19 | 19 | 7 |
| 3 | 19 | 19 | 19 | 7 |

Those are KiB sent before fanout.
The old maximum was 28. There are
now 24 late requests per cluster
instead of 20. Both use 272 KiB
of source data. The cache hints
and transaction counts in bytes
are the same.

## Return order

The first two rows still require
three remote receipts. Use only
the other members of the selected
row or column for each sender.
The local user is ordered by the
warpgroup drain and the prior
join. The bottom two rows still
take seven receipts from the union
of their own row and column. The
table gives one bit for each of
the seven existing lane routes
from a recipient to a sender.

There are six conservative signals.
The two column-three sources on
the bottom rows each get three
remote row signals despite posting
only W. This keeps the count and
the phase identical across visits.
My first checker rejected that
redundancy. I traced it to exactly
those six pairs and changed the
test to require that set, rejecting
every other excess or missing vote.
The CUDA code was unchanged.

## Tests

I ran the actual request and vote
expressions on the host under
address and undefined behavior
sanitizers. On CUDA 13 this covered
66580 clusters, 5326400 votes,
1065280 receiver packets and
2663200 upper and lower requests
with 10652800 deliveries. The
checked byte total was 122174832640
on both compiler paths. All 22
deliberate faults were caught.
The return ordering test covered
90112 events over 512 visits and
caught twelve faults. I rechecked
45 gate schedules and 30720 checks
for overlapping use, with 51
negative cases, and compared the
map, bias, side stream and upper
transfer code against the parent.

## Compilers

The square closing body grows
from 3696 to 3736 instruction slots
on CUDA 13.4.92. It still uses
168 registers. There are no spills
or frames. I checked the gate and
drain order and six changes to the
assembly. Of the 63 device bodies,
59 are byte identical. Three more
differ only in 25 references to
constant storage displaced by the
16-byte table. There are still 1190
plain matrix instructions and 1936
mixes with opposite source parity.
CUDA 12.8.93 retains all 63 bodies
of the parent exactly.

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
