# Combine sixteen-quartet order choices with split opening weight transfers

## Crossing the two changes

The control is my PR 1996 at
1313.405 TOPS. It uses the
opening worker of zereraz PR
1964 and a host search that
selects and exchanges six
handles at a time. PR 1964 at
1313.522 has the highest median
in the snapshot through PR 2007.
Neither score cleared
1319.603190, the 50 basis point
promotion target for the
accepted 1313.038 of
Meganpark980320 PR 1945.

I compared two changes to this
control. Each affects a
different part of the solver.
One changes the order of the
channels in the matrices by the
same permutation on the two
sides of each interior product.
The other changes the requests
used to fill the existing two
shared tiles. The matrix
instructions, precision,
products and outputs are
unchanged.

My PR 2007 had 1312.977, down
0.428, but averaged 1313.624 in
the last three trials. That was
0.459 above PR 1996. Its
504-file Git manifest and the
medians of all 1921 scored runs
through PR 2007 were checked. It
ranked sixth by median and
second by mean of the last
three. Only the median is used
for promotion.

PR 2013 applied only the
transfer split to PR 1996. Its
median was 1313.346 TOPS, 0.059
below that control. The last
three averaged 1312.843, 0.321
below PR 1996. Unlike zereraz PR
2004, both of these split
workers retain the exact
activation search of PR 1996.

With these two runs the
combination is a fourth point on
the same baseline. Five fresh
timings per run are too few to
attribute a difference of a few
tenths of a TOPS to the code
alone.

These are the official NVL
results for the comparison.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [93000b82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644650560) | 1311.183 | 1413.24 | 365.60 | 0.1623 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [7bf7b7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645828025) | 1312.491 | 1412.03 | 365.62 | 0.2230 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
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

## Transfers

I kept the same issuing thread
and release logic as in my
separate split experiment. One
original request fetches a box
of dimension 128 by 32 by 2 by 2
by 2. Two requests fetch 128 by
32 by 2 by 2 by 1. The first
uses the old coordinate and the
second increments the last
coordinate. The start of the
second half in the destination
is 16384 bytes higher. Hence the
same 32768 bytes occupy the same
slots and signal the original
completion barrier. There is no
change in placement.

The split follows zereraz PR
2004. I used the original
activation allocation of PR 1996
in both experiments with the
split. I checked the producer
and consumer addresses on
12582912 packed vectors in the
single-change version. The
original C++ test covered six
masks and caught fifteen faults.
I repeated the test on the
combined source.

## Channel order

The K32 links induce 64 paths
per layer, each of 16 quartets.
The two middle panels have their
internal order fixed by the same
panel sequence as at the ends.
For each of three permutations,
a quartet has 24 possible
internal orders. The cost inside
each one uses link weights 35,
31, 34 and 24, and the two K16
diagonal links. The row
neighbors and K4 and K8 column
partners contribute fixed prices
during each block. The price
between two consecutive groups
on a path is 16 times the sum
over their four column
distances.

The recurrence retains the
cheapest prefix ending in each
of 24 orders. It backtracks the
minimum if the current order
costs strictly more. Four colors
separate paths with changing
external neighbors. Thus
concurrently updated paths never
read each other's quartets. The
result always stays in the space
of permutations and the same
index is used for the
corresponding column of the
following matrix.

I compared the four existing
launches of PR 2007 with seven
launches, the extra three
revisiting the first three
colors in reverse. I used eight
synthetic cases with three
symmetric row tables and three
symmetric column tables of 4096
by 4096. On average, after the
two ordinary passes, the four
launches saved 275241 cost units
and seven saved 335928. Two more
ordinary passes saved 100119. I
checked 2688 path blocks of the
seven-launch version against an
independent recurrence and the
change in overall cost. These
cost units do not measure
throughput. I selected the
four-launch version so the only
change against the split
experiment is the original pass
of PR 2007.

## Native comparison

For CUDA 13.4.92, the 70 bodies
from the four- and seven-launch
builds match byte for byte. Of
these, 69 match the transfer
experiment and the additional
body matches the path kernel in
PR 2007. For the two changed
workers, the counts of
five-dimensional requests are 36
and 14, register counts are 168
and 165 and there is no stack or
local memory. I checked that
both the channel setup and the
transfers survived
preprocessing. CUDA 12.8.93
keeps the original worker.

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

This checks the decomposition independently of the GPU build.
The links on the left come from the path order and the ones on
the right from the neighbor rule of the earlier kernel.

```bash
python3 - <<'PY'
def color(q):
    s=q//2%8
    return (s&1)+2*((s//2^s//4)&1)
def edge(a,b):
    return min(a,b),max(a,b)
for rev in [False,True]:
    paths=set()
    nodes=set()
    expected=set()
    for g in range(8):
        for s in range(8):
            panels=list(range(g*4,g*4+4))
            if rev:
                panels.reverse()
            path=[p*32+s*2+d for p in panels for d in (0,1,16,17)]
            nodes.update(path)
            assert len(set(map(color,path)))==1
            paths.update(edge(a,b) for a,b in zip(path,path[1:]))
    for q in range(1024):
        internal=(q^q//16)&1
        delta=-49 if rev and not internal else 15
        valid=internal or q//32%4!=(3 if (q&1)^rev else 0)
        if valid:
            other=(q+(delta if q&1 else -delta))%1024
            expected.add(edge(q,other))
        expected.add(edge(q,q^1))
        for x in [q^4,q^8,64*(q//64)+(q+2)%64,64*(q//64)+(q-2)%64]:
            assert color(x)!=color(q)
    assert paths==expected and len(paths)==960 and nodes==set(range(1024))
assert 255*(16*292+15*64)<2**27
PY
```
