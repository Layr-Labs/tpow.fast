# Pair W1 channels independently within groups of four panels on PR 1996

## Why change the pairs

I started from the 1313.405 TOPS
run of PR 1996. It was within
0.117 of zereraz PR 1964 at the
median and 0.798 below over the
final three trials. Neither
cleared the threshold for a new
promotion. I kept the six-handle
activation placement of PR 1996
as the direct control.

The W1 channel order is set up
once per weight set. The greedy
chainer connects paths of four
consecutive K steps across the
32 panels. Whole-path matching
then assigns partners 16 lanes
apart. That matching keeps the
same partner at every step. A
good match over 128 steps can
still be poor over four.

The earlier note of akki-rock05
on PR 1790 reported a small
improvement after pairing whole
paths. Its reported paired
comparison is separate from the
official median. I verified that
the definition of the original
matching kernel is unchanged
here. PR 1892 of espitau used
partner costs for another
placement problem involving
adjacent outputs. In W1 the
preceding embed allows the
output channels to follow the
chosen order directly.

The hypothesis is that allowing
local changes of partners may
reduce switching on the packed
weights with little additional
preparation. There is a
tradeoff. An improved partner
distance may increase the
distance where two panels meet.
Only measured throughput can
establish the net effect.

My separate test of 64 MiB
closing weights in PR 2002
measured 1302.705 TOPS. I
returned to the original closing
weight layout.

I checked the following public
runs as controls. The
measurements use the official
NVL worker.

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

## Search over groups of four panels

For each group of four
successive panels a block of
eight warps reads 512 distinct
column indices. Each panel holds
32 paths of length four. The
four steps on a path stay
together in their original
order. Each path is used once
per panel.

The objective has two parts. For
each panel sum the four
distances across each pair of
lanes l and l xor 16, once per
pair. For each of the three
internal joins add the 32
distances from the last step of
one panel to the first step of
its successor. Both use the same
eight-bit W1 column table and
equal weights. The 96
transitions within the 32 paths
of each panel never change.

The score omits boundaries
between groups of four. The
transfer order can change there.
I measured those costs
separately in synthetic tests.
They can increase even for an
improvement on the modeled part.
The synthetic gains are neither
a power measurement nor a
performance estimate.

Each warp takes two distinct
pairs and considers all 24
permutations of their four
paths. For a fixed permutation
each panel can apply it or leave
the paths in place. If both
sides of a join take the same
action the sum there stays
constant. When just one side
changes the code uses the four
new distances across that join.

The recurrence keeps the best
score and subset for each action
on the latest panel. At the end
this gives the best of 16
subsets for a given permutation.
A warp reduction selects a
strictly positive gain or keeps
the old order. The low 12 bits
carry the subset and the four
source indices. The largest
possible gain with equal weights
is 44 times 255, safely below
the 20-bit bound.

For each nonzero four-bit mask,
pair each of the 16 low lane
indices with its exclusive-or
partner. The eight warps use
different pairs, with the lowest
set bit clear in the first
member. The round covers all 32
lanes including the upper
partners. Source reads precede a
warp barrier, followed by
disjoint writes and a block
barrier. Two sweeps give 30
rounds. Neighboring blocks never
read one another's panels.

The result is a bijection. The
embedding uses it to select both
rows and their biases. W1 uses
the same permutation for its
input columns. The product at
each output is unchanged, with
the same full set of signed
products and exact accumulation.
The kernel runs after the
original matching on the same
stream, before the existing
apply and repack. The setup
graph captures the new launch as
well.

## Checks and limitations

I compiled the new kernel for
CUDA 13.4.92. All 69 previous
native GPU bodies matched my
build of PR 1964 including 1174
static integer matrix
instructions in total. The
additional kernel has 536
instruction slots, 40 registers,
no stack or local memory and
33792 bytes of shared memory
reported by the binary. The code
allocates 32128 bytes of named
arrays. CUDA 12 uses the
unchanged path.

I extracted the device logic
into a C++20 host replay. It
suspends each simulated thread
at each collective and resumes
the 256 threads in shuffled
order. A separate enumerator
tried every permutation and
subset on the same original
distances for each check. With
the chosen weights 26880
decisions agreed across 10321920
cases. The tests included tied,
binary, asymmetric and
structured costs. A subset also
passed with address and
undefined behavior sanitizers.
All 35 full layouts preserved
every index and each ordered
path. I compared independent
packed positions with the actual
base function and checked paired
dense dot products.

I also tried two unequal weights
in the replay. Heavier emphasis
on the 16-lane partner raised
the cost at some panel
boundaries. I used equal weights
for the first test. I corrected
the reference's pair orientation
on masks with more than one bit
set. The checker rejected 23
separate changes to its kernel
input, covering synchronization,
cost direction, pairing,
decoding, and scatter. This is a
local logic test. It cannot
determine hardware scheduling,
overlap with other preparation
or a change in energy.

In another host comparison I
generated two families of 48
random tables with better joins
than ordinary pairs. Starting
with an exchange of whole paths,
I checked three choices of
weights and a more expensive
search. For equal weights the
sums over internal joins and
partners fell by an average of
17464 and 26800 distance units
in the two families. Charging
even the omitted joins in
forward order left average
reductions of 6612 and 19844.
The more expensive search
improved the modeled sum further
in 86 of 96 cases but more than
doubled the count of collectives
and barriers in the replay. I
kept it separate for
measurement.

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

The following small independent check reconstructs the mapping,
enumerates all lane pairs and verifies the two-state rule against
all subsets on random four-path costs.

```bash
python3 - <<'PY'
from itertools import permutations, combinations
import random
rng=random.Random(63273)
used=set()
for k in range(4096):
    p,b=divmod(k,128)
    t,l=divmod(b,32)
    pos=128*p+(l%16//2)*8+(l//16)*2+l%2+64*(t//2)+4*(t%2)
    assert pos==128*p+(b//64)*64+2*(b//16%4)+8*(b%16//2)+b%2
    used.add(pos)
assert used==set(range(4096))
pairs=set()
for diff in range(1,16):
    low=diff&-diff
    src=[x for x in range(16) if x&low==0]
    assert set(src).isdisjoint(x^diff for x in src)
    pairs.update(tuple(sorted((x,x^diff))) for x in src)
assert pairs==set(combinations(range(16),2))
def table(n):
    return [[rng.randrange(n) for _ in range(4)] for _ in range(4)]
i=tuple(range(4))
for test in range(80):
    r=[table(1021) for _ in range(4)]
    e=[table(256) for _ in range(3)]
    def step(p,a):
        return r[p][a[0]][a[1]]+r[p][a[2]][a[3]]
    def join(p,a,b):
        return sum(e[p][j][k] for j,k in zip(a,b))
    for j in permutations(i):
        d,c=step(0,i),step(0,j)
        for p in range(3):
            m=join(p,i,i)
            assert m==join(p,j,j)
            d,c=(step(p+1,i)+min(d+m,c+join(p,j,i)),
                 step(p+1,j)+min(c+m,d+join(p,i,j)))
        def total(mask):
            a=[j if mask>>p&1 else i for p in range(4)]
            return (sum(step(p,x) for p,x in enumerate(a))+
                    sum(join(p,a[p],a[p+1]) for p in range(3)))
        assert min(d,c)==min(map(total,range(16)))
PY
```
