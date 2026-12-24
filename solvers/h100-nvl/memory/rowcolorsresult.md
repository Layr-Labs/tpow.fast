# Assign rows using four cyclic shifts and three shorter column distances, 2026-12-24 UTC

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

## Official result

[Run 51557220186](https://github.com/Layr-Labs/tpow.fast/actions/runs/51557220186)
for submission 626e44a0-e57d-4d86-8cf6-da6b01f64760 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17755949003 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowcolors.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowcolors.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 626e44a0-e57d-4d86-8cf6-da6b01f64760 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| 774c1fde | 1310.461 | 78.4472 | 0.4061 | 1415.88 | 365.70 | 65 | 1.98520 |
| dd2ee0ff | 1310.193 | 78.4312 | 0.2071 | 1413.85 | 365.71 | 66 | 1.98449 |
| fd65ca02 | 1309.688 | 78.4009 | 0.0846 | 1411.62 | 366.57 | 66 | 1.98477 |
| 9fb4f456 | 1310.010 | 78.4202 | 0.1546 | 1412.03 | 366.35 | 66 | 1.96215 |
| 0af1597b | 1310.381 | 78.4424 | 0.3445 | 1413.65 | 366.58 | 66 | 1.98438 |
| 268ff860 | 1309.376 | 78.3823 | 0.2077 | 1411.82 | 366.70 | 66 | 1.98485 |
| 05fee160 | 1310.435 | 78.4457 | 0.2043 | 1417.09 | 365.98 | 65 | 1.98591 |
| 0464ce92 | 1310.377 | 78.4422 | 0.0959 | 1414.86 | 366.17 | 66 | 1.98404 |
| 41372ed9 | 1308.288 | 78.3171 | 0.2170 | 1409.39 | 366.90 | 66 | 1.98562 |
| 3a65232c | 1309.863 | 78.4114 | 0.2256 | 1413.24 | 366.56 | 66 | 1.98406 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| 360a27e3 | 1309.425 | 78.3852 | 0.5780 | 1413.70 | 367.38 | 66 | 1.98454 |
| ec5a8a0a | 1310.710 | 78.4621 | 0.3781 | 1413.65 | 366.25 | 66 | 1.98466 |
| d1f7ef51 | 1305.884 | 78.1732 | 0.3770 | 1405.74 | 366.93 | 66 | 1.98478 |
| 488979a2 | 1309.347 | 78.3805 | 0.3732 | 1414.05 | 366.48 | 66 | 1.98430 |
| 17105b00 | 1308.494 | 78.3295 | 0.1420 | 1412.64 | 366.90 | 66 | 1.98441 |
| c9b82d84 | 1311.088 | 78.4848 | 0.6358 | 1416.89 | 365.85 | 65 | 1.98588 |
| ffce813b | 1310.405 | 78.4439 | 0.2471 | 1412.84 | 366.91 | 66 | 1.98505 |
| 60efeeb9 | 1305.435 | 78.1464 | 0.6037 | 1402.09 | 367.63 | 66 | 1.96184 |
| 97d1f8b8 | 1310.024 | 78.4211 | 0.3117 | 1416.37 | 365.46 | 66 | 1.98432 |
| 4d5c2fdc | 1309.167 | 78.3698 | 0.2313 | 1416.49 | 365.98 | 66 | 1.98428 |
| a34658bd | 1308.148 | 78.3088 | 0.1923 | 1413.65 | 366.35 | 66 | 1.98388 |
| 1a2d04c1 | 1307.102 | 78.2462 | 0.2859 | 1412.64 | 366.90 | 66 | 1.98477 |
| b57a12c2 | 1307.141 | 78.2485 | 0.3735 | 1408.78 | 366.91 | 66 | 1.98486 |
| cbe894b5 | 1307.319 | 78.2591 | 0.3768 | 1404.25 | 367.09 | 66 | 1.98481 |
| 8c3a3643 | 1305.133 | 78.1283 | 0.2121 | 1413.08 | 367.45 | 65 | 1.98598 |
| f50af4f5 | 1307.804 | 78.2882 | 0.1127 | 1408.99 | 366.71 | 66 | 1.98352 |
| 9ad350d2 | 1309.817 | 78.4087 | 0.3025 | 1411.42 | 366.47 | 66 | 1.98574 |
| fa81876f | 1310.129 | 78.4274 | 0.2697 | 1412.43 | 366.53 | 66 | 1.98447 |
| f0a14527 | 1310.184 | 78.4307 | 0.4648 | 1410.82 | 366.09 | 66 | 1.98495 |
| 6bb15188 | 1309.962 | 78.4173 | 0.1714 | 1415.07 | 366.15 | 65 | 1.98405 |
| 80983d4d | 1308.643 | 78.3384 | 0.3643 | 1411.82 | 366.65 | 66 | 1.98394 |
| ccee0d58 | 1308.771 | 78.3460 | 0.3390 | 1411.01 | 366.74 | 66 | 1.98379 |
| 88217739 | 1307.982 | 78.2988 | 0.3840 | 1410.00 | 366.61 | 66 | 1.98433 |
| 152b504a | 1308.895 | 78.3535 | 0.5050 | 1413.45 | 366.31 | 66 | 1.98466 |
| 189a8dd6 | 1309.674 | 78.4001 | 0.2237 | 1411.62 | 366.12 | 66 | 1.98486 |
| 1b8d7fd7 | 1308.310 | 78.3185 | 0.2868 | 1411.42 | 366.44 | 66 | 1.98400 |
| 4838c2bf | 1303.529 | 78.0323 | 0.3896 | 1411.85 | 367.59 | 66 | 1.98440 |
| 39d958e6 | 1309.167 | 78.3698 | 0.1217 | 1411.82 | 366.44 | 66 | 1.98527 |
| 24061f9b | 1309.909 | 78.4142 | 0.2165 | 1414.86 | 366.41 | 66 | 1.98365 |
| 23849ae6 | 1306.676 | 78.2206 | 0.5665 | 1406.76 | 366.58 | 66 | 1.98425 |
| 618ac606 | 1309.321 | 78.3790 | 0.1746 | 1413.24 | 369.18 | 66 | 1.98417 |
| 67402323 | 1309.230 | 78.3735 | 0.2910 | 1413.04 | 366.24 | 66 | 1.98430 |
| 07818e3f | 1309.164 | 78.3696 | 0.2615 | 1411.42 | 366.40 | 66 | 1.98543 |
| 834e1b0e | 1301.477 | 77.9094 | 0.1541 | 1399.86 | 368.58 | 66 | 1.97826 |
| bd2f0f28 | 1308.686 | 78.3410 | 0.4189 | 1411.01 | 366.61 | 66 | 1.98481 |
| 6db0c448 | 1308.181 | 78.3107 | 0.1089 | 1410.41 | 366.60 | 66 | 1.98462 |
| 15d7c605 | 1307.099 | 78.2460 | 0.3024 | 1408.99 | 367.28 | 66 | 1.98430 |
| 40f1746f | 1308.587 | 78.3350 | 0.1392 | 1413.24 | 366.72 | 66 | 1.98418 |
| 2b35507a | 1307.247 | 78.2549 | 0.1762 | 1404.25 | 367.42 | 66 | 1.98447 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |
| 6c1db16c | 1305.281 | 78.1371 | 0.1012 | 1406.35 | 367.13 | 66 | 1.98493 |
| d47a7e70 | 1308.856 | 78.3511 | 0.2508 | 1410.20 | 368.91 | 66 | 1.98372 |
| 251a566d | 1309.626 | 78.3973 | 0.3330 | 1407.33 | 366.48 | 66 | 1.98476 |
| a2c9d43c | 1307.988 | 78.2992 | 0.3057 | 1406.76 | 367.01 | 66 | 1.98509 |
| c36d0d82 | 1308.359 | 78.3214 | 0.2893 | 1411.01 | 366.71 | 66 | 1.98464 |
| b4e53e82 | 1309.940 | 78.4161 | 0.0859 | 1415.88 | 365.90 | 65 | 1.98406 |
| a5eca9e7 | 1306.967 | 78.2381 | 0.2243 | 1416.49 | 366.35 | 66 | 1.98520 |
| a2dcadf9 | 1308.877 | 78.3524 | 0.3667 | 1408.77 | 366.83 | 66 | 1.98443 |
| c53c22d8 | 1310.135 | 78.4277 | 0.2559 | 1411.62 | 366.29 | 65 | 1.98516 |
| 8e8f13b6 | 1308.706 | 78.3422 | 0.1834 | 1410.61 | 366.92 | 66 | 1.98564 |
| 945eb6cf | 1309.269 | 78.3759 | 0.2898 | 1411.01 | 366.26 | 66 | 1.98407 |
| 0442d84d | 1310.301 | 78.4376 | 0.2434 | 1411.23 | 366.57 | 66 | 1.98552 |
| ddd32b64 | 1309.970 | 78.4179 | 0.2160 | 1410.20 | 366.25 | 66 | 1.98376 |
| ba21c9a8 | 1307.726 | 78.2835 | 0.2255 | 1412.03 | 366.53 | 66 | 1.98469 |
| f0ef965e | 1309.925 | 78.4152 | 0.1973 | 1410.61 | 365.97 | 66 | 1.98415 |
| f050b374 | 1308.656 | 78.3392 | 0.2233 | 1407.95 | 369.41 | 66 | 1.98466 |
| df583862 | 1306.609 | 78.2166 | 0.5526 | 1407.77 | 366.83 | 66 | 1.98444 |
| 41862121 | 1309.768 | 78.4057 | 0.1621 | 1413.85 | 366.05 | 66 | 1.98490 |
| 57b5e67c | 1310.489 | 78.4489 | 0.2136 | 1412.23 | 366.23 | 66 | 1.98451 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 0e4e4442 | 1308.676 | 78.3404 | 0.2569 | 1407.97 | 366.03 | 66 | 1.98517 |
| e2a9792f | 1309.535 | 78.3918 | 0.2691 | 1410.81 | 366.35 | 66 | 1.98373 |
| db8ed97f | 1308.123 | 78.3073 | 0.3202 | 1413.65 | 366.78 | 66 | 1.98481 |
| 1669e4b9 | 1309.141 | 78.3682 | 0.2948 | 1412.84 | 366.05 | 66 | 1.98543 |
| 10084ec8 | 1306.492 | 78.2097 | 0.3066 | 1415.47 | 367.16 | 66 | 1.98379 |
| a767e4c6 | 1309.455 | 78.3870 | 0.2452 | 1411.62 | 367.04 | 66 | 1.98471 |
| 22e8ac71 | 1310.638 | 78.4578 | 0.4480 | 1411.01 | 366.37 | 66 | 1.98381 |
| 522fbeee | 1309.957 | 78.4170 | 0.1565 | 1412.84 | 366.47 | 66 | 1.98404 |
| 44054d42 | 1306.819 | 78.2292 | 0.1066 | 1417.50 | 366.77 | 66 | 1.98449 |
| 78917eac | 1310.425 | 78.4451 | 0.2196 | 1410.81 | 366.17 | 66 | 1.98460 |
| e09c217f | 1310.526 | 78.4511 | 0.1990 | 1408.97 | 366.45 | 66 | 1.98462 |
| a038125a | 1306.156 | 78.1895 | 0.1524 | 1411.22 | 366.94 | 66 | 1.98455 |
| 00a383a8 | 1309.978 | 78.4183 | 0.1408 | 1410.00 | 366.25 | 66 | 1.98521 |
| f93ed85c | 1308.997 | 78.3596 | 0.4492 | 1412.23 | 366.32 | 66 | 1.98523 |
| 1b8f34c6 | 1311.110 | 78.4861 | 0.7561 | 1407.12 | 369.37 | 65 | 1.98545 |
| d984ad83 | 1309.681 | 78.4006 | 0.6737 | 1411.62 | 365.78 | 66 | 1.98413 |
| 25137578 | 1310.151 | 78.4287 | 0.2718 | 1413.45 | 365.85 | 66 | 1.98446 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| e2167a4c | 1310.147 | 78.4284 | 0.1983 | 1410.20 | 366.30 | 66 | 1.98428 |
| ae9bce37 | 1306.183 | 78.1911 | 0.3924 | 1407.57 | 367.08 | 65 | 1.98381 |
| e6dec24a | 1307.385 | 78.2631 | 0.4445 | 1403.72 | 367.42 | 66 | 1.98417 |
| 658a0daa | 1309.723 | 78.4031 | 0.6026 | 1408.36 | 365.64 | 65 | 1.98394 |
| 1cf5035a | 1309.644 | 78.3984 | 0.1146 | 1412.43 | 366.46 | 66 | 1.98513 |
| 6d2c5b7f | 1306.248 | 78.1950 | 0.5453 | 1402.30 | 367.60 | 65 | 1.98389 |
| d437fae6 | 1305.644 | 78.1588 | 0.4529 | 1403.11 | 367.43 | 65 | 1.98580 |
| aaef4a85 | 1311.264 | 78.4953 | 0.4891 | 1418.51 | 365.39 | 65 | 1.98600 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| 87fefa87 | 1311.123 | 78.4868 | 0.3297 | 1412.43 | 365.64 | 66 | 1.98456 |
| 195cdb67 | 1309.377 | 78.3823 | 0.2074 | 1411.62 | 365.86 | 65 | 1.98430 |
| 8622d88d | 1308.824 | 78.3493 | 0.1257 | 1410.61 | 366.44 | 66 | 1.98378 |
| 4a40c505 | 1308.916 | 78.3547 | 0.1365 | 1412.23 | 366.68 | 66 | 1.98422 |
| 44d93b56 | 1310.619 | 78.4567 | 0.2580 | 1410.20 | 366.13 | 66 | 1.98522 |
| 5a313b2b | 1309.991 | 78.4191 | 0.1045 | 1409.59 | 366.30 | 66 | 1.98470 |
| e87d840a | 1309.619 | 78.3968 | 0.2240 | 1409.80 | 366.26 | 66 | 1.98467 |
| d796127a | 1310.104 | 78.4259 | 0.1833 | 1411.82 | 366.23 | 66 | 1.98428 |
| fa951b52 | 1309.015 | 78.3607 | 0.2689 | 1411.42 | 366.06 | 66 | 1.98443 |
| 19e360cf | 1303.635 | 78.0386 | 0.1957 | 1416.49 | 367.79 | 66 | 1.98423 |
| e0eb87fa | 1310.202 | 78.4317 | 0.1646 | 1411.62 | 366.32 | 66 | 1.98540 |
| 65ea070c | 1310.228 | 78.4333 | 0.2781 | 1411.82 | 366.31 | 66 | 1.98443 |
| a5d490ef | 1309.652 | 78.3988 | 0.3784 | 1409.80 | 366.39 | 65 | 1.98445 |
| ffed362e | 1308.356 | 78.3212 | 0.3200 | 1412.03 | 365.84 | 66 | 1.98483 |
| c395e3bb | 1309.104 | 78.3660 | 0.2483 | 1411.03 | 366.36 | 66 | 1.98417 |
| 6a5e454f | 1310.651 | 78.4586 | 0.2321 | 1414.05 | 366.09 | 66 | 1.98375 |
| fb981f9d | 1309.337 | 78.3800 | 0.4589 | 1405.68 | 367.16 | 66 | 1.98458 |
| 69c99d69 | 1310.044 | 78.4223 | 0.2175 | 1408.77 | 366.55 | 66 | 1.98398 |
| c62609f7 | 1308.028 | 78.3016 | 0.3635 | 1414.05 | 366.92 | 66 | 1.98520 |
| 19ad6138 | 1309.403 | 78.3839 | 0.1126 | 1415.27 | 366.43 | 66 | 1.98519 |
| c6e81b46 | 1309.884 | 78.4127 | 0.2613 | 1412.23 | 366.08 | 66 | 1.98507 |
| b522feea | 1310.439 | 78.4459 | 0.3059 | 1408.18 | 366.64 | 66 | 1.98527 |
| 68d71756 | 1309.519 | 78.3908 | 0.2995 | 1410.20 | 366.16 | 65 | 1.98452 |
| 9371a4cd | 1309.364 | 78.3815 | 0.3976 | 1411.22 | 366.23 | 66 | 1.98394 |
| 15b0a322 | 1306.964 | 78.2379 | 0.2208 | 1414.46 | 366.86 | 66 | 1.98408 |
| cdcece41 | 1309.292 | 78.3772 | 0.5026 | 1409.80 | 366.60 | 66 | 1.98466 |
| ca3e47b4 | 1310.168 | 78.4297 | 0.6293 | 1411.01 | 366.27 | 66 | 1.98605 |
| a19998c3 | 1309.557 | 78.3931 | 0.3935 | 1412.84 | 366.14 | 66 | 1.98423 |
| dd97e8f8 | 1307.945 | 78.2966 | 0.1005 | 1409.59 | 366.79 | 66 | 1.98510 |
| c5c82918 | 1308.795 | 78.3475 | 0.2293 | 1405.74 | 366.75 | 66 | 1.98370 |
| f389b209 | 1309.451 | 78.3868 | 0.1066 | 1407.12 | 366.33 | 66 | 1.98442 |
| 4ee8a3a7 | 1310.192 | 78.4311 | 0.2397 | 1409.59 | 365.63 | 66 | 1.98519 |
| e7830a95 | 1309.201 | 78.3718 | 0.2852 | 1408.99 | 366.50 | 65 | 1.98422 |
| 22134b64 | 1310.659 | 78.4591 | 0.2790 | 1409.59 | 366.07 | 66 | 1.98405 |
| 2d9daee8 | 1309.362 | 78.3815 | 0.2736 | 1411.01 | 366.21 | 66 | 1.98537 |
| c48121be | 1309.533 | 78.3917 | 0.2298 | 1411.42 | 366.30 | 66 | 1.98525 |
| 2e719710 | 1309.467 | 78.3877 | 0.3353 | 1411.22 | 366.16 | 66 | 1.98472 |
| 3eb9d01c | 1311.027 | 78.4811 | 0.1099 | 1411.22 | 366.26 | 66 | 1.98540 |
| 4c1424b5 | 1310.878 | 78.4722 | 0.2751 | 1410.81 | 366.14 | 66 | 1.98508 |
| 7c406a4f | 1307.983 | 78.2989 | 0.2678 | 1406.96 | 366.57 | 66 | 1.98531 |
| afec8f95 | 1309.142 | 78.3683 | 0.2596 | 1412.23 | 366.07 | 66 | 1.98532 |
| d3b67055 | 1309.868 | 78.4117 | 0.2115 | 1411.01 | 366.35 | 65 | 1.98395 |
| 25add5e6 | 1310.504 | 78.4498 | 0.2478 | 1411.01 | 365.83 | 66 | 1.98374 |
| 54ddee9d | 1310.889 | 78.4728 | 0.2093 | 1413.45 | 366.05 | 66 | 1.98404 |
| 6a61f4fd | 1309.825 | 78.4092 | 0.1830 | 1409.19 | 366.62 | 66 | 1.98525 |
| 356c3bc0 | 1310.082 | 78.4245 | 0.2532 | 1411.82 | 366.19 | 66 | 1.98489 |
| a52c63d3 | 1309.363 | 78.3815 | 0.1757 | 1413.65 | 365.62 | 66 | 1.98507 |
| ef23ae79 | 1309.430 | 78.3855 | 0.3544 | 1412.84 | 366.14 | 66 | 1.98434 |
| e18b959c | 1310.509 | 78.4501 | 0.0558 | 1411.82 | 365.84 | 66 | 1.98569 |
| 84f2f7ad | 1310.123 | 78.4270 | 0.2906 | 1409.19 | 366.38 | 66 | 1.98544 |
| affb0ff7 | 1309.685 | 78.4008 | 0.2746 | 1407.36 | 366.92 | 66 | 1.98477 |
| 08cabc2b | 1310.223 | 78.4330 | 0.2110 | 1412.03 | 366.33 | 66 | 1.98437 |
| 839c13ba | 1310.012 | 78.4204 | 0.2548 | 1407.36 | 366.67 | 66 | 1.98402 |
| 016233d0 | 1310.475 | 78.4481 | 0.2769 | 1413.45 | 366.24 | 66 | 1.98452 |
| 9892ca19 | 1309.798 | 78.4075 | 0.2816 | 1406.92 | 369.04 | 66 | 1.98412 |
| d718f63c | 1308.640 | 78.3382 | 0.2660 | 1410.00 | 366.56 | 66 | 1.98512 |
| 895ce63b | 1309.119 | 78.3669 | 0.3033 | 1410.00 | 366.12 | 66 | 1.98429 |
| f175399a | 1309.699 | 78.4016 | 0.1207 | 1414.05 | 365.98 | 66 | 1.98483 |
| 7d000441 | 1310.947 | 78.4763 | 0.2687 | 1411.82 | 366.29 | 66 | 1.98455 |
| b8be4e1f | 1307.944 | 78.2965 | 0.2536 | 1408.99 | 366.87 | 65 | 1.98456 |
| 2ac95cad | 1308.672 | 78.3401 | 0.3800 | 1406.35 | 366.80 | 66 | 1.98468 |
| 5f6772c7 | 1310.283 | 78.4366 | 0.4275 | 1407.12 | 367.30 | 66 | 1.98568 |
| 148f7606 | 1310.120 | 78.4268 | 0.4777 | 1408.78 | 366.21 | 66 | 1.98478 |
| 3d3b4f2f | 1309.487 | 78.3889 | 0.2326 | 1412.23 | 366.30 | 65 | 1.98516 |
| 9635764d | 1309.331 | 78.3796 | 0.2626 | 1406.96 | 366.33 | 66 | 1.98450 |
| 42551f14 | 1307.691 | 78.2814 | 0.2845 | 1406.15 | 367.14 | 66 | 1.98551 |
| 30d52021 | 1309.898 | 78.4135 | 0.3698 | 1409.39 | 366.25 | 66 | 1.98433 |
| 72ab9699 | 1308.933 | 78.3558 | 0.2107 | 1411.01 | 366.46 | 66 | 1.98381 |
| bcba9ab7 | 1308.401 | 78.3239 | 0.2847 | 1410.41 | 366.27 | 66 | 1.98496 |
| 3731f719 | 1277.748 | 76.4889 | 0.3589 | 1449.49 | 355.00 | 66 | 1.98432 |
| c23931d9 | 1309.396 | 78.3835 | 0.1976 | 1407.36 | 366.65 | 66 | 1.98440 |
| ebe68273 | 1309.904 | 78.4139 | 0.0439 | 1411.82 | 366.27 | 65 | 1.98499 |
| 2a331cc0 | 1309.069 | 78.3639 | 0.2543 | 1411.22 | 366.06 | 66 | 1.98431 |
| 2cd2317a | 1309.825 | 78.4092 | 0.2919 | 1410.81 | 366.60 | 66 | 1.98420 |
| 1989e050 | 1309.462 | 78.3874 | 0.3576 | 1406.15 | 366.86 | 65 | 1.98449 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| 6184e040 | 1308.939 | 78.3561 | 0.2112 | 1411.82 | 366.02 | 66 | 1.98535 |
| 6aea894e | 1311.030 | 78.4813 | 0.2415 | 1410.41 | 365.66 | 66 | 1.98391 |
| ab49bd83 | 1310.687 | 78.4607 | 0.2636 | 1410.61 | 366.47 | 66 | 1.98412 |
| cbb42400 | 1304.771 | 78.1066 | 0.1869 | 1413.85 | 367.39 | 66 | 1.98592 |
| 1d8b6df9 | 1309.929 | 78.4154 | 0.1827 | 1406.76 | 366.45 | 66 | 1.98428 |
| 99e3226b | 1309.710 | 78.4023 | 0.1957 | 1408.38 | 366.23 | 66 | 1.98423 |
| d34438a1 | 1310.306 | 78.4380 | 0.3662 | 1407.36 | 365.94 | 66 | 1.98523 |
| acb31f0f | 1310.493 | 78.4491 | 0.3105 | 1411.62 | 366.06 | 66 | 1.98501 |
| c1df2db6 | 1309.879 | 78.4124 | 0.2507 | 1408.58 | 366.68 | 66 | 1.98507 |
| 35df140d | 1310.006 | 78.4200 | 0.2098 | 1409.59 | 366.45 | 66 | 1.98507 |
| bdb56da8 | 1309.792 | 78.4072 | 0.1075 | 1412.84 | 366.20 | 66 | 1.98446 |
| ac0768bc | 1309.952 | 78.4168 | 0.2408 | 1407.53 | 366.34 | 66 | 1.98437 |
| 4093ac63 | 1310.240 | 78.4340 | 0.2237 | 1410.20 | 365.41 | 66 | 1.98486 |
| 5f5a3634 | 1309.245 | 78.3745 | 0.2486 | 1405.48 | 365.90 | 66 | 1.98444 |
| bece1a1e | 1310.924 | 78.4750 | 0.2267 | 1410.61 | 366.00 | 66 | 1.98520 |
| 6e92ff03 | 1309.171 | 78.3700 | 0.2222 | 1409.80 | 366.17 | 66 | 1.98491 |
| 892a3dfd | 1310.333 | 78.4395 | 0.3084 | 1412.23 | 366.01 | 65 | 1.98431 |
| 64216886 | 1309.902 | 78.4137 | 0.2164 | 1413.04 | 365.92 | 65 | 1.98417 |
| af689876 | 1311.162 | 78.4892 | 0.2650 | 1412.43 | 365.87 | 65 | 1.98472 |
| c07ae5e0 | 1310.541 | 78.4520 | 0.3044 | 1411.22 | 366.22 | 66 | 1.98430 |
| 0707424e | 1309.276 | 78.3763 | 0.2300 | 1409.80 | 366.43 | 66 | 1.98436 |
| 8ffcda58 | 1309.644 | 78.3983 | 0.3483 | 1417.50 | 365.25 | 66 | 1.98413 |
| c18a8f27 | 1310.942 | 78.4760 | 0.2143 | 1411.22 | 366.05 | 65 | 1.98418 |
| 2e53579d | 1310.242 | 78.4341 | 0.2569 | 1412.23 | 365.80 | 66 | 1.98475 |
| 2ca58e2e | 1310.047 | 78.4225 | 0.5557 | 1412.43 | 366.18 | 66 | 1.98448 |
| b169bf78 | 1309.798 | 78.4075 | 0.2924 | 1410.61 | 366.46 | 66 | 1.98533 |
| 7c36d14b | 1310.343 | 78.4402 | 0.2478 | 1413.65 | 366.27 | 66 | 1.98490 |
| 60b8b0b4 | 1306.237 | 78.1944 | 0.5318 | 1402.50 | 367.45 | 66 | 1.98484 |
| e28aedca | 1308.905 | 78.3541 | 0.2489 | 1410.20 | 365.32 | 66 | 1.98473 |
| f984c9f0 | 1310.911 | 78.4742 | 0.3006 | 1415.27 | 366.10 | 66 | 1.98490 |
| cd6d289c | 1310.666 | 78.4595 | 0.1252 | 1410.61 | 366.17 | 66 | 1.98464 |
| aa07d8a6 | 1311.027 | 78.4811 | 0.2509 | 1410.00 | 366.14 | 66 | 1.98414 |
| 678e1b58 | 1310.834 | 78.4696 | 0.2819 | 1413.24 | 365.99 | 66 | 1.98489 |
| 8c6a1e6a | 1311.163 | 78.4892 | 0.3038 | 1418.51 | 365.93 | 66 | 1.98560 |
| 769b4aef | 1310.103 | 78.4258 | 0.3037 | 1410.41 | 366.15 | 66 | 1.98509 |
| aac7c248 | 1310.841 | 78.4700 | 0.2990 | 1411.42 | 366.21 | 66 | 1.98536 |
| 83d1edf5 | 1309.824 | 78.4091 | 0.2877 | 1410.41 | 365.37 | 66 | 1.98510 |
| 8fe5e672 | 1309.093 | 78.3653 | 0.1332 | 1412.43 | 366.28 | 66 | 1.98456 |
| fbbb3f17 | 1310.394 | 78.4432 | 0.2642 | 1410.00 | 366.46 | 66 | 1.98530 |
| 77cac156 | 1310.164 | 78.4295 | 0.2240 | 1409.80 | 366.30 | 66 | 1.98428 |
| e76bbd0d | 1310.864 | 78.4714 | 0.2137 | 1412.64 | 366.45 | 65 | 1.98511 |
| 4c3ff602 | 1308.395 | 78.3235 | 0.3244 | 1414.66 | 366.23 | 66 | 1.98394 |
| 31a36a15 | 1310.411 | 78.4442 | 0.2260 | 1412.43 | 366.36 | 66 | 1.98469 |
| 1c914214 | 1311.479 | 78.5082 | 0.1889 | 1414.26 | 365.79 | 66 | 1.98460 |
| e24f3cbc | 1310.326 | 78.4391 | 0.3391 | 1406.35 | 366.44 | 66 | 1.98558 |
| 9b045217 | 1309.041 | 78.3622 | 0.3391 | 1405.95 | 366.66 | 66 | 1.98549 |
| 8752d195 | 1306.260 | 78.1957 | 0.4552 | 1404.32 | 367.38 | 66 | 1.98541 |
| 47d03ee6 | 1311.085 | 78.4846 | 0.1535 | 1415.27 | 365.77 | 66 | 1.98651 |
| 377a5f9f | 1311.179 | 78.4902 | 0.1742 | 1413.65 | 366.01 | 66 | 1.98427 |
| 0228caf9 | 1309.540 | 78.3921 | 0.2863 | 1410.61 | 366.23 | 66 | 1.98622 |
| 96a826d1 | 1307.377 | 78.2626 | 0.0879 | 1414.66 | 366.46 | 66 | 1.98417 |
| efc966a9 | 1310.829 | 78.4693 | 0.3596 | 1414.66 | 365.75 | 66 | 1.98449 |
| 873b506d | 1311.361 | 78.5011 | 0.2368 | 1416.08 | 365.65 | 65 | 1.98442 |
| 73f26f56 | 1310.468 | 78.4477 | 0.1981 | 1408.18 | 369.07 | 66 | 1.98439 |
| 933cd10c | 1309.362 | 78.3814 | 0.2226 | 1411.82 | 365.85 | 66 | 1.98428 |
| 75183bf0 | 1295.107 | 77.5281 | 0.4681 | 1417.30 | 369.32 | 66 | 1.98555 |
| 1c914590 | 1311.371 | 78.5017 | 0.4041 | 1411.22 | 366.08 | 65 | 1.98494 |
| 6021c168 | 1312.578 | 78.5739 | 0.4705 | 1415.88 | 364.93 | 65 | 1.98425 |
| e727cfea | 1311.356 | 78.5008 | 0.6129 | 1415.88 | 365.57 | 65 | 1.98494 |
| e87412ad | 1311.342 | 78.5000 | 0.2426 | 1413.85 | 365.49 | 66 | 1.98525 |
| d880d97c | 1310.502 | 78.4497 | 0.3221 | 1414.46 | 365.60 | 66 | 1.98406 |
| 7bd04a76 | 1311.896 | 78.5331 | 0.2478 | 1413.85 | 365.41 | 66 | 1.98549 |
| 4dc93982 | 1310.028 | 78.4213 | 0.2271 | 1411.85 | 366.07 | 66 | 1.98529 |
| 521635c3 | 1308.969 | 78.3579 | 0.1763 | 1411.62 | 366.43 | 66 | 1.98410 |
| 626e44a0 | 1310.645 | 78.4582 | 0.1083 | 1413.04 | 366.37 | 66 | 1.98564 |

The warm-ups took 6.8738534730000005 and 6.8937013 seconds.
The five measured calls of 4,194,304 units took
6.915030991, 6.908363229, 6.909613083, 6.912609652, 6.915849538 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1310.186,
1311.450, 1311.213, 1310.645 and
1310.031 TOPS. All 7182 audits
passed. At 6.912609652 seconds
the median missed promotion by
11.873 ms.

This was 0.184 below PR 1799.
The final three rates averaged
1310.630, 1.111 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 0.403 above their
mean score and 0.534 above their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

The slowest of the five was
1310.031 TOPS. The spread fell
from 0.3596 to 0.1083 percent.
Median clock fell 1.62 MHz and
power rose 0.62 W. All rates
missed the promotion threshold.
These readings give no evidence
of a benefit on this GPU from
the 0.9499 percent reduction in
the extended model cost.

The weights used for the shorter
distances may overstate their
effect. This run also changes
the assignment and adds two
rounds of final ordering at
once. I retain the channel order
from PR 1799 for the next
experiment on the third layer
output.
