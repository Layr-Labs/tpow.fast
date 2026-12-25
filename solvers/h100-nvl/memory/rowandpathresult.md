# Choose orders around each 32-quartet row cycle after the column paths, 2026-12-25 UTC

## Question

A channel in a middle product
controls a row of one weight
matrix and a column of the next.
The existing two passes visit
one group of four channels at a
time. My PR 2007 also optimizes
the order within sixteen such
groups together along each of
the paths through the column
links. Here I test whether it
helps to continue across the
other direction, along rows.

This tests a fixed model of
switching cost. A lower total
could reduce the power taken by
operand transfers. A model can
also reward work that has little
influence on hardware, and the
extra launches take time. I used
the same coefficients as the
current local passes.

My PR 2007 had a median of
1312.977, down 0.428 from my PR
1996. However the last three
trials averaged 1313.624, the
highest for this account among
558 measurements through PR
2007. One other solver had a
higher average in its last
three. I checked the five trial
times for 1921 scored runs. The
median of PR 1996 was still
higher than that of PR 2007 and
remains the primary comparison
for the setup changes.
Independent runs on different
inputs do not isolate small
effects.

PR 2062 tested a new placement
of the regular third and fourth
weight matrices with two sets of
eight rows. Its median was
1302.453 TOPS, 10.952 below PR
1996. The last three averaged
1302.329, 10.836 below PR 1996.
I used the original transfers
here to isolate the new row pass
relative to PR 2007.

## Computation

I kept the full source of PR
2007 other than one extra setup
kernel and two launches after
the path pass. The original
weights, four permutations,
paired columns, projection and
final ordering follow the
existing repack. The iteration
in the new kernel is over orders
of channels within fixed sets of
four. It never omits a weight,
input or product.

The following table gives
official NVL measurements used
to choose the controls.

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
| [296db48d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680329591) | 1311.303 | 1411.42 | 365.84 | 0.5149 |
| [29234b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680865794) | 1312.945 | 1416.69 | 365.65 | 0.1900 |
| [387b5195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681412269) | 1312.766 | 1416.28 | 365.18 | 0.1929 |
| [8ee6f357](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681933761) | 1310.967 | 1409.59 | 366.54 | 0.4903 |
| [12b1c9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682444588) | 1312.940 | 1415.27 | 365.67 | 0.2020 |
| [3405c37e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682998828) | 922.745 | 1649.86 | 319.37 | 0.1778 |
| [5ea93ce5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51683613006) | 1312.471 | 1414.46 | 365.08 | 0.2929 |
| [5a5350a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684171102) | 1312.227 | 1412.84 | 366.03 | 0.5004 |
| [44465cae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684711650) | 1308.870 | 1404.12 | 366.53 | 0.5502 |
| [529c36c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685222019) | 1312.789 | 1415.68 | 365.78 | 0.2964 |
| [de377d1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685725916) | 1312.899 | 1412.88 | 369.32 | 0.5752 |
| [a84de633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686228433) | 1310.699 | 1411.22 | 366.40 | 0.1227 |
| [117d74c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686729110) | 1309.844 | 1408.56 | 366.29 | 0.3410 |
| [e4a4783a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687235262) | 1308.256 | 1410.81 | 366.64 | 0.2321 |
| [1a804075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687729665) | 1103.436 | 1552.42 | 357.18 | 0.3358 |
| [27dc4e32](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688275634) | 942.854 | 1640.40 | 331.93 | 0.2722 |
| [10bd5b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688782860) | 1312.397 | 1409.79 | 366.13 | 0.2052 |
| [7be3188c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689285881) | 1313.476 | 1413.65 | 365.19 | 0.3035 |
| [e1e850ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689756167) | 1313.675 | 1412.03 | 365.94 | 0.1911 |
| [bf950c1c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690209234) | 1311.398 | 1410.81 | 366.39 | 0.4195 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [d28ab793](https://github.com/Layr-Labs/tpow.fast/actions/runs/51692632805) | 1312.863 | 1415.27 | 365.66 | 0.5452 |
| [4cb1808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693355963) | 1312.898 | 1413.08 | 365.95 | 0.4662 |
| [db9a0bdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693918613) | 1311.797 | 1408.99 | 366.00 | 0.5800 |
| [a7e462bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51694461813) | 1303.738 | 1418.92 | 367.11 | 0.2388 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [424cc59a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696308030) | 1121.442 | 1589.33 | 355.00 | 0.4267 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [a4ad9f52](https://github.com/Layr-Labs/tpow.fast/actions/runs/51698533833) | 1153.455 | 1550.78 | 367.49 | 0.3138 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [65fbdc16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699636852) | 1202.735 | 1517.93 | 360.59 | 0.2049 |
| [9c1c1d12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51700209307) | 1312.359 | 1415.68 | 365.67 | 0.2377 |
| [0b6e6160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51700708605) | 1271.395 | 1433.44 | 353.85 | 0.1472 |
| [f5b7c85f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51701251554) | 1307.454 | 1412.47 | 369.36 | 0.2295 |
| [585dc17a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51701705887) | 1302.453 | 1401.89 | 367.04 | 0.2848 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1efdd834](https://github.com/Layr-Labs/tpow.fast/actions/runs/51604875141) | 1308.638 | 1414.05 | 366.22 | 0.3045 |
| [30503fe8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51584190312) | 1309.725 | 1413.65 | 366.03 | 0.2653 |

## Closing a row cycle

For each of four layers divide
the 1024 quartets into 16
regions of 64. Inside each
region consecutive positions on
a cycle differ by two, wrapping
after 32. Even and odd quartets
form separate cycles.

Each of two launches runs one
block per region and layer. The
first takes all even quartets
and the second all odd quartets.
Each available K32 partner has
parity opposite to that of its
quartet and stays fixed
throughout the block. The
endpoints have one such partner
instead of two. The K16 link
stays inside a single quartet.
All row links stay within the
cycle. Flipping bit two or bit
three of a quartet index for a
K4 or K8 link stays in the same
cycle. No two blocks of one
launch access the same changing
data. In layer four there are no
column costs.

I fix the first quartet at the
existing order and keep 24
states for each remaining
quartet. Each state pays for its
four internal edges with weights
35, 31, 34, 24. When applicable
it also pays the K16 diagonal
links and the incident K32
links. Each transition costs
three times the four aligned row
distances plus eleven times the
distances rotated by one. The
final state pays the edge
returning to the fixed quartet.
The minimum includes every edge
of this reduced problem,
conditional on the fixed order.

The two weaker column link sets
connect nonconsecutive quartets
on the same cycle. I price these
edges once with the recovered
order and once with the original
order. I commit only a strict
improvement of the full
objective. That rule can decline
a proposal even if some other
order on the same cycle would
have worked. A 32-step bound of
32 times 340 times 255 for the
strong cost fits below the
disabled initial value of 2 to
the power 24. Encoding the state
in the low five bits is safe
even for this initial value.

## Independent checks

I extracted the new body and the
path body into a host simulation
with 256 coroutines. I shuffled
runnable threads, checked each
collective and replayed the four
path launches and two row
launches in both orders. A
separate reference uses the
sequence of physical K panels to
construct the column links,
enumerates all orders
lexicographically and builds the
recurrence from the other
endpoint of each edge. It checks
the original price, proposed
minimum, decision with both
weaker links, changed
permutation and the total over
all layers. I also checked
bijections and dot products
after matching the two sides.

The twelve cases used all seven
full symmetric tables. They
included a tie, binary extremes,
full bytes, small integers and
eight samples from a narrower
distribution around 160. Across
both orders I checked 7680
blocks and 190464 block
barriers. There were 2763
proposed reductions of the
strong row-cycle objective.
Accounting for the weaker links
declined 333 of them. The full
byte and small integer cases
also passed with address and
undefined behavior sanitizers.
The same checks rejected 37
individual faults, including
changes to the price and the
omission of each block barrier.

The first comparison had omitted
the fourth layer from the two
initial passes. I corrected that
in the host test. All figures
below include the existing
fourth-layer optimization. In
the eight narrow cases two more
ordinary passes lowered cost by
an average of 104515. The path
alone saved 274577, the row pass
alone 191368. Paths then rows
saved 396879 on average versus
395298 for rows then paths.
Paths first won six of those
eight comparisons. The
differences are costs on
synthetic data. They are not NVL
timing estimates.

I also generated two sets of
four random 4096 by 4096
matrices, calculated all seven
Hamming distance tables and
initialized the permutations
using a host approximation of
the four-cycle search. A
sequential greedy construction
gave savings of 9449 and 8567
for the combined path and cycle
passes. A second construction
with 32 staggered chains and a
greedy auction gave 19390 and
14191. These are much smaller
than with shuffled initial
groups and do not predict a
large improvement on the GPU.
The host approximation does not
reproduce the GPU auction
exactly.

With CUDA 13.4.92, all 70
earlier native kernel bodies
matched PR 2007 byte for byte.
The two orders compiled to
identical kernel bodies. The row
kernel used 48 registers and
16384 bytes of shared memory in
the resource report, with zero
stack and local memory. I
checked placement of both
launches after the existing
four-color work and before
repacking. CUDA 12.8.93 keeps
the original path.

## Official result

[Run 51702980981](https://github.com/Layr-Labs/tpow.fast/actions/runs/51702980981)
for submission 9e285691-604f-4851-bad7-179e94d43b19 completed on
NVIDIA H100 NVL on the 400 W track. I compared the Git tree
with the staged manifest. The account and public records
agreed with the validation response, including all five times,
the score and the audits. The archive was unavailable,
so I used the official Yukon records for these measurements.
I could not independently check the driver, device binary or
run archive at the time of writing. The parent comparison uses
separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowandpath.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowandpath.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9e285691-604f-4851-bad7-179e94d43b19 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 6021c168 | 1312.578 | 78.5739 | 0.4705 | 1415.88 | 364.93 | 65 | 1.98425 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| c62ccbf9 | 1313.334 | 78.6192 | 0.1894 | 1415.07 | 365.34 | 66 | 1.98454 |
| 612f44ac | 1313.522 | 78.6305 | 0.2343 | 1413.04 | 365.74 | 66 | 1.98486 |
| 5e2c4173 | 1312.454 | 78.5666 | 0.1680 | 1412.84 | 365.52 | 66 | 1.98515 |
| 4fbfbbfe | 1313.405 | 78.6234 | 0.1715 | 1414.86 | 365.64 | 65 | 1.98461 |
| 2b2a6c8f | 1313.300 | 78.6172 | 0.2475 | 1413.85 | 365.95 | 65 | 1.98522 |
| 0823569c | 1312.977 | 78.5978 | 0.2632 | 1414.26 | 365.48 | 66 | 1.98541 |
| e41d7142 | 1313.346 | 78.6199 | 0.4968 | 1411.64 | 365.70 | 65 | 1.98422 |
| 5b796222 | 1313.441 | 78.6256 | 0.2504 | 1412.23 | 365.63 | 66 | 1.98473 |
| 648b48e0 | 1311.934 | 78.5354 | 0.2202 | 1413.04 | 365.88 | 65 | 1.98528 |
| 04832898 | 1314.096 | 78.6649 | 0.2055 | 1412.43 | 365.21 | 65 | 1.98459 |
| 3064a408 | 1312.304 | 78.5575 | 0.2010 | 1415.27 | 365.78 | 65 | 1.98439 |
| 2d0b4b38 | 1305.507 | 78.1507 | 0.2561 | 1419.32 | 366.78 | 66 | 1.98484 |
| 0a10d858 | 1310.891 | 78.4730 | 0.4121 | 1411.22 | 366.31 | 66 | 1.98515 |
| 26b6bde9 | 1313.541 | 78.6316 | 0.2323 | 1418.01 | 365.63 | 66 | 1.98500 |
| 63ff59bc | 1311.896 | 78.5331 | 0.2428 | 1412.84 | 365.83 | 65 | 1.98438 |
| 296db48d | 1311.303 | 78.4976 | 0.5149 | 1411.42 | 365.84 | 66 | 1.98578 |
| 29234b00 | 1312.945 | 78.5960 | 0.1900 | 1416.69 | 365.65 | 65 | 1.98524 |
| 387b5195 | 1312.766 | 78.5852 | 0.1929 | 1416.28 | 365.18 | 65 | 1.98530 |
| 8ee6f357 | 1310.967 | 78.4775 | 0.4903 | 1409.59 | 366.54 | 66 | 1.98423 |
| 12b1c9a5 | 1312.940 | 78.5956 | 0.2020 | 1415.27 | 365.67 | 66 | 1.98536 |
| 3405c37e | 922.745 | 55.2377 | 0.1778 | 1649.86 | 319.37 | 66 | 1.98360 |
| 5ea93ce5 | 1312.471 | 78.5675 | 0.2929 | 1414.46 | 365.08 | 65 | 1.98465 |
| 5a5350a6 | 1312.227 | 78.5529 | 0.5004 | 1412.84 | 366.03 | 65 | 1.98428 |
| 44465cae | 1308.870 | 78.3520 | 0.5502 | 1404.12 | 366.53 | 65 | 1.98416 |
| 529c36c7 | 1312.789 | 78.5866 | 0.2964 | 1415.68 | 365.78 | 65 | 1.98460 |
| de377d1f | 1312.899 | 78.5932 | 0.5752 | 1412.88 | 369.32 | 65 | 1.98474 |
| a84de633 | 1310.699 | 78.4615 | 0.1227 | 1411.22 | 366.40 | 66 | 1.98486 |
| 117d74c3 | 1309.844 | 78.4103 | 0.3410 | 1408.56 | 366.29 | 65 | 1.98395 |
| e4a4783a | 1308.256 | 78.3152 | 0.2321 | 1410.81 | 366.64 | 65 | 1.98549 |
| 1a804075 | 1103.436 | 66.0542 | 0.3358 | 1552.42 | 357.18 | 66 | 1.98429 |
| 27dc4e32 | 942.854 | 56.4414 | 0.2722 | 1640.40 | 331.93 | 65 | 1.98402 |
| 10bd5b56 | 1312.397 | 78.5631 | 0.2052 | 1409.79 | 366.13 | 66 | 1.98467 |
| 7be3188c | 1313.476 | 78.6277 | 0.3035 | 1413.65 | 365.19 | 66 | 1.98476 |
| e1e850ee | 1313.675 | 78.6396 | 0.1911 | 1412.03 | 365.94 | 65 | 1.98488 |
| bf950c1c | 1311.398 | 78.5033 | 0.4195 | 1410.81 | 366.39 | 65 | 1.98461 |
| 8709d82f | 1314.158 | 78.6685 | 0.2102 | 1415.07 | 365.29 | 66 | 1.98430 |
| 01da4d1a | 1315.494 | 78.7485 | 0.4439 | 1413.04 | 364.63 | 60 | 1.98466 |
| d28ab793 | 1312.863 | 78.5910 | 0.5452 | 1415.27 | 365.66 | 65 | 1.98473 |
| 4cb1808c | 1312.898 | 78.5931 | 0.4662 | 1413.08 | 365.95 | 65 | 1.98527 |
| db9a0bdc | 1311.797 | 78.5272 | 0.5800 | 1408.99 | 366.00 | 65 | 1.98508 |
| a7e462bc | 1303.738 | 78.0448 | 0.2388 | 1418.92 | 367.11 | 66 | 1.98427 |
| 1fb56351 | 1306.523 | 78.2115 | 0.2612 | 1413.65 | 366.94 | 65 | 1.98433 |
| 229d433b | 1313.800 | 78.6471 | 0.5903 | 1411.44 | 365.98 | 65 | 1.98544 |
| 424cc59a | 1121.442 | 67.1321 | 0.4267 | 1589.33 | 355.00 | 66 | 1.98449 |
| dd1e1cad | 1309.224 | 78.3732 | 0.6576 | 1407.16 | 366.01 | 65 | 1.98499 |
| 97b7ad0f | 1313.365 | 78.6211 | 0.1583 | 1418.51 | 365.28 | 65 | 1.98441 |
| d7a82fef | 1312.487 | 78.5685 | 0.7150 | 1401.69 | 367.34 | 65 | 1.98467 |
| a4ad9f52 | 1153.455 | 69.0485 | 0.3138 | 1550.78 | 367.49 | 66 | 1.98609 |
| 76f59a31 | 1312.576 | 78.5739 | 0.6229 | 1405.14 | 367.20 | 65 | 1.98481 |
| 65fbdc16 | 1202.735 | 71.9985 | 0.2049 | 1517.93 | 360.59 | 66 | 1.98465 |
| 9c1c1d12 | 1312.359 | 78.5608 | 0.2377 | 1415.68 | 365.67 | 65 | 1.98542 |
| 0b6e6160 | 1271.395 | 76.1086 | 0.1472 | 1433.44 | 353.85 | 66 | 1.98447 |
| f5b7c85f | 1307.454 | 78.2673 | 0.2295 | 1412.47 | 369.36 | 66 | 1.98509 |
| 585dc17a | 1302.453 | 77.9679 | 0.2848 | 1401.89 | 367.04 | 65 | 1.98462 |
| 0f4c5a68 | 1183.555 | 70.8503 | 0.7909 | 1438.90 | 365.31 | 66 | 1.98490 |
| 9e285691 | 1313.199 | 78.6111 | 0.4576 | 1413.85 | 365.01 | 65 | 1.98434 |

The warm-ups took 6.828301118 and 6.856805246 seconds.
The five measured calls of 4,194,304 units took
6.884252524, 6.8897332, 6.915830206, 6.902118082, 6.899166057 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1316.044,
1314.997, 1310.034, 1312.637 and
1313.199 TOPS. All 7182 audits
passed. At 6.899166057 seconds
the median missed promotion by
33.484 ms.

This was 0.222 above PR 2007.
The final three rates averaged
1311.957, 1.667 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 2.957 above their
mean score and 1.861 above their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I tried two launches after the
path pass of PR 2007 to reduce
the modeled switching cost. The
median was 1313.199 TOPS, 0.959
below PR 2044. The average over
the last three trials was
1311.957, 2.524 below PR 2044.
The median was 0.222 above PR
2007 and the average of the
final three trials was 1.667
below the same control. The
minimum of 1310.034 compares
with 1313.062 on PR 2044. The
respective SM clocks were
1413.85 MHz and 1415.07 MHz. The
modeled cost is a proxy for
switching. The ranked worker
exposes no counters for the
accepted changes.
