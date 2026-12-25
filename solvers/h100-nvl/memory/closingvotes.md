# Specialize the two opening releases before weight reuse

## A separate counter for the two activation returns

In the two regular opening
layers of PR 2157, steps zero
and one keep the weights from
steps fourteen and fifteen on
the previous visit. I tested
returning only the activation
storage at that point. More than
half the payload remains in
place. The former code still
waited for every weight reader
of those stages.

My PR 2260 removed two unused
embedding joins per ordinary
visit. It measured 1313.421
TOPS, 1.254 below its PR 2157
control, and averaged 1313.374
over the final three. GitHub
reported a runner disconnect
with no recorded steps for the
rank mapping in my PR 2262. I
kept the original mapping and
embedding code.

I adapted the two banks of the
fourth layer in PR 999 to the
first two layers. Toufic0710 PR
1246 used three senders with
counted arrivals across all four
layers. Here the opening uses
three unit votes, no additional
barrier storage, and a different
phase calculation. I kept all
closing releases unchanged,
including the transfers near the
projection. PR 999 measured
1300.095 and PR 1246 measured
1306.415 using earlier code.

Each physical slot uses the
first bank for the seven full
returns. A weight source still
needs seven arrivals and the
other blocks need three. The
second bank serves only the last
use of each slot. Lanes two,
three and four of warp zero each
send one vote to the
corresponding activation source
in the same row. The three peers
are the rank XOR 6, 10 and 12.
The local join of 96 threads
still happens before the issuer
can overwrite its own input.
Group two still reports the even
slot during the odd step. Per
cluster and visit this reduces
the number of arrivals from 1280
to 1216.

Each bank advances an odd number
of phases per visit. At steps
two and three we wait for the
full bank in the parity of the
visit, then alternate every pair
of steps. At zero and one we
wait for the other bank with the
previous visit parity, except on
the first visit. The next fresh
weights at steps two and three
need the votes from zero and
one, which include all weight
users. Every voter must have
received the intervening fresh
transfer at fourteen or fifteen
before it can return a credit at
zero or one. That keeps the next
full bank phase from advancing
before the issuer has observed
the previous phase.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [3eb1d1b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51786847370) | 1310.183 | 1410.61 | 366.19 | 0.5830 |
| [5316acee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787333453) | 1312.648 | 1414.05 | 365.37 | 0.2239 |
| [5e769b67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787798788) | 1311.604 | 1418.72 | 365.19 | 0.2269 |
| [b97dde5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51788604232) | 1312.067 | 1409.59 | 365.65 | 0.9327 |
| [b6ccef8d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789073064) | 1312.002 | 1414.05 | 365.97 | 0.1932 |
| [de091ef3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789574632) | 1310.706 | 1413.04 | 365.30 | 0.1773 |
| [5135389f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790447553) | 1312.483 | 1413.04 | 365.95 | 0.8216 |
| [19f9d29c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790924796) | 1312.024 | 1410.61 | 368.88 | 0.1973 |
| [e46a7b3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791409403) | 1309.429 | 1405.74 | 366.57 | 0.4549 |
| [2461ce91](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791904004) | 1311.239 | 1413.45 | 365.90 | 0.2771 |
| [2f6e34c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794136667) | 1313.279 | 1411.22 | 365.80 | 0.8041 |
| [79a2957f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794863344) | 1311.993 | 1417.09 | 365.02 | 0.4891 |
| [d3723565](https://github.com/Layr-Labs/tpow.fast/actions/runs/51795317513) | 1294.273 | 1421.96 | 368.94 | 0.0831 |
| [670c5a98](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796067802) | 1310.721 | 1417.70 | 365.57 | 0.5594 |
| [0c44a595](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796848286) | 1312.642 | 1417.19 | 365.30 | 0.4477 |
| [85528b12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51797344506) | 1312.224 | 1412.23 | 365.68 | 0.3991 |
| [2be766d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51797825666) | 1310.709 | 1409.39 | 365.82 | 0.2781 |
| [ba8a289b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798321890) | 1309.607 | 1405.14 | 366.21 | 0.5358 |
| [73edd3f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798825774) | 1313.753 | 1415.75 | 365.35 | 0.2137 |
| [aef3f019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799290500) | 1311.296 | 1412.64 | 365.82 | 0.2410 |
| [d9d12425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799753882) | 1312.528 | 1414.66 | 365.53 | 0.2719 |
| [4124543c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800239350) | 1312.079 | 1413.45 | 365.75 | 0.0692 |
| [7d734013](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800767459) | 1310.500 | 1413.24 | 365.88 | 0.1976 |
| [48dc32a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51801250897) | 1311.511 | 1406.92 | 365.73 | 0.5687 |
| [a1663fbd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802226942) | 1287.330 | 1452.91 | 353.66 | 0.5658 |
| [e79c834a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802696013) | 1187.591 | 1530.73 | 360.75 | 0.2425 |
| [f0274030](https://github.com/Layr-Labs/tpow.fast/actions/runs/51803178454) | 1312.217 | 1410.20 | 365.88 | 0.5760 |
| [ab3439a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51803659785) | 1313.357 | 1410.61 | 365.29 | 0.2580 |
| [d17e9c54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804158121) | 1312.498 | 1410.21 | 369.05 | 0.2822 |
| [dc44ab6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804649917) | 1311.558 | 1412.64 | 365.83 | 0.2698 |
| [485acccc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51805167753) | 1313.513 | 1418.11 | 365.35 | 0.1622 |
| [8780179f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51805673601) | 1312.804 | 1410.41 | 365.71 | 0.2736 |
| [209961e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806168160) | 1311.109 | 1406.30 | 366.22 | 0.5802 |
| [7afad566](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806684299) | 1313.421 | 1414.86 | 365.11 | 0.2375 |
| [8bec21e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51807203282) | 1306.365 | 1415.88 | 366.97 | 0.4334 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |

## Replay the address and phase of every return

I checked the CUDA 13
preprocessed worker and tested
each layer separately as well as
both together. The check
rejected 700 deletions and
duplications. I verified the
return masks, gates, destination
addresses, count expressions and
the wait in the issuer. I
removed two duplicate
declarations in the standalone
replay and checked the deferred
even return against the
preceding even bank.

I used lengths zero through four
and 10296. In each build the
replay checked 4128768 thread
steps for the release masks.
Across seven clusters the
combined version made 87724672
arrivals, 18467232 waits and
2307424 waits on the second
bank. Optimized and sanitizer
tests both caught all 28
mutations of the three versions.

I modeled six visits in a full
cluster with separate start and
retirement events for each
group. I checked every overwrite
against the last read by every
recipient. I also checked each
individual vote in a reused bank
against the issue following its
previous use. All 97200 required
orderings held including 7040
such bank checks. The graph had
15360 events and 40800 edges. It
caught all 32 negative cases.
This checks selected ordering
hazards without establishing
progress of compiled code on the
device.

In CUDA 13 only the opening
square changed. It grew from
4296 to 4304 instructions and
still needs 166 registers. The
128 matrix products, 54 tensor
loads, 148 SYNCS instructions
and five global reductions are
unchanged. I saw no spills and
the other 68 kernels matched.
Both host suites passed and all
68 CUDA 12 bodies matched.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
