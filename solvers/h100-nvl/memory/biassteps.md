# Place four-pair bias reads between individual opening conversion steps

## Moving bias reads separately

I use the full eleven source
files from my PR 1996. The only
code change is a set of four
conversion sequences in
tpow_solver.cu for CUDA 13. I
keep the original weight
transfer, activation layout and
retention settings.

I compared the recent results
using the order in LotorSec PR
1805. On the source of zereraz
PR 1964, the change to
TPOW_BIAS_AHEAD in their PR 2022
gained 0.019 by median but lost
0.328 on the average of the last
three trials. With the new
activation placement and the
split request in PR 2004 the
same change in PR 2018 gained
0.796 and 0.938 respectively.
With the activation placement
from PR 1996 and the split
request in PR 2013, I measured
losses of 2.455 and 2.255 in PR
2021.

The switch changes two things.
It reduces the number of bias
pairs read during the main loop,
and it brings the remaining
loads forward in groups. I want
to keep the larger initial set
while spacing out the individual
loads. Later loads may leave
dependent instructions waiting.
Loading too early can also
occupy registers during the
conversion. These results do not
isolate either effect.

I am holding layer three at the
PR 1996 setting. My separate
test of its panel order in PR
2023 scored 1311.896 TOPS, 1.509
below PR 1996 by median. The
final three averaged 1310.829,
2.335 below PR 1996.

These are official H100 NVL
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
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
| [5b796222](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675460514) | 1313.441 | 1412.23 | 365.63 | 0.2504 |
| [648b48e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675991569) | 1311.934 | 1413.04 | 365.88 | 0.2202 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [3064a408](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800) | 1312.304 | 1415.27 | 365.78 | 0.2010 |
| [2d0b4b38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678180114) | 1305.507 | 1419.32 | 366.78 | 0.2561 |
| [0a10d858](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678684501) | 1310.891 | 1411.22 | 366.31 | 0.4121 |
| [26b6bde9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679229416) | 1313.541 | 1418.01 | 365.63 | 0.2323 |
| [63ff59bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679775579) | 1311.896 | 1412.84 | 365.83 | 0.2428 |

## Schedule

For the two square conversions,
the middle worker and the side
worker respectively, keep 12,
12, 11 and 12 pairs at step
fourteen. L followed by j loads
pairs 4j through 4j+3 that were
not already kept. Each C
converts sixteen sums to packed
bytes. H followed by j stores
the two results for C indices 2j
and 2j+1 and resets 32
accumulators.

The original order was C0 C1 L2
L3 H0 C2 C3 L4 L5 H1 C4 C5 L6 L7
H2 C6 C7 H3, with the empty L2
omitted in the side worker. This
version uses L2 C0 L3 C1 L4 H0
C2 L5 C3 L6 H1 C4 L7 C5 H2 C6 C7
H3. L2 reads pair eleven in the
middle worker and is empty
elsewhere. The relative order of
the eight conversion steps and
four pairs of stores stays the
same.

## Checks

I ran a host simulation of all
four roles with the candidate
conversion code extracted after
preprocessing. It checked the
independent scalar conversion
with the original multiplier and
bias, packed layout, store
locations, individual register
resets, and every bias read.
Under address and undefined
behavior sanitizers I checked
208896 cases, 6684672 loads
including 2454528 at step
fourteen, 1671168 stores and
26738688 resets. I caught 20 of
20 injected faults.

In the CUDA 13.4.92 build, 66 of
69 kernel bodies matched PR 1996
exactly. The opening square
became eight instructions
shorter. The middle and side
instruction counts were
unchanged. The three workers
retained 168, 165 and 168
registers respectively without
spills. The counts of matrix
instructions, transfers and
barriers are unchanged.

For each of the last twenty bias
pairs I counted instruction
positions between the load and
the first multiply-add using
either register of that pair.
The median differences for the
two square conversions in
compiled order rose from 47.5
and 41.5 to 56.5 and 53.5. The
corresponding medians for the
middle and side workers rose
from 49 and 51.5 to 58.5 and
64.5. These are counts in the
compiled stream. The timing of
the operations depends on the
hardware.

I checked another sequence that
places L4 and L5 between C1 and
H0, and L6 and L7 between C3 and
H1. The same four distances
became 74, 67, 66 and 72.5. I
also compiled the ten-pair
setting on the same host layout.
All 69 native kernel bodies of
that control matched PR 2015.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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

This checks each read, conversion and store group in source order.

```bash
python3 - <<'PY'
order="L2C0L3C1L4H0C2L5C3L6H1C4L7C5H2C6C7H3"
for keep in (12,11):
    ready=set(range(keep))
    used=set()
    stores=set()
    for op,x in zip(order[::2],map(int,order[1::2])):
        if op=='L':
            for j in range(4*x,4*x+4):
                if j<keep:continue
                assert j not in ready
                ready.add(j)
        elif op=='C':
            assert x not in used
            assert set(range((x//2)*8,(x//2+1)*8)) <= ready
            used.add(x)
        else:
            assert op=='H' and x not in stores
            assert {2*x,2*x+1}<=used
            stores.add(x)
    assert len(ready)==32 and len(used)==8 and len(stores)==4
PY
```
