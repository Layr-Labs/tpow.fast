# Optimize all sixteen quartet orders on each hidden K32 path after PR 1996

## Longer coordination in setup

The earlier whole-path and local
partner changes affect only the
first input order. Here I test
the three later permutations
shared by W1 through W4. Each
order controls both output rows
and the input columns of the
next product. The search uses
the same distance data and
coefficients as the final
four-color refinement in the
current solver.

A single quartet can be locally
optimal because changing it
alone breaks a good K32 edge to
a neighbor. If the neighbor also
changes, both can have better
partners or better row links.
The coupled search of espitau PR
1857 considered the two ends of
one such edge with 24 times 24
orders. It measured 1309.725 on
an earlier worker. I tested
coordinated choices along the
whole path that contains the
edge.

I started with my PR 1996. I
kept its input and output
layouts, step scheduling, warp
roles, count of host rows and
setup graphs. The new launch
sits just after both passes of
the existing single-quartet
refinement and before repacking.
Neither the distance builder nor
the weight tables have changed.

I also checked the recent
changes to the first two
weights. The dense
three-dimensional loads of PR
2003 reached 1310.218 with a
final-three average of 1309.567.
PR 2004 combined two half
transfers with a different host
exchange. Its median of 1313.300
was 0.105 below PR 1996 but the
last three averaged 1313.564, up
0.400. These are separate
comparisons. The transfer path
here remains the one in PR 1996.

PR 2005 tested W1 partner
choices on my PR 1996. Its
median was 1311.045 TOPS, 2.360
below that control. The last
three averaged 1309.653, 3.512
below PR 1996. I used my earlier
placement with the original
input search here.

The measured references below
come from the public NVL runs.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [841fd5e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631188071) | 1312.420 | 1414.66 | 365.15 | 0.3172 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [fd86cf3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633094766) | 1310.896 | 1412.64 | 366.11 | 0.4850 |
| [a3c48b88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633646359) | 1312.470 | 1412.03 | 365.96 | 0.1756 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |
| [7874839e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51636686751) | 1308.701 | 1403.51 | 367.47 | 0.7317 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [1b54fcff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638915684) | 1311.594 | 1409.19 | 365.58 | 0.2847 |
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [9b9a41bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642264172) | 1312.924 | 1411.42 | 365.61 | 0.1926 |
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

## Which terms move

Number the 1024 quartets from
zero. For fixed lane-pair index
s in 0 through 7 and four
consecutive panels, the sequence
in each panel starts at 32 times
the panel number plus twice s.
Add offsets 0, 1, 16, 17 in that
order. For W4 as the next
weight, reverse only the order
of the four panels. The
endpoints and internal joins
then give exactly the 960 links
used by the K32 term of the
existing refinement, once each
per layer.

Use the low bit of s for color
bit zero. Color bit one is the
exclusive-or of bits one and
two. The row neighbors at plus
and minus two quartets have the
opposite low bit. The other
column links at q xor 4 and q
xor 8 change the high color bit.
The K16 partner stays inside its
quartet. Thus for one color all
costs to other paths have fixed
endpoints.

One 256-thread block owns a
path. There are 16 blocks for
each of the three active layers
per color. A block records the
four channels of each quartet in
its index table and computes the
fixed links, row arcs, K16 links
and K32 joins. The per-state
price for one quartet includes
every incident edge to a fixed
neighbor. Consecutive quartets
pay the four K32 distances
between their corresponding
slots, each with coefficient 16.

For each of 24 orders at
position t keep the cheapest
prefix ending in that order.
Test each of the 24 orders at t
minus one, charge the join, take
the minimum and add the current
price. Eight lanes split those
24 predecessor choices into
three per lane. Ties in the
reduction take the smaller
predecessor. Two rows of prefix
prices suffice. A table records
predecessors to recover all
sixteen orders. If the best
total ties the original total
the block retains the entire
original path.

A bound on the total is 255
times the sum of 16 times 292
and 15 times 64. Even after
shifting left five to pack the
predecessor, it fits in 32 bits.
The index scatter follows the
last block barrier. Each quartet
still contains exactly its
original four channels. The same
row and bias order and the
matching column order preserve
all dense products. This is
optimal only on a fixed path for
these costs, with the other
colors held fixed.

## Measurements available before submission

I compared the CUDA 13.4.92
binaries for two possible
starting points. Both emitted
the same extra kernel, with 856
slots, 38 registers, 9216 bytes
of reported shared memory and no
local or stack allocation. For
this build all 69 previous
native kernels matched the
parent, including the 1174
static integer matrix
instructions. The preprocessed
path performs the four launches
only when the existing distance
and column refinement is active.
The CUDA 12 build uses the
unchanged compatibility path.

A host test ran the kernel logic
with C++20 coroutines. Threads
resumed in shuffled order and
the test synchronized individual
warps separately from the whole
block. I compared each path with
an independent search using
lexicographic permutations. All
1152 path decisions across six
inputs matched the optimal cost.
There were 20736 block barriers,
313344 warp collectives and
2635776 table reads. I checked
ties, bounds, all 24
orientations, reconstruction,
ownership by color, forward and
reverse edges and paired dense
dot products. One full synthetic
layout also passed address and
undefined behavior sanitizers.
The checker caught 28 separate
changes to addresses,
coefficients, reconstruction,
reductions and barriers.

For another test I used eight
sets of synthetic symmetric
tables. Starting after two
passes of the previous
single-quartet rule, I compared
two more such passes with one
pass over all four colors using
the new paths. I recomputed the
entire cost after each
alternative with one copy per
edge. Each global difference
with the new search equaled the
sum of the individual path
savings. The new search improved
1513 of 1536 paths. It reduced
the cost by 273010 on average
against 95093 for two more local
passes, from about 135.5
million. The gain is small
relative to the total.

This test measures the objective
on synthetic data. It does not
account for the distribution
after actual weight preparation,
the setup time of the four new
launches or the response of
clock speed to switching. The
ranked device could lose
throughput even when the
objective improves.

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
