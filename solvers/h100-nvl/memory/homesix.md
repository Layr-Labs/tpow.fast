# Optimize pairs of six activation handles after single exchanges on PR 1964

## Purpose

This tests a host layout change
on the sixteen-page control of
zereraz PR 1964. The initial
classification of 0xChqrles
groups six allocation handles
when their observed page
patterns are close. At each
position a majority determines
the common parity for all six
planes of the second layer
output. A plane in the minority
may need a transfer between L2
halves.

I first apply HomeExchange from
espitau PR 1992. Its single
exchanges can stop at an
assignment where all single
moves are neutral or worse, but
a two or three handle exchange
at once reduces the number of
minority pages.

I added two passes through the
pairs of groups. A visit
considers all distinct
assignments of six of the twelve
handles to the first group up to
exchanging the entire groups.
For each combination of two
subsets of equal size, one in
each original group, exchange
those subsets and count minority
pages. Only a strictly better
result replaces the current one.
The search stops early on a pass
with no gain. This is a local
search. It does not give a
global optimum.

## Relevant controls

PR 1992 measured 1310.544 and
averaged 1310.765 in its last
three trials. That solver
combined a shorter run length
with a placement change and kept
a different opening ring from PR
1964. I used the single
exchanges as the first pass on
the PR 1964 layout. I kept its
opening ring, its probe, the map
validation, weight ordering and
all the dense paths.

My PR 1993 tested logical resets
in one closing kernel. It
reached 1309.804 and averaged
1309.800 in the final three
trials. PR 1964 was ahead by
3.718 and 4.163. Here I used the
original resets. The H100 NVL
results below use the 400 W
setting.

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

## Scoring and equivalence

There are 36 exchanges of one
handle, 225 of two and 200 of
three after excluding
complements. With the original
split these account for all 462
possibilities. I keep bit five
of the first group's movement
mask clear for triples. The two
complementary partitions have
equal cost because their roles
are symmetric in this objective.
The initial masks are visited in
ascending order. Keeping just
the first instance of the same
counters retains a mask with bit
five clear whenever one is
available.

Each of the 16 low bits holds a
page vote from a staying handle,
and each of the 16 high bits
holds one from a departing
handle. Three bit planes count
the votes. Flip the halves for
the second group before adding
the planes. The counts in each
half then describe a full group
of six in parallel at all
sixteen positions. Dissent for
zero through six ones is 0, 1,
2, 3, 2, 1, 0. Take the parity
plus two if the total is from
two to four.

If either group already agrees
on a position, no rearrangement
can improve that position. The
other group has all the
remaining votes and its minority
is already the smallest
possible. With three or fewer
total ones the sum of minority
counts is also fixed. The same
holds for three or fewer zeroes.
If no position passes both
filters the whole pair can be
skipped.

The final mapping uses only
swaps of equally many distinct
indices, each assigned once.
After the last swap the same
vote rule as in PR 1964 sets
every parity bit including ties.
I checked the identity on the
initial null order. No
allocation sizes, access checks,
probe thresholds or setup limits
change. A different result from
the second probe still triggers
the existing fallback if the
placement misses the threshold.

## Tests

I generated 2048 pairs of six
with a mix of random and
structured page orders and
evaluated 944128 nonoriginal
partitions with a separate
direct count. In 66 cases no
single exchange could improve
the initial pair while a larger
exchange did. The selected cost
always equalled the minimum
across all splits. I also ran
the smaller standalone check
below on a second set of 2048
random pairs.

I rejected a version which
skipped the initial single
exchanges. It lost against those
exchanges on three of 54
synthetic layouts. Local choices
early in the scan affect later
partners.

For this version I tested ten
instances of each of nine
patterns using 1932 handles or
30912 pages per instance. The
columns count minority pages
directly over those ten layouts.
I checked the chosen indices,
bit votes and dissent. The table
concerns probe bits generated on
the CPU. I have no observations
of the service's allocation
patterns.

| Page pattern | Original | After single exchanges | After both |
|---|---:|---:|---:|
| Identical | 0 | 0 | 0 |
| Pattern or inverse | 224 | 224 | 224 |
| One flipped bit in each | 19458 | 18028 | 8290 |
| Two flips with replacement | 31098 | 13650 | 8512 |
| Eight random patterns | 902 | 504 | 476 |
| 32 patterns | 4620 | 1424 | 1338 |
| 256 patterns | 32096 | 8920 | 8256 |
| Two complementary patterns with rare flips | 97 | 97 | 97 |
| Random bits | 93478 | 43882 | 43426 |

An independent uniform pattern
still fails the ninety percent
target here. The search can
increase setup time when most
groups have many different
patterns. The largest elapsed
interval for the candidate in
the ten instance per pattern CPU
test was 1.513 seconds rounded
up. Clean two-pattern inputs
took under a millisecond and did
not improve. If the measured
bits have very little noise or
if disagreements are probe
errors only, the change could
have no benefit. The objective
counts pages equally, including
padding. It does not model
traffic or prove a throughput
change.

A second run with address and
undefined behavior sanitizers
covered two instances of each
pattern and the full 2048 pair
test. I compared the candidate
against the eleven files of PR
1964 for CUDA 13.4.92. All 69
native kernel bodies were
identical with no stack. The
CUDA 12.8.93 build matched all
68 bodies of my compatibility
path with the same 80 stack
bytes in the opening kernel. I
ran the host vectors with the
staged files.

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

This also checks the balanced split minimum on one pair.

```bash
python3 - "$src/tpow_solver.cu" > "$r/test.cpp" <<'PY'
import sys
a=open(sys.argv[1]).read()
print('#include <bits/stdc++.h>')
print(a[a.index('struct HomeSix {'):a.index('#endif\n// order: probed')])
PY
cat >> "$r/test.cpp" <<'CPP'
int main(){
    std::mt19937 rng(62411991);
    for(int r=0;r<2048;++r){
        uint8_t o[192];
        for(auto& x:o)x=rng()&1;
        auto cost=[&](unsigned m){
            unsigned z=0;
            for(int q=0;q<16;++q){
                unsigned n[2]={};
                for(int h=0;h<12;++h)n[m>>h&1]+=o[16*h+q];
                for(auto v:n)z+=std::min(v,6-v);
            }
            return z;
        };
        unsigned p[12],m=0,t=0,best=cost(63);
        std::iota(p,p+12,0u);
        for(unsigned k=0;k<2048;++k)
            if(__builtin_popcount(k)==6)best=std::min(best,cost(k));
        HomeSix::refine(o,p);
        for(int i=0;i<12;++i){
            assert(p[i]<12);
            t|=1u<<p[i];
            if(i<6)m=t;
        }
        assert(t==4095&&cost(m)==best);
    }
}
CPP
g++ -std=c++17 -O3 -Wall -Wextra -Werror "$r/test.cpp" -o "$r/test"
"$r/test"
```
