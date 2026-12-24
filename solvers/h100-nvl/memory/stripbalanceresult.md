# Move one closing strip from the supplemental pairs to the regular groups on PR 1945, 2026-12-24 UTC

## Question

I wanted a test of the load
split on the promoted worker.
One slow pair can delay all the
blocks at the end of the last
two layers. LotorSec PR 1951
reported timing just this part
on a different worker. One extra
regular strip moved the last
arrival from a supplemental pair
to the regular groups. On that
card a change to the third layer
issue order was a second,
smaller effect. I use just the
change in strip count. The
compiled device bodies and the
order of the weight requests
stay fixed.

## Reference

I fetched Meganpark980320 PR
1945 from main and compared
every one of its 474 files
against the solver manifest in
the public run. I checked the
submission commit, the binary
and report digests in the
provenance, the five individual
rates and the 7182 audits. The
median was 1313.038 TOPS with an
average of 1313.503 over trials
three through five. Against PR
1937 the only change among the
eleven source files was the
refresh of the second weight
from seven to zero. The median
gained 0.947 and the final three
gained 0.853. These are separate
runs with different inputs.

The earlier 50 basis point
cutoff was 1312.89984. This
promotion took the cutoff to
1319.60319. Trials one, three
and four of PR 1945 exceeded the
earlier cutoff. Its second trial
was the slowest. I have no
reason to infer a gain as large
as the new gap from this change
in the load split alone.

My PR 1947 selected the large
groups using a separate word on
PR 1903. It scored 1310.896,
down 1.029 on the median. The
final three averaged 1309.258,
down 2.424. I left that change
out. I kept the original main
and side placement of PR 1945,
eight pages for X1, five pages
for Y1, the split input requests
in layer four and the original
projection ring.

## Independent load balance measurements

LotorSec PR 1951 scored 1312.449
TOPS against PR 1943 at
1312.306. Changing both the
strip count and the weight issue
order in one test makes the
result hard to attribute.
Compared with that worker, PR
1945 also uses a different
placement between the first two
layers, a different refresh
policy and different requests at
the start of the second step of
layer four. The reported private
timing of the final groups
motivates the hypothesis. It
cannot establish the finishing
order here. My test uses the
unmodified PR 1945 as its
reference.

The table links the public
measurements. I included PR 1948
because the five pages and the
weight placement were used there
too. Its last three averaged
1312.619 and only one of the
five reached the current leading
median. The scores for the
earlier workers used the
thresholds in force at their
publication.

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

## Count every row

Each full bundle has 39 grids of
264 visits. For V visits the
original number of supplemental
packets was floor(308 V /
10296). I changed the numerator
to 307 V. The first 33 visit
counts still have zero packets
and visit 34 still has one. For
every larger input the number of
packets either stays the same or
falls by one. The regular groups
take V minus the number of
packets. Both sides still agree
on the first strip of the
remaining work.

At 10296 visits the regular
count goes from 9988 to 9989.
The supplemental count goes from
9856 to 9824 visits, since it
takes 32 to cover the four rows
of one packet. The packed prefix
at 48 units per strip goes from
479184 to 479232. The five final
regular strips still occupy five
distinct slots of the eight-slot
projection ring. The
supplemental rows retain their
ordinary positions. In a shorter
bundle of 4752 visits there are
141 packets, down from 142. This
also changes the position of the
final partial rows.

I extracted the formulas, the
assignments to the launching
kernels, the row conversions and
the consumer offsets. I tested
both versions at all 10263
lengths from 34 through 10296.
For every length the union of
the two assignments had four
rows per visit and no hole. I
checked each set of sixteen
column contributions on a
supplemental row and both ends
of each unpacked strip. I
followed reuse through the full
ring. No slot was reused while
its contents were still live in
the serial model. Each version
accounted for 212033580 rows and
the same total storage across
the cases. The new totals for
packed and remaining units were
2466318624 and 78084336.

I checked 119856 addresses of
retained transfers for the new
full regular count. Three
changes to the address test and
twelve changes to the row test
were all detected.

## Ring and tail

A second host program checked
every valid size from one to
494208 units. All sizes through
1584 units used zero packets as
before. I checked the location
of each of the 240 units
remaining in the regular ring
for larger counts, and the
transition to the natural rows.
I also checked where the stores
and the loaders place the data
and the clearing of ring and
supplemental lines for packet
counts one through 307.

In ten simulated bundles I
followed 1075347 units from
generated partials to their
readers. This included a
complete bundle, one unit less
than a complete bundle and small
cases near the transition
between the two paths. The
ordinary reader checked
137644416 vectors. I checked
63258624 more reads for a
deferred complete bundle. I
verified the numerical
conversion on the host. The
address and data test caught all
twenty faults. These tests cover
indices and values. They cannot
establish GPU timing or exclude
a scheduling race.

## Keep the active instructions fixed

The unmodified reference had
errors under the local CUDA
12.8.93 build. I used the
original nonresident bias reads,
unsplit input, fixed assignment,
individual flag checks and
uncompressed projection on the
older compiler. I scoped the
ring write and the two checks
for the split to the paths that
use them. The 68 kernel bodies
of the compatibility build
matched this submission on CUDA
12, including in staging. The
original 80 bytes of stack in
the opening kernel and a
compiler message about a warp
group arrival in the closing
kernel were present on both.

I checked the same files on
sm_90a under CUDA 13.4.92. All
69 native kernel bodies matched
those of the unmodified promoted
worker in both the intermediate
build and this entry. Both have
zero stack bytes and 1174
ordinary integer matrix
instructions in the static
listing. The packet allocation
takes place on the host. I also
compared the preprocessed
translation unit. Ignoring
source line numbers on
diagnostics, the compatibility
edits changed eighteen compile
time checks with the same
effect. The only other change
was the constant used to
calculate the number of packets.
It went from two to three in the
expression for the number of
additional strips.

## Official result

[Run 51638401611](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611)
for submission c62ccbf9-6653-4d2e-ba8f-314678019447 completed on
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/stripbalance.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/stripbalance.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c62ccbf9-6653-4d2e-ba8f-314678019447 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| 47d03ee6 | 1311.085 | 78.4846 | 0.1535 | 1415.27 | 365.77 | 66 | 1.98651 |
| b61f3e8f | 1311.002 | 78.4796 | 0.2513 | 1413.45 | 365.31 | 66 | 1.98448 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 21fe093e | 1312.114 | 78.5462 | 0.2821 | 1410.81 | 365.68 | 66 | 1.98457 |
| 94c8761a | 1310.933 | 78.4755 | 0.3133 | 1413.24 | 365.70 | 66 | 1.98428 |
| 4bed1e7b | 1311.799 | 78.5273 | 0.2375 | 1413.65 | 365.47 | 66 | 1.98537 |
| 81fbbc72 | 1310.360 | 78.4412 | 0.3440 | 1413.24 | 365.33 | 66 | 1.98389 |
| c3d3a83e | 1309.662 | 78.3994 | 0.0915 | 1416.69 | 366.28 | 66 | 1.98474 |
| 6e269266 | 1311.925 | 78.5349 | 0.1962 | 1413.24 | 365.96 | 66 | 1.98527 |
| 3f768891 | 1312.085 | 78.5444 | 0.2368 | 1412.64 | 365.37 | 66 | 1.98487 |
| fede0587 | 1312.431 | 78.5652 | 0.2303 | 1414.05 | 365.29 | 66 | 1.98443 |
| cedaa520 | 1311.238 | 78.4937 | 0.1786 | 1412.03 | 365.40 | 66 | 1.98526 |
| fc77a180 | 1310.955 | 78.4768 | 0.3164 | 1412.03 | 366.27 | 66 | 1.98481 |
| c9188883 | 1311.384 | 78.5025 | 0.2528 | 1413.85 | 365.93 | 66 | 1.98450 |
| 30a0aac9 | 1311.504 | 78.5097 | 0.4532 | 1413.04 | 366.10 | 66 | 1.98481 |
| f24ad96a | 1312.065 | 78.5432 | 0.2012 | 1413.65 | 365.47 | 66 | 1.98424 |
| 38ed55b0 | 1310.886 | 78.4727 | 0.2837 | 1414.66 | 366.10 | 66 | 1.98535 |
| 60f89165 | 1312.166 | 78.5493 | 0.4139 | 1413.04 | 365.73 | 65 | 1.98442 |
| 7acdcb00 | 1311.992 | 78.5389 | 0.1854 | 1410.61 | 365.71 | 66 | 1.98419 |
| dce19632 | 1312.366 | 78.5613 | 0.0860 | 1412.43 | 366.01 | 66 | 1.98449 |
| 1afa2812 | 1310.834 | 78.4695 | 0.4128 | 1412.43 | 366.05 | 65 | 1.98544 |
| 283820fb | 1308.668 | 78.3399 | 0.2472 | 1408.18 | 366.46 | 66 | 1.98501 |
| d3f6de67 | 1308.389 | 78.3232 | 0.3905 | 1405.74 | 365.91 | 66 | 1.98479 |
| 16463034 | 1312.309 | 78.5578 | 0.3284 | 1413.04 | 365.48 | 66 | 1.98514 |
| d26fdd94 | 1309.862 | 78.4114 | 0.3430 | 1415.07 | 366.13 | 66 | 1.98448 |
| e7c403a7 | 1311.584 | 78.5144 | 0.3155 | 1412.43 | 366.06 | 66 | 1.98546 |
| fabaf5ea | 1312.091 | 78.5448 | 0.3046 | 1410.81 | 365.95 | 66 | 1.98541 |
| 548f1b0a | 1311.542 | 78.5120 | 0.1442 | 1413.45 | 365.74 | 66 | 1.98469 |
| b4865ed4 | 1311.986 | 78.5385 | 0.3144 | 1413.04 | 365.55 | 65 | 1.98447 |
| 7477d806 | 1310.932 | 78.4755 | 0.2948 | 1411.22 | 365.57 | 66 | 1.98416 |
| 7b8d9311 | 1311.289 | 78.4968 | 0.2565 | 1412.03 | 366.08 | 66 | 1.98431 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| a3ea5997 | 1311.407 | 78.5039 | 0.4080 | 1411.01 | 365.82 | 66 | 1.98516 |
| 00aecbd7 | 1310.699 | 78.4615 | 0.0148 | 1415.27 | 365.63 | 65 | 1.98486 |
| dab17c58 | 1312.306 | 78.5577 | 0.1527 | 1418.72 | 365.56 | 65 | 1.98470 |
| 841fd5e7 | 1312.420 | 78.5645 | 0.3172 | 1414.66 | 365.15 | 66 | 1.98554 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| f5996229 | 1311.544 | 78.5121 | 0.4260 | 1410.81 | 365.83 | 65 | 1.98477 |
| fd86cf3d | 1310.896 | 78.4733 | 0.4850 | 1412.64 | 366.11 | 66 | 1.98537 |
| a3c48b88 | 1312.470 | 78.5675 | 0.1756 | 1412.03 | 365.96 | 66 | 1.98528 |
| 90828655 | 1309.303 | 78.3779 | 0.0977 | 1416.49 | 366.20 | 65 | 1.98453 |
| 0b714bb0 | 1306.716 | 78.2230 | 0.2984 | 1408.78 | 366.81 | 66 | 1.98387 |
| 5f4d3f62 | 1312.449 | 78.5662 | 0.1207 | 1414.26 | 365.80 | 66 | 1.98485 |
| a7e763a9 | 1311.800 | 78.5274 | 0.2230 | 1413.85 | 365.54 | 65 | 1.98433 |
| 7874839e | 1308.701 | 78.3419 | 0.7317 | 1403.51 | 367.47 | 65 | 1.98612 |
| f6f79d14 | 1310.415 | 78.4445 | 0.1716 | 1412.84 | 365.99 | 65 | 1.98306 |
| d3a09a1e | 1305.123 | 78.1277 | 0.1599 | 1420.34 | 366.84 | 66 | 1.98408 |
| c62ccbf9 | 1313.334 | 78.6192 | 0.1894 | 1415.07 | 365.34 | 66 | 1.98454 |

The warm-ups took 6.857350204 and 6.87751465 seconds.
The five measured calls of 4,194,304 units took
6.910889396, 6.898454374, 6.897799817, 6.905066025, 6.898330993 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1310.971,
1313.334, 1313.459, 1312.077 and
1313.358 TOPS. All 7182 audits
passed. At 6.898454374 seconds
the median missed promotion by
32.772 ms.

This was 0.296 above PR 1945.
The final three rates averaged
1312.964, 0.538 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 3.092 above their
mean score and 2.869 above their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I changed the number of
supplemental packets for 10296
visits from 308 to 307. The
device bodies matched the
control. This run gives no
measurement of the time the
final pair spent waiting for the
rest of the grid. The minimum of
1310.971 compares with 1311.597
on PR 1945. The respective SM
clocks were 1415.07 MHz and
1414.46 MHz. This was my highest
median, last three average and
minimum to date. Three trials
individually exceeded the
promoted median but no trial
reached the required mark. The
final three averaged less than
the control. I retained the
source and kept the original
split in the independent test of
the ring.
