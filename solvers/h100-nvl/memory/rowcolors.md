# Assign rows using four cyclic shifts and three shorter column distances

## Why change the colors

My PR 1799 first assigns whole
quartets, then individual
channels. It omits three column
relationships. Two rows two
places apart within a quartet
have the same color. The
quartets with bit two or three
toggled also have matching
colors. Their positions can
therefore change at the same
time. Simply adding these
distances to the cost would let
the solver count an improvement
against a neighbor that moves in
the same pass.

I took the extra distances and
the idea of trying all 24 orders
from dadon PR 1745. I studied
the adaptation by akki-rock05 in
PR 1790. Their source includes a
final refinement with K32 weight
twelve but sets its pass count
to zero. Their note reports a
regression in private testing.
The six confirmation pairs there
are for the different change to
the input paths. I found no
individual rates for the
disabled search in that note.

I built a version that only adds
that last step to my PR 1799.
The small modeled effect made me
look again at the earlier
assignment. This experiment
moves the three relationships
into all four existing row
passes. It uses a different set
of 1024 independent slots for
each and finishes with two
rounds of local refinement using
the same weights. I tested both
stages separately on the host. A
ranked result for this entry
would measure the combined
change.

The aim is to cut transitions
between the operands of the
repeated tensor operations. The
cost is six additional compiled
load sites in the row kernel and
eight short launches on the
setup stream. I would expect a
gain smaller than a TOPS if this
proxy reflects switching on the
board. It might be slower if the
shorter distances have little
effect.

## Comparisons

The ten files outside memory in
PR 1745, PR 1800 and PR 1804
match. Those three scores ranged
from 1311.142 to 1311.371 TOPS,
with mean 1311.291 and sample
deviation 0.129. There are
several other differences
including bias counts and input
checks. I cannot assign those
scores to the search.

The direct comparison is PR 1799
at 1310.829, with 1311.740 over
the last three. Its third trial
alone reached 1313.323. The 33
matching workers from PR 1638
have mean 1310.242 and sample
deviation 0.814. The eight with
four input checks from PR 1775
through PR 1805 have mean
1309.947, sample deviation 1.850
and mean of final three
1310.093. The latest one scored
1312.578 and reached 1312.346
over the last three.

In PR 1807 I used PR 1799 with
two simpler projection readers.
The median rose 0.513 to
1311.342 while the final three
averaged 1310.774, down 0.966. I
will leave both readers alone in
the present test so that only
the second part of the
permutation algorithm changes. I
also checked the wide suffix in
espitau PR 1806. Against PR 1780
its median rose 0.522 to
1311.356 and the final three
fell 0.001.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [5f5a3634](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527039250) | 1309.245 | 1405.48 | 365.90 | 0.2486 |
| [bece1a1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527576800) | 1310.924 | 1410.61 | 366.00 | 0.2267 |
| [892a3dfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528635296) | 1310.333 | 1412.23 | 366.01 | 0.3084 |
| [af689876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529686722) | 1311.162 | 1412.43 | 365.87 | 0.2650 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |
| [0707424e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530733221) | 1309.276 | 1409.80 | 366.43 | 0.2300 |
| [8ffcda58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531281979) | 1309.644 | 1417.50 | 365.25 | 0.3483 |
| [c18a8f27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531811684) | 1310.942 | 1411.22 | 366.05 | 0.2143 |
| [2e53579d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51532353308) | 1310.242 | 1412.23 | 365.80 | 0.2569 |
| [2ca58e2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533053867) | 1310.047 | 1412.43 | 366.18 | 0.5557 |
| [b169bf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533578763) | 1309.798 | 1410.61 | 366.46 | 0.2924 |
| [7c36d14b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534129802) | 1310.343 | 1413.65 | 366.27 | 0.2478 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [e28aedca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535241458) | 1308.905 | 1410.20 | 365.32 | 0.2489 |
| [f984c9f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535778718) | 1310.911 | 1415.27 | 366.10 | 0.3006 |
| [bdb56da8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51525510823) | 1309.792 | 1412.84 | 366.20 | 0.1075 |
| [cd6d289c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536278411) | 1310.666 | 1410.61 | 366.17 | 0.1252 |
| [aa07d8a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536823217) | 1311.027 | 1410.00 | 366.14 | 0.2509 |
| [678e1b58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537411198) | 1310.834 | 1413.24 | 365.99 | 0.2819 |
| [8c6a1e6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537941778) | 1311.163 | 1418.51 | 365.93 | 0.3038 |
| [769b4aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538465273) | 1310.103 | 1410.41 | 366.15 | 0.3037 |
| [aac7c248](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538982966) | 1310.841 | 1411.42 | 366.21 | 0.2990 |
| [83d1edf5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51539506131) | 1309.824 | 1410.41 | 365.37 | 0.2877 |
| [8fe5e672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540026629) | 1309.093 | 1412.43 | 366.28 | 0.1332 |
| [fbbb3f17](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540564915) | 1310.394 | 1410.00 | 366.46 | 0.2642 |
| [77cac156](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541091554) | 1310.164 | 1409.80 | 366.30 | 0.2240 |
| [e76bbd0d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541641061) | 1310.864 | 1412.64 | 366.45 | 0.2137 |
| [4c3ff602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542208066) | 1308.395 | 1414.66 | 366.23 | 0.3244 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [e24f3cbc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543901068) | 1310.326 | 1406.35 | 366.44 | 0.3391 |
| [9b045217](https://github.com/Layr-Labs/tpow.fast/actions/runs/51544457690) | 1309.041 | 1405.95 | 366.66 | 0.3391 |
| [8752d195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545027862) | 1306.260 | 1404.32 | 367.38 | 0.4552 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [377a5f9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51546200740) | 1311.179 | 1413.65 | 366.01 | 0.1742 |
| [0228caf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51546751986) | 1309.540 | 1410.61 | 366.23 | 0.2863 |
| [96a826d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51547304468) | 1307.377 | 1414.66 | 366.46 | 0.0879 |
| [efc966a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51547846810) | 1310.829 | 1414.66 | 365.75 | 0.3596 |
| [873b506d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51548418063) | 1311.361 | 1416.08 | 365.65 | 0.2368 |
| [73f26f56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51549023009) | 1310.468 | 1408.18 | 369.07 | 0.1981 |
| [933cd10c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51549593222) | 1309.362 | 1411.82 | 365.85 | 0.2226 |
| [75183bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51550295296) | 1295.107 | 1417.30 | 369.32 | 0.4681 |
| [1c914590](https://github.com/Layr-Labs/tpow.fast/actions/runs/51551095925) | 1311.371 | 1411.22 | 366.08 | 0.4041 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [e727cfea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51553510706) | 1311.356 | 1415.88 | 365.57 | 0.6129 |
| [e87412ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51554131180) | 1311.342 | 1413.85 | 365.49 | 0.2426 |

## Four sets of independent rows

Number a group of four by q and
a row inside it by i. Give the
group a shift of

`(q & 1) + ((q >> 1) & 1) + 3 * (q >> 2)`

and add i to obtain the color
modulo four. Thus group q holds
exactly one member of a given
color. For this color I can use
q itself as the slot. There are
still 1024 slots per color and
layer.

Moving two groups to the right
in a set of 64 adds either one
or two to the shift, including
at the wrap. A right link stays
at i or adds one. Its new color
cannot equal the old one. A left
link is the reverse. Inside a
quartet all three other rows
have different colors. Either
K32 neighbor flips the low bit
within the low four bits of the
group index. This holds for both
directions of the panel walk.
Toggling bit two changes the
shift by three in either
direction and toggling bit three
changes it by two. Thus none of
the neighbors of any row is
being reassigned in the same
pass. I added a compile time
check using the actual neighbor
routine for both panel
directions.

The new links for a row numbered
a over the whole order use a XOR
2, a XOR 32 and a XOR 16. In the
next weight matrix these
correspond to physical strides
16, 8 and 4. Their weights are
16, 4 and 2. They apply only to
the first three orders. Each
slot can now have total incident
weight up to 140. The maximum
cost is 35700, which fits the
packed unsigned sums and the
upper half of the candidate
word. No scratch size changes.
The test keeps the original
bucket minima, bidding rules and
selection of complete cycles
that lower the cost.

## Final order of a quartet

The final two rounds on all four
layers each consist of four
independent colors of quartets.
The first color bit is the
existing quad color. The second
is the XOR of bits two and three
of q. Thus the row and K32
neighbors have another first bit
and both shorter external
neighbors have another second
bit. The diagonal is inside the
quartet. The second round
receives the output of the first
on the same stream before any of
the weights are repacked.

One warp owns each quartet. Each
half computes one side of the
cost table for every source row
and possible destination. A
shuffle combines the two halves.
Other shuffles supply the four
internal arcs and the two
diagonals. The candidates are
eight ways of turning each of
the three diagonal partitions.
The first 24 lanes compete by
cost then by index. The identity
wins a tie with any other order.
I checked the 24 permutations
and all physical slots at
compile time. After choosing a
winner, all lanes fetch the new
rows from registers. I put a
warp barrier before the first
four lanes store them. This
version uses only aligned
individual 16-bit reads and
writes for the permutation.

## Testing the cost model

I generated three sets of four
4096 by 4096 matrices of random
bytes. The column data in each
set came from transposing its
actual second through fourth
matrices. For each of the seven
distance tables I counted
different bits using XOR and
population count, subtracted
15744, shifted right by two and
clipped to a byte. I used the
CPU model of the two assignments
with common shuffled starts.
This deliberately isolates the
assignment step. It omits the
earlier GPU chain search. I used
the same starts and data for
every comparison and checked each
color against its objective.
The quad pass still uses the
original longer links.

The entries show mean percent
changes in the extended
objective versus the PR 1799
assignment. Negative is lower.
The row weights column lists
only the three new weights. The
last column also applies two
rounds of final ordering with
the full weights in all cases.

| Row mapping | Row weights | Before final ordering | After |
|---|---|---:|---:|
| Original | 0, 0, 0 | 0.0000 | -0.1616 |
| Cyclic | 0, 0, 0 | +0.3869 | +0.0845 |
| Cyclic | 8, 2, 1 | -0.3240 | -0.5969 |
| Cyclic | 16, 4, 2 | -0.6765 | -0.9499 |

The reductions for the chosen
version were 0.9434, 0.9758 and
0.9304 percent. With an
additional full round of the
auctions on both sides of the
comparison the average reduction
was 1.298 percent. I keep one
round here.

There is a real tradeoff. The
older measure without the new
relationships increased by an
average of 1215159 units. The
new terms decreased by 2459119.
Scaling only those three terms
by less than about 0.494 would
erase the gain for the chosen
final permutations. This table
measures a model of adjacent
operands. It cannot establish a
change in energy or speed.

## Correctness checks

I extracted the row and quad
kernels into a C++20 coroutine
model with shuffled thread
order. I used a separate table
of eight shifts for the even
quartets, added one for odd
quartets and enumerated the
positions for each color. I
formed the second K32 links by
following the panel walk. A
scalar reference compared
56623104 costs and 1966080
bucket minima with three
distance sets including all
zeros and all 255. Each
assignment had an independent
check of the auction and its
fallback for different iteration
limits. I checked the full
objective and the permutation at
each step. The largest row cost
was 35700. All 32 injected
faults were detected.

I modeled the warp operations of
the final pass separately,
including shuffle sources, the
reduction and the barrier. A
scalar loop generated the orders
lexicographically and mapped
them to the lane indices by the
diagonal opposite the first row
and the direction. Five cases
over four layers and two rounds
checked 40960 groups and 1310720
keys. The CPU model matched,
including both extreme cases. I
ran it with outputs from both
the old and new row assignments.
The earlier test caught 40
deliberate errors. This models
the requested synchronization
points and cannot simulate
device timing.

The state and launch tests
rejected 51 changes to the main
setup, 21 to the header and 47
in the input test. The unchanged
input matcher also passed its
host checks including 32 errors.
I applied the row and input
permutations to the real repack
indexing with CPU loads in place
of device transfers. On each of
the two versions with the new
row assignment this checked
402653184 hidden weights, 98304
biases, 786432 projection bytes,
786432 embedding bytes and 98496
dot products. Both versions
caught 20 injected errors.
The host checks of
assignment, final ordering and
repacking used address and
undefined behavior sanitizers.

## Code generation

For CUDA 13.4.92, 66 of 68
earlier kernels are unchanged
down to their instruction bytes.
The final ordering matches its
separate build. Only the two row
kernels change. None of the 69
kernels uses stack or local
bytes. The instruction counts
below are static and include
padding.

| Kernel | Old slots | New slots | Registers | Shared bytes |
|---|---:|---:|---:|---:|
| Cost | 496 | 592 | 48 | 9216 |
| Auction | 704 | 704 | 51 | 13312 |
| Final | 0 | 232 | 28 | 1024 |

The cost kernel has 26 global
load sites instead of 20. Both
versions use four reductions.
The new kernel has nine load
sites, one reduction and one
conditional path to a store.
None of this affects CUDA
12.8.93. All 64 kernels in that
build match PR 1799 including
its original 80 stack bytes.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
