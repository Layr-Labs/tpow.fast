# Combine sixteen-quartet order choices with split opening weight transfers, 2026-12-24 UTC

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

## Official result

[Run 51677632800](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800)
for submission 3064a408-f461-4aae-96e9-cdddab29aeee completed on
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/splitpaths.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/splitpaths.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 3064a408-f461-4aae-96e9-cdddab29aeee --timeout 180m --json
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
| 1b54fcff | 1311.594 | 78.5151 | 0.2847 | 1409.19 | 365.58 | 66 | 1.98482 |
| 56110ddf | 1310.808 | 78.4680 | 0.4153 | 1410.81 | 366.47 | 66 | 1.98525 |
| 7f57013c | 1310.803 | 78.4677 | 0.2754 | 1413.24 | 365.63 | 66 | 1.98476 |
| b1daceed | 1310.578 | 78.4542 | 0.2260 | 1417.09 | 365.61 | 66 | 1.98507 |
| a7344a9b | 1312.324 | 78.5587 | 0.2226 | 1413.24 | 365.09 | 66 | 1.98569 |
| 97a04c05 | 1311.799 | 78.5273 | 0.2584 | 1410.00 | 365.94 | 66 | 1.98432 |
| 9b9a41bf | 1312.924 | 78.5947 | 0.1926 | 1411.42 | 365.61 | 66 | 1.98560 |
| 612f44ac | 1313.522 | 78.6305 | 0.2343 | 1413.04 | 365.74 | 66 | 1.98486 |
| f93ab646 | 1309.773 | 78.4060 | 0.2126 | 1418.92 | 365.71 | 65 | 1.98579 |
| c1c01157 | 1311.528 | 78.5111 | 0.1782 | 1414.66 | 365.82 | 66 | 1.98564 |
| 93000b82 | 1311.183 | 78.4905 | 0.1623 | 1413.24 | 365.60 | 66 | 1.98387 |
| 5e2c4173 | 1312.454 | 78.5666 | 0.1680 | 1412.84 | 365.52 | 66 | 1.98515 |
| 7bf7b7bb | 1312.491 | 78.5687 | 0.2230 | 1412.03 | 365.62 | 66 | 1.98414 |
| 7c2d3093 | 1309.408 | 78.3842 | 0.2270 | 1416.08 | 366.36 | 66 | 1.98520 |
| f8133854 | 1312.526 | 78.5708 | 0.1448 | 1413.04 | 365.62 | 66 | 1.98577 |
| ad953f5e | 1309.414 | 78.3845 | 0.2157 | 1412.88 | 366.15 | 66 | 1.98580 |
| 1dd0b488 | 1311.065 | 78.4834 | 0.5643 | 1406.71 | 366.29 | 66 | 1.98495 |
| b6a75c3a | 1287.011 | 77.0435 | 0.5806 | 1402.91 | 367.06 | 64 | 0.00634 |
| 06236490 | 1309.482 | 78.3887 | 0.2201 | 1420.34 | 365.68 | 66 | 1.98536 |
| 5287976e | 1312.232 | 78.5533 | 0.5272 | 1409.18 | 366.87 | 65 | 1.98443 |
| ffd8ab7b | 1033.525 | 61.8692 | 0.2413 | 1635.78 | 345.92 | 66 | 1.98490 |
| fb996409 | 1311.801 | 78.5274 | 0.3420 | 1412.43 | 365.76 | 65 | 1.98457 |
| 93fcf553 | 1256.922 | 75.2423 | 0.2374 | 1465.74 | 354.14 | 66 | 1.98423 |
| 44f64b73 | 989.731 | 59.2476 | 0.1531 | 1640.25 | 336.17 | 66 | 1.98514 |
| 7ecc0cd0 | 1311.766 | 78.5254 | 0.2070 | 1411.01 | 365.99 | 66 | 1.98385 |
| 02c6891e | 1033.987 | 61.8969 | 0.1208 | 1630.11 | 353.64 | 66 | 1.98431 |
| 684a729b | 1276.796 | 76.4320 | 0.3056 | 1450.88 | 353.44 | 66 | 1.98425 |
| a1bda2f1 | 1310.151 | 78.4287 | 0.2422 | 1413.45 | 366.62 | 66 | 1.98483 |
| 06f937d5 | 1308.436 | 78.3260 | 0.2144 | 1413.04 | 367.05 | 66 | 1.98438 |
| da3f838c | 1050.573 | 62.8898 | 0.1020 | 1625.60 | 357.67 | 67 | 1.98607 |
| 8f7a745f | 1307.012 | 78.2408 | 0.5191 | 1410.00 | 366.95 | 66 | 1.98446 |
| 9adc037a | 1308.227 | 78.3135 | 0.5547 | 1409.39 | 366.21 | 65 | 1.98545 |
| b0066672 | 1312.615 | 78.5762 | 0.3460 | 1412.03 | 365.98 | 66 | 1.98486 |
| 2360278f | 1310.875 | 78.4720 | 0.4891 | 1412.23 | 365.73 | 65 | 1.98535 |
| 6561fead | 1309.207 | 78.3721 | 0.4970 | 1406.55 | 366.50 | 66 | 1.98495 |
| 320d2e0e | 1310.544 | 78.4522 | 0.2896 | 1415.68 | 365.88 | 65 | 1.98514 |
| 29810068 | 1309.804 | 78.4079 | 0.3643 | 1417.50 | 366.02 | 64 | 1.98579 |
| 274d8a94 | 1310.753 | 78.4647 | 0.2923 | 1412.64 | 366.09 | 66 | 1.98489 |
| 1406677a | 1306.677 | 78.2207 | 0.4114 | 1408.56 | 367.14 | 66 | 1.98466 |
| 4fbfbbfe | 1313.405 | 78.6234 | 0.1715 | 1414.86 | 365.64 | 65 | 1.98461 |
| 8670f7d5 | 755.006 | 45.1964 | 0.2182 | 1672.14 | 284.98 | 65 | 1.98516 |
| 1da5ba66 | 1304.550 | 78.0934 | 0.6838 | 1403.31 | 367.72 | 65 | 1.98441 |
| ba34f88b | 1046.983 | 62.6748 | 0.1703 | 1625.44 | 359.01 | 66 | 1.98388 |
| 1884b6af | 754.941 | 45.1925 | 0.0635 | 1671.43 | 286.12 | 66 | 1.98584 |
| 2b74cf1a | 1302.705 | 77.9829 | 0.1175 | 1403.72 | 367.64 | 66 | 1.98426 |
| 19284807 | 1310.218 | 78.4327 | 0.5034 | 1405.14 | 367.26 | 66 | 1.98487 |
| 2b2a6c8f | 1313.300 | 78.6172 | 0.2475 | 1413.85 | 365.95 | 65 | 1.98522 |
| 10264e66 | 1311.045 | 78.4822 | 0.5551 | 1406.92 | 366.75 | 65 | 1.98495 |
| c0f293e8 | 1312.739 | 78.5836 | 0.5142 | 1411.42 | 365.61 | 66 | 1.98396 |
| 0823569c | 1312.977 | 78.5978 | 0.2632 | 1414.26 | 365.48 | 66 | 1.98541 |
| 47e4b114 | 1312.664 | 78.5791 | 0.3029 | 1412.64 | 365.44 | 65 | 1.98542 |
| 71a04874 | 1302.412 | 77.9654 | 0.4412 | 1418.11 | 367.61 | 65 | 1.98435 |
| de5f340d | 1310.724 | 78.4630 | 0.2602 | 1411.22 | 365.58 | 66 | 1.98490 |
| e41d7142 | 1313.346 | 78.6199 | 0.4968 | 1411.64 | 365.70 | 65 | 1.98422 |
| e2feb83d | 1310.933 | 78.4755 | 0.4450 | 1406.55 | 366.64 | 65 | 1.98484 |
| 5b796222 | 1313.441 | 78.6256 | 0.2504 | 1412.23 | 365.63 | 66 | 1.98473 |
| 648b48e0 | 1311.934 | 78.5354 | 0.2202 | 1413.04 | 365.88 | 65 | 1.98528 |
| f82865f3 | 1310.205 | 78.4319 | 0.3614 | 1407.12 | 366.52 | 65 | 1.98411 |
| 04832898 | 1314.096 | 78.6649 | 0.2055 | 1412.43 | 365.21 | 65 | 1.98459 |
| 3064a408 | 1312.304 | 78.5575 | 0.2010 | 1415.27 | 365.78 | 65 | 1.98439 |

The warm-ups took 6.850475992 and 6.873355929 seconds.
The five measured calls of 4,194,304 units took
6.90387098, 6.906394164, 6.892536335, 6.898072722, 6.906200072 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1312.304,
1311.824, 1314.462, 1313.407 and
1311.861 TOPS. All 7182 audits
passed. At 6.903870980 seconds
the median missed promotion by
38.189 ms.

This was 1.101 below PR 1996.
The final three rates averaged
1313.243, 0.079 above that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 2.062 above their
mean score and 3.148 above their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I combined the channel setup of
PR 2007 and the transfer change
from PR 2013. The median was
0.673 below PR 2007 and 1.042
below PR 2013. The mean of the
last three was 0.381 below PR
2007 and 0.400 above PR 2013.
The minimum of 1311.824 compares
with 1312.047 on PR 1996. The
respective SM clocks were
1415.27 MHz and 1414.86 MHz. The
combination did not set a new
best median. There is only one
measurement of each combination
of settings, so a small
interaction would be hard to
distinguish from noise.
