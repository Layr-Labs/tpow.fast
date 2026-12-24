# Use the quarter-ahead bias order with the two opening transfers on PR 1996

## Transfer and conversion at a different placement

I used all eleven source files
from my PR 2013. That was the
split opening load of zereraz PR
2004 applied to PR 1996. I am
testing the interaction with the
order of the bias reads while
keeping the search over groups
of six allocation handles from
my PR 1996. I made one change to
the PR 2013 source. It selects
the quarter-ahead order of
LotorSec for CUDA 13 by setting
TPOW_BIAS_AHEAD to 2 there.

Here is why I tested this
combination. In the eleven
source files on GitHub, zereraz
PR 2018 differs from PR 2004
only by the value of
TPOW_BIAS_AHEAD. Compared with
PR 2015 it turns
TPOW_W_SPLIT_FRONT on. Those
three share the same activation
setup.

PR 2018 measured 1314.096 TOPS
with a low of 1313.318 and a
mean of 1314.502 over the last
three trials. That is 0.796
above PR 2004 and 0.655 above PR
2015 by median. The final three
averaged 0.938 and 1.220 higher
respectively. It was still 5.507
TOPS short of promotion. The
results are close enough for run
to run noise to matter.

I want to know whether the same
sequence of GPU instructions
works with my placement. In PR
1996 I grouped handles by
similarity, did up to three
passes of single exchanges and
then examined all balanced
assignments of two groups of six
in two passes over the pairs.
The other version optimizes the
leftover handles and the
exchange order differently. I
have no access to the actual
page probes from the ranked
worker.

My PR 2019 used another setup
change on PR 2013. Its median of
1312.304 TOPS was 1.042 below PR
2013 and the average of the last
three was 1313.243, 0.400 above
PR 2013. This time I use the
channel setup from PR 2013 and
change only the bias setting.

These are the public H100 NVL
results that informed the
experiment.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [b6a75c3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648701137) | 1287.011 | 1402.91 | 367.06 | 0.5806 |
| [06236490](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649318930) | 1309.482 | 1420.34 | 365.68 | 0.2201 |
| [5287976e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649854769) | 1312.232 | 1409.18 | 366.87 | 0.5272 |
| [ffd8ab7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51650456823) | 1033.525 | 1635.78 | 345.92 | 0.2413 |
| [fb996409](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651070788) | 1311.801 | 1412.43 | 365.76 | 0.3420 |
| [93fcf553](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651647036) | 1256.922 | 1465.74 | 354.14 | 0.2374 |
| [44f64b73](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652201694) | 989.731 | 1640.25 | 336.17 | 0.1531 |
| [7ecc0cd0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652773507) | 1311.766 | 1411.01 | 365.99 | 0.2070 |
| [02c6891e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653354194) | 1033.987 | 1630.11 | 353.64 | 0.1208 |
| [684a729b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653918327) | 1276.796 | 1450.88 | 353.44 | 0.3056 |
| [a1bda2f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51654459874) | 1310.151 | 1413.45 | 366.62 | 0.2422 |
| [06f937d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655045332) | 1308.436 | 1413.04 | 367.05 | 0.2144 |
| [da3f838c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655566295) | 1050.573 | 1625.60 | 357.67 | 0.1020 |
| [8f7a745f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656105423) | 1307.012 | 1410.00 | 366.95 | 0.5191 |
| [9adc037a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656813210) | 1308.227 | 1409.39 | 366.21 | 0.5547 |
| [b0066672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657289789) | 1312.615 | 1412.03 | 365.98 | 0.3460 |
| [2360278f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657884813) | 1310.875 | 1412.23 | 365.73 | 0.4891 |
| [6561fead](https://github.com/Layr-Labs/tpow.fast/actions/runs/51658488237) | 1309.207 | 1406.55 | 366.50 | 0.4970 |
| [320d2e0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51659053355) | 1310.544 | 1415.68 | 365.88 | 0.2896 |
| [29810068](https://github.com/Layr-Labs/tpow.fast/actions/runs/51659622338) | 1309.804 | 1417.50 | 366.02 | 0.3643 |
| [274d8a94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660182727) | 1310.753 | 1412.64 | 366.09 | 0.2923 |
| [1406677a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660763429) | 1306.677 | 1408.56 | 367.14 | 0.4114 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [8670f7d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661857741) | 755.006 | 1672.14 | 284.98 | 0.2182 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1efdd834](https://github.com/Layr-Labs/tpow.fast/actions/runs/51604875141) | 1308.638 | 1414.05 | 366.22 | 0.3045 |
| [1da5ba66](https://github.com/Layr-Labs/tpow.fast/actions/runs/51664189556) | 1304.550 | 1403.31 | 367.72 | 0.6838 |
| [ba34f88b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51664782693) | 1046.983 | 1625.44 | 359.01 | 0.1703 |
| [1884b6af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51665336335) | 754.941 | 1671.43 | 286.12 | 0.0635 |
| [2b74cf1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51665934353) | 1302.705 | 1403.72 | 367.64 | 0.1175 |
| [30503fe8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51584190312) | 1309.725 | 1413.65 | 366.03 | 0.2653 |
| [19284807](https://github.com/Layr-Labs/tpow.fast/actions/runs/51666514301) | 1310.218 | 1405.14 | 367.26 | 0.5034 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [10264e66](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667644959) | 1311.045 | 1406.92 | 366.75 | 0.5551 |
| [c0f293e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668206468) | 1312.739 | 1411.42 | 365.61 | 0.5142 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [47e4b114](https://github.com/Layr-Labs/tpow.fast/actions/runs/51669322924) | 1312.664 | 1412.64 | 365.44 | 0.3029 |
| [71a04874](https://github.com/Layr-Labs/tpow.fast/actions/runs/51671627068) | 1302.412 | 1418.11 | 367.61 | 0.4412 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [e2feb83d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674892036) | 1310.933 | 1406.55 | 366.64 | 0.4450 |
| [5b796222](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675460514) | 1313.441 | 1412.23 | 365.63 | 0.2504 |
| [648b48e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675991569) | 1311.934 | 1413.04 | 365.88 | 0.2202 |
| [f82865f3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51676542993) | 1310.205 | 1407.12 | 366.52 | 0.3614 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [3064a408](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800) | 1312.304 | 1415.27 | 365.78 | 0.2010 |

## What the setting changes

The square workers previously
loaded twelve bias pairs at step
fourteen, the middle worker
eleven and the side worker
twelve. All four now load ten at
that step. The remaining
twenty-two are read from shared
memory during conversion of the
current output tile. This makes
some registers available for
early reads. The conversion
order itself, including the
stores and the register resets,
stays fixed.

Split the 128 sums per thread
into four groups of 32. The
conversion needs eight
consecutive bias pairs for each
group, and each pair is used
twice. Before the first group I
read pairs ten through fifteen.
Before the first two stores I
read sixteen through
twenty-three. Before the next
two stores I read twenty-four
through thirty-one. I checked
the order in the preprocessed
source. The compiler can
interleave the resulting
operations with conversion work.

## Checks

I ran the four roles in a host
simulation using the candidate
source, including the bias
loads, conversion and packing.
The reference multiplies each
32-bit accumulator by the
existing multiplier, adds its
assigned bias and uses the high
byte. The simulation compared
every packed output with the
reference and checked its
destination, reset and read
counts. It used the original
layout and normal order within
each operand.

The address and undefined
behavior sanitizer run covered
208896 cases, 6684672 bias pair
loads including 2088960 in the
initial group, 1671168 stores
and 26738688 resets. I caught 20
out of 20 injected faults. I
also checked the half transfers
with 12582912 packed 16-byte
vectors and caught all 15
transfer mutations. The map and
the two half transfers still
agree exactly with the original
32 KiB request.

I compiled the original eleven
files of PR 2018 and this
version with CUDA 13.4.92. All
69 native kernel bodies matched
byte for byte. The same was true
for PR 2015 and a separate build
without the split. Compared with
PR 2013, the square worker uses
166 registers in place of 168,
the middle worker 163 in place
of 165 and the side worker 168
as before. None of the three
changed workers spilled. I
counted 36 and 14
five-dimensional transfers in
the square and middle workers,
unchanged.

For each of the last twenty bias
pairs I counted instruction
positions between the load and
the first multiply-add using
either register of that pair.
The median differences for the
two square conversions, in
compiled order, increased from
47.5 and 41.5 to 66 and 67.5.
The corresponding medians for
the middle and side conversions
rose from 49 and 51.5 to 68 and
68.5. This describes static code
order. Dynamic issue times may
differ.

These are local compiler and
host results. The actual input
order, power and timing in a
full run must be measured by the
ranked service.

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

This short check compares the two addresses with the packed vector
index. All-zero and all-one orientation masks exercise both possible
values at every position.

```bash
python3 - <<'PY'
for phase in (0,65535):
    seen=bytearray(2097152)
    for i in range(len(seen)):
        role,panel,col=i>>20,(i>>15)&31,(i>>11)&15
        t=((phase>>(panel//2))^(0x6996>>col)^role)&1
        z,w,h=(i>>8)&1,(i>>9)&1,(i>>10)&1
        sector=(col&1)*2+t+4*((col&2)+z)
        sector+=16*(((col&4)>>1)+w)+64*(4*panel+((col&8)>>2)+h)
        packed=sector*256+(i&255)
        y=64*(col&1)+32*t
        v=panel*4+((col&8)>>2)
        begin=y*128+16384*(col&2)+65536*((col&4)>>1)
        full=begin+262144*v+262144*h
        half=begin+262144*(v+h)
        source=half+65536*w+16384*z+16*(i&255)
        dst=h*16384+w*8192+z*4096+16*(i&255)
        assert full==half and source==packed*16
        assert dst==16*(i%2048)
        assert not seen[packed]
        seen[packed]=1
    assert all(seen)
PY
```

This check compares the bias reads with the first conversion using the pairs. It follows the source order.

```bash
python3 - <<'PY'
order="L2L3C0C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3"
ready=set(range(10))
used=set()
stores=set()
for op,x in zip(order[::2],map(int,order[1::2])):
    if op=='L':
        for j in range(4*x,4*x+4):
            if j<10:continue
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
