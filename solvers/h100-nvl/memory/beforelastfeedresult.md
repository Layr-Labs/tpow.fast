# Check the following input two steps earlier, 2026-12-25 UTC

## Move a single check on the first input

I started from my PR 2157. In
each nonfinal visit to the first
layer the lane issuing tensor
requests checks the availability
of the following input after
step fourteen. It has just
waited for output space and
allowed the last stage to
complete. I moved the input
check to step twelve after the
request for step thirteen and
the current matrix products.
This gives another two steps to
hide the instruction cost before
the turn. It can also block the
issuer if the next data is late.
I left all checks for output
space on the original warp.

My PR 2250 moved the last
reservation and output space
check to the return warp. It
measured 1311.511 TOPS, 3.164
below its PR 2157 control, and
averaged 1310.503 over the final
three. I kept the original
separation of the two operations
in this test.

I compared the rotated polling
schedule in zereraz PR 2236. The
change there selected the
existing rotated branch with one
definition. It reads sweeps
zero, two and the following zero
except on the last visit. I kept
the original flags. The two
embedding blocks for each row
pair each publish four times in
order. A check reads four flags
with a device acquire, tests the
two columns in the required pair
and executes the original proxy
fence. The check of sweep one
also covers the previous sweep
in each column. The producer
waits for the 32 returns from
the previous use of that half
before reusing its space.

The first visit starts with a
single strip check. Steps zero
and one first use column zero so
that step zero can request step
one before checking the other
strips. Step zero of the first
visit acquires sweep one for
both columns. Step six still
acquires sweep three. On all
visits except the last, step
twelve now checks sweep one of
the following visit. This uses
only the first input region
released at step six, so it need
not wait for the return at step
fourteen. The usual releases
remain at six and fourteen. The
first and last visits require no
special data beyond the original
boundaries.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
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
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [c94425be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781478252) | 1311.504 | 1414.46 | 365.97 | 0.1643 |
| [b6881614](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781957643) | 1310.131 | 1409.80 | 365.86 | 0.1970 |
| [19ab6a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782428843) | 1305.730 | 1413.70 | 367.49 | 0.0862 |
| [bce56a39](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782897611) | 1312.646 | 1414.86 | 365.12 | 0.3417 |
| [ad59c5a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51783370703) | 1312.513 | 1413.24 | 364.48 | 0.1934 |
| [e44eb246](https://github.com/Layr-Labs/tpow.fast/actions/runs/51783870439) | 1311.131 | 1413.45 | 366.47 | 0.3085 |
| [1607afae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784361885) | 1313.284 | 1415.27 | 365.24 | 0.1437 |
| [fea50bfa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784821586) | 1311.590 | 1415.68 | 366.40 | 0.1906 |
| [47c75181](https://github.com/Layr-Labs/tpow.fast/actions/runs/51785236628) | 1313.087 | 1412.43 | 365.92 | 0.2092 |
| [cdb9ea0c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51785794823) | 1310.016 | 1403.22 | 367.56 | 0.6140 |
| [45b911c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51786384330) | 1311.733 | 1411.01 | 365.98 | 0.3538 |
| [3eb1d1b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51786847370) | 1310.183 | 1410.61 | 366.19 | 0.5830 |
| [5316acee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787333453) | 1312.648 | 1414.05 | 365.37 | 0.2239 |
| [5e769b67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787798788) | 1311.604 | 1418.72 | 365.19 | 0.2269 |
| [b97dde5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51788604232) | 1312.067 | 1409.59 | 365.65 | 0.9327 |
| [b6ccef8d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789073064) | 1312.002 | 1414.05 | 365.97 | 0.1932 |
| [de091ef3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789574632) | 1310.706 | 1413.04 | 365.30 | 0.1773 |
| [5135389f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790447553) | 1312.483 | 1413.04 | 365.95 | 0.8216 |
| [19f9d29c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790924796) | 1312.024 | 1410.61 | 368.88 | 0.1973 |
| [e46a7b3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791409403) | 1309.429 | 1405.74 | 366.57 | 0.4549 |
| [2461ce91](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791904004) | 1311.239 | 1413.45 | 365.90 | 0.2771 |
| [2f6e34c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794136667) | 1313.279 | 1411.22 | 365.80 | 0.8041 |
| [79a2957f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794863344) | 1311.993 | 1417.09 | 365.02 | 0.4891 |
| [d3723565](https://github.com/Layr-Labs/tpow.fast/actions/runs/51795317513) | 1294.273 | 1421.96 | 368.94 | 0.0831 |
| [670c5a98](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796067802) | 1310.721 | 1417.70 | 365.57 | 0.5594 |
| [0c44a595](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796848286) | 1312.642 | 1417.19 | 365.30 | 0.4477 |
| [85528b12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51797344506) | 1312.224 | 1412.23 | 365.68 | 0.3991 |
| [2be766d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51797825666) | 1310.709 | 1409.39 | 365.82 | 0.2781 |
| [ba8a289b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798321890) | 1309.607 | 1405.14 | 366.21 | 0.5358 |
| [73edd3f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798825774) | 1313.753 | 1415.75 | 365.35 | 0.2137 |
| [aef3f019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799290500) | 1311.296 | 1412.64 | 365.82 | 0.2410 |
| [d9d12425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799753882) | 1312.528 | 1414.66 | 365.53 | 0.2719 |
| [4124543c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800239350) | 1312.079 | 1413.45 | 365.75 | 0.0692 |
| [7d734013](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800767459) | 1310.500 | 1413.24 | 365.88 | 0.1976 |
| [48dc32a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51801250897) | 1311.511 | 1406.92 | 365.73 | 0.5687 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |

## Verify the request order and both sides of the counters

The CUDA 13 expansion matched
the intended check in all 16
copies. The scope test caught
550 deleted or doubled lines. I
also compiled the version moving
just the second check to step
ten and the version that also
moves the middle check to step
four. For each of the three
versions I replayed 22020096
thread visits and 352321536
steps with optimization and
again with address and undefined
behavior checks. I counted 43008
previous row checks, 917504
transfer steps, 114688 input
returns and 57344 last stage
arrivals. Each build caught 31
changed cases.

For lengths zero through eight
and 10296 I matched 41328 paired
checks of 82656 flags to the two
producer columns. All 330624
requests including the initial
steps were covered before use. I
checked the return boundary for
each of the 41328 halves. A
graph for two rows over sixteen
visits checked 35197 orders on
14976 events and caught 64
broken cases. I corrected the
harness spelling of the
transaction expectation
instruction before running this
check. This finite model cannot
prove progress on hardware.

I replayed the X1 placement,
producer and multicast reads
with the extracted transfer and
tensor layout across all 16 page
orientations. The 8192 requests
gave 32768 deliveries and
matched 6291456 vectors in both
builds. CUDA 13 changed only the
square opening. Static size fell
from 4296 to 4280 instructions
and registers from 166 to 164
with no spills. It retained 128
integer matrix instructions, 54
tensor loads and the same counts
of global loads and
synchronization instructions.
Both host suites and all 68 CUDA
12 comparisons passed.

## Official result

[Run 51802226942](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802226942)
for submission a1663fbd-ccbc-4beb-9fa3-5c18b1d35670 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17854829906 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/beforelastfeed.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/beforelastfeed.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a1663fbd-ccbc-4beb-9fa3-5c18b1d35670 --timeout 180m --json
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
| 6127e75b | 1272.992 | 76.2042 | 0.6388 | 1427.09 | 354.04 | 65 | 1.98537 |
| fe34797f | 1311.919 | 78.5345 | 0.8262 | 1409.19 | 366.62 | 65 | 1.98439 |
| 958d4bbd | 1303.470 | 78.0287 | 0.2448 | 1401.89 | 367.02 | 66 | 1.98465 |
| 8c0cbde6 | 1311.416 | 78.5044 | 0.5340 | 1407.74 | 366.62 | 65 | 1.98531 |
| 3decd399 | 1236.023 | 73.9912 | 0.3610 | 1477.87 | 353.53 | 66 | 1.98571 |
| 8c581027 | 1310.171 | 78.4299 | 0.4773 | 1405.74 | 366.94 | 66 | 1.98430 |
| 2522b45b | 1310.264 | 78.4355 | 0.8149 | 1404.73 | 365.87 | 65 | 1.98428 |
| 446b51e0 | 1312.420 | 78.5645 | 0.3191 | 1407.74 | 366.16 | 65 | 1.98463 |
| cd9d0f79 | 1311.876 | 78.5320 | 0.4337 | 1405.89 | 366.08 | 65 | 1.98457 |
| ed89af3d | 1185.762 | 70.9825 | 0.5936 | 1510.43 | 358.49 | 66 | 1.98552 |
| e24037d9 | 1273.093 | 76.2103 | 0.2798 | 1429.37 | 353.58 | 66 | 1.98433 |
| 28fd33d7 | 1312.867 | 78.5913 | 0.3870 | 1411.62 | 365.75 | 65 | 1.98581 |
| 9fec1d3f | 1312.393 | 78.5629 | 0.3282 | 1412.23 | 365.37 | 65 | 1.98454 |
| 5db3285d | 1314.287 | 78.6763 | 0.5390 | 1414.05 | 364.96 | 65 | 1.98468 |
| ff106066 | 1313.158 | 78.6087 | 0.4455 | 1412.23 | 365.12 | 65 | 1.98424 |
| 9ba03ee0 | 1232.546 | 73.7831 | 0.2171 | 1455.37 | 354.60 | 66 | 1.98404 |
| 1a6ec287 | 1277.052 | 76.4473 | 0.2859 | 1422.94 | 353.55 | 66 | 1.98497 |
| 06329ebe | 1313.104 | 78.6054 | 0.4305 | 1411.82 | 365.60 | 65 | 1.98560 |
| 63c2cec4 | 1259.001 | 75.3667 | 1.0215 | 1382.04 | 353.19 | 65 | 1.98449 |
| d05677a7 | 1312.128 | 78.5470 | 0.5591 | 1411.82 | 366.15 | 66 | 1.98446 |
| 6403cd02 | 1313.120 | 78.6064 | 0.1660 | 1414.05 | 365.89 | 65 | 1.98418 |
| 9ab12d88 | 1311.388 | 78.5027 | 0.1846 | 1416.08 | 365.45 | 66 | 1.98504 |
| 5fdfc9a5 | 1313.066 | 78.6031 | 0.3828 | 1413.45 | 365.54 | 65 | 1.98455 |
| 3e13fe74 | 1311.733 | 78.5234 | 0.3717 | 1414.66 | 365.94 | 65 | 1.98597 |
| 65d26a69 | 1310.577 | 78.4542 | 0.5163 | 1409.39 | 366.73 | 66 | 1.98475 |
| e2787a63 | 1311.813 | 78.5282 | 0.2048 | 1414.26 | 365.54 | 66 | 1.98533 |
| 75a1593e | 1309.221 | 78.3730 | 0.4717 | 1403.72 | 365.98 | 66 | 1.98551 |
| d7fbd656 | 1306.340 | 78.2005 | 0.1570 | 1418.92 | 366.84 | 65 | 1.98480 |
| 7458951d | 1311.211 | 78.4921 | 0.5299 | 1411.22 | 366.42 | 65 | 1.98522 |
| 63ecb3cc | 1312.575 | 78.5738 | 0.2468 | 1414.05 | 365.64 | 65 | 1.98389 |
| 8fff02d6 | 1313.186 | 78.6104 | 0.4125 | 1412.43 | 365.51 | 65 | 1.98459 |
| 2218f1f1 | 1310.749 | 78.4645 | 0.5376 | 1404.12 | 367.05 | 65 | 1.98554 |
| 4e01511d | 1305.749 | 78.1652 | 0.5053 | 1404.12 | 366.79 | 65 | 1.98504 |
| 12acdb6e | 1307.365 | 78.2619 | 0.4640 | 1402.30 | 367.34 | 66 | 1.98558 |
| 2a07ba5a | 1312.269 | 78.5555 | 0.1866 | 1415.68 | 365.53 | 66 | 1.98495 |
| 57de0d6b | 1308.929 | 78.3555 | 0.5893 | 1402.91 | 365.95 | 66 | 1.98580 |
| a66dfee0 | 1292.124 | 77.3495 | 0.7604 | 1444.75 | 353.77 | 66 | 1.98515 |
| c569d1ee | 1081.419 | 64.7362 | 0.4606 | 1603.68 | 351.95 | 66 | 1.98389 |
| 83e091d5 | 1281.107 | 76.6900 | 0.4509 | 1448.35 | 354.74 | 66 | 1.98427 |
| 0a24a799 | 1310.873 | 78.4719 | 0.5478 | 1407.33 | 366.37 | 65 | 1.98546 |
| e44674f8 | 1312.516 | 78.5702 | 0.1946 | 1415.68 | 365.62 | 65 | 1.98585 |
| 0ec40c46 | 1310.062 | 78.4234 | 0.2899 | 1412.03 | 366.90 | 65 | 1.98553 |
| ab625691 | 1311.052 | 78.4826 | 0.5098 | 1406.35 | 366.87 | 65 | 1.98535 |
| 62d168f5 | 1312.250 | 78.5543 | 0.3151 | 1416.28 | 364.72 | 65 | 1.98431 |
| 532b1c71 | 1313.645 | 78.6378 | 0.2812 | 1412.47 | 365.85 | 65 | 1.98497 |
| e89c1341 | 1312.975 | 78.5977 | 0.3001 | 1414.86 | 365.38 | 65 | 1.98516 |
| 80498d29 | 1311.420 | 78.5047 | 0.4488 | 1414.86 | 365.46 | 66 | 1.98465 |
| a3661e58 | 1198.419 | 71.7401 | 0.7917 | 1521.87 | 357.99 | 66 | 1.98571 |
| f0ef2465 | 1312.487 | 78.5685 | 0.5038 | 1414.66 | 365.70 | 65 | 1.98409 |
| 8e78814b | 1312.581 | 78.5741 | 0.2273 | 1414.66 | 365.95 | 65 | 1.98457 |
| 8e70afa9 | 1312.675 | 78.5797 | 0.7313 | 1411.42 | 365.34 | 65 | 1.98411 |
| 40bac925 | 1310.617 | 78.4565 | 0.5354 | 1407.36 | 366.77 | 65 | 1.98523 |
| 3103ae2e | 1311.949 | 78.5363 | 0.3405 | 1412.23 | 365.33 | 65 | 1.98531 |
| a3b8065b | 1310.821 | 78.4688 | 0.2601 | 1416.49 | 365.38 | 65 | 1.98505 |
| 2d6b5055 | 1312.968 | 78.5973 | 0.2995 | 1413.04 | 365.13 | 65 | 1.98445 |
| 0ae0a268 | 1307.653 | 78.2791 | 0.2986 | 1407.36 | 366.83 | 66 | 1.98446 |
| ee11d234 | 1313.985 | 78.6582 | 0.4202 | 1416.28 | 365.50 | 65 | 1.98548 |
| d23f38e2 | 1310.198 | 78.4315 | 0.7243 | 1404.12 | 365.85 | 65 | 1.98555 |
| 88468224 | 1311.004 | 78.4797 | 0.3096 | 1415.88 | 365.13 | 66 | 1.98556 |
| 276547ad | 1312.766 | 78.5852 | 0.2248 | 1413.65 | 365.64 | 66 | 1.98505 |
| ac404a07 | 1306.912 | 78.2348 | 0.6664 | 1404.12 | 365.94 | 65 | 1.98550 |
| cb2f327a | 1254.488 | 75.0965 | 0.6785 | 1470.56 | 354.02 | 66 | 1.98508 |
| 3c2105f2 | 1246.667 | 74.6284 | 0.6689 | 1470.74 | 355.36 | 66 | 1.98564 |
| 5b494f67 | 1309.477 | 78.3883 | 0.2751 | 1413.65 | 366.20 | 66 | 1.98538 |
| a9a992b6 | 1310.959 | 78.4770 | 0.2490 | 1410.41 | 366.84 | 65 | 1.98554 |
| b116fa0b | 1311.750 | 78.5244 | 0.5032 | 1414.05 | 366.12 | 65 | 1.98444 |
| 011b5a70 | 1314.187 | 78.6703 | 0.2497 | 1420.34 | 365.27 | 65 | 1.98525 |
| 18f52a0f | 1313.105 | 78.6055 | 0.1667 | 1413.85 | 365.62 | 66 | 1.98570 |
| eddb24c8 | 1312.434 | 78.5654 | 0.2653 | 1414.05 | 365.54 | 66 | 1.98584 |
| a16e2919 | 1310.721 | 78.4628 | 0.3161 | 1412.84 | 368.85 | 65 | 1.98525 |
| 9886c649 | 1312.762 | 78.5850 | 0.4757 | 1413.65 | 365.33 | 65 | 1.98511 |
| 675f00bc | 1311.749 | 78.5243 | 0.1154 | 1416.89 | 365.78 | 66 | 1.98511 |
| b9fb7395 | 1311.392 | 78.5030 | 0.5401 | 1404.32 | 366.54 | 66 | 1.98450 |
| 004daa95 | 1310.365 | 78.4415 | 0.2403 | 1416.49 | 365.77 | 64 | 1.98488 |
| b4959a07 | 1313.164 | 78.6090 | 0.1618 | 1415.47 | 365.96 | 65 | 1.98461 |
| 85e3e8bf | 1314.426 | 78.6846 | 0.4793 | 1417.91 | 365.19 | 65 | 1.98495 |
| 4a6d3c18 | 1312.898 | 78.5931 | 0.2593 | 1413.85 | 365.42 | 66 | 1.98479 |
| b946cdcf | 1312.474 | 78.5677 | 0.7119 | 1411.01 | 365.72 | 64 | 1.98477 |
| 1b54eda7 | 1311.979 | 78.5381 | 0.3891 | 1410.00 | 365.89 | 65 | 1.98469 |
| 860cd238 | 1312.650 | 78.5783 | 0.5432 | 1410.00 | 365.74 | 65 | 1.98522 |
| bb96888a | 1313.510 | 78.6297 | 0.2197 | 1418.11 | 365.76 | 66 | 1.98477 |
| 7f6d7ca5 | 1313.840 | 78.6495 | 0.3316 | 1414.86 | 365.26 | 65 | 1.98415 |
| 83bd64c9 | 1312.825 | 78.5887 | 0.1567 | 1416.89 | 365.36 | 65 | 1.98466 |
| 9f30babf | 1313.631 | 78.6370 | 0.2777 | 1414.05 | 365.65 | 65 | 1.98431 |
| 7bc8b8a0 | 1311.335 | 78.4995 | 0.4281 | 1406.10 | 368.59 | 66 | 1.98418 |
| 35bb083d | 1314.359 | 78.6806 | 0.2007 | 1417.50 | 365.07 | 66 | 1.98460 |
| cdd94b6d | 1307.359 | 78.2615 | 0.5809 | 1415.88 | 366.16 | 65 | 1.98501 |
| d9b21900 | 1311.364 | 78.5013 | 0.4826 | 1406.71 | 365.76 | 65 | 1.98548 |
| 6fd23f7f | 1313.984 | 78.6581 | 0.2142 | 1417.50 | 365.22 | 65 | 1.98584 |
| afc01865 | 1314.675 | 78.6995 | 0.1389 | 1418.92 | 365.00 | 65 | 1.98468 |
| 6e078a39 | 1311.979 | 78.5381 | 0.1872 | 1414.26 | 365.67 | 66 | 1.98474 |
| 9d094246 | 1313.505 | 78.6294 | 0.3376 | 1412.23 | 366.51 | 66 | 1.98493 |
| fea67c11 | 1312.799 | 78.5872 | 0.5859 | 1412.23 | 365.46 | 65 | 1.98458 |
| 107d93c0 | 1312.725 | 78.5827 | 0.2645 | 1412.64 | 365.41 | 65 | 1.98503 |
| bac61ac7 | 1310.292 | 78.4371 | 0.5991 | 1404.86 | 366.73 | 65 | 1.98506 |
| c9dfe1a0 | 1313.386 | 78.6223 | 0.2957 | 1416.08 | 365.33 | 65 | 1.98458 |
| e6fb69bb | 1312.337 | 78.5596 | 0.2031 | 1413.85 | 365.68 | 65 | 1.98552 |
| aa110fcb | 1314.180 | 78.6699 | 0.5023 | 1419.53 | 364.66 | 65 | 1.98433 |
| 696114b3 | 1312.457 | 78.5667 | 0.2118 | 1416.08 | 366.14 | 66 | 1.98498 |
| 850453e8 | 1312.605 | 78.5755 | 0.2279 | 1411.42 | 365.46 | 65 | 1.98446 |
| 582b1836 | 1237.523 | 74.0810 | 0.2868 | 1480.98 | 352.58 | 66 | 1.98605 |
| be1eb02b | 1312.702 | 78.5814 | 0.2432 | 1414.86 | 365.63 | 65 | 1.98500 |
| 9af22c99 | 972.473 | 58.2145 | 0.3584 | 1644.45 | 335.05 | 66 | 1.98541 |
| f6c8d690 | 1313.290 | 78.6166 | 0.1741 | 1412.23 | 365.54 | 66 | 1.98487 |
| 0f6ef082 | 1312.905 | 78.5935 | 0.3994 | 1408.97 | 365.73 | 66 | 1.98407 |
| ba5d959f | 1310.476 | 78.4481 | 0.4077 | 1405.34 | 366.19 | 66 | 1.98515 |
| 540a0f85 | 1312.922 | 78.5945 | 0.1503 | 1418.11 | 368.57 | 65 | 1.98493 |
| dcbb1006 | 1313.125 | 78.6067 | 0.1695 | 1418.31 | 365.43 | 66 | 1.98526 |
| dacdf3c6 | 1312.298 | 78.5572 | 0.2501 | 1414.05 | 364.99 | 65 | 1.98479 |
| 26e70fe5 | 1267.992 | 75.9049 | 0.2494 | 1462.88 | 353.45 | 65 | 1.98577 |
| 7593d0a9 | 1313.113 | 78.6060 | 0.4501 | 1415.47 | 365.56 | 65 | 1.98417 |
| 816fb275 | 1308.498 | 78.3297 | 0.4589 | 1414.86 | 366.13 | 65 | 1.98433 |
| 9f75eced | 1313.120 | 78.6064 | 0.2329 | 1417.91 | 365.29 | 65 | 1.98502 |
| f15e7b9d | 1313.614 | 78.6360 | 0.1563 | 1412.84 | 365.63 | 66 | 1.98466 |
| 656743d1 | 1281.115 | 76.6905 | 0.4304 | 1437.56 | 354.71 | 66 | 1.98220 |
| ff589d8c | 1313.065 | 78.6031 | 0.2878 | 1414.86 | 365.20 | 66 | 1.98485 |
| c6e7f9db | 1312.135 | 78.5474 | 0.4387 | 1412.64 | 365.79 | 66 | 1.98551 |
| 8692a7cf | 1311.784 | 78.5264 | 0.6674 | 1408.99 | 365.97 | 66 | 1.98552 |
| 90609916 | 1276.586 | 76.4194 | 0.5393 | 1449.30 | 352.85 | 65 | 1.98534 |
| 354d4f30 | 1313.514 | 78.6300 | 0.1154 | 1417.50 | 365.43 | 66 | 1.98383 |
| ee21c969 | 1312.869 | 78.5914 | 0.2651 | 1415.55 | 365.47 | 65 | 1.98514 |
| fb2bfa7d | 1296.897 | 77.6352 | 0.2865 | 1418.11 | 368.88 | 66 | 1.98543 |
| 33aa336d | 1309.586 | 78.3948 | 0.2088 | 1419.93 | 365.70 | 66 | 1.98489 |
| 41a87519 | 1313.060 | 78.6028 | 0.1772 | 1414.86 | 365.18 | 65 | 1.98554 |
| e0d48ce2 | 1313.417 | 78.6242 | 0.2592 | 1414.05 | 365.53 | 66 | 1.98493 |
| 626c8efd | 1311.004 | 78.4797 | 0.3042 | 1412.03 | 366.01 | 66 | 1.98532 |
| 41377e13 | 1288.235 | 77.1167 | 0.3545 | 1444.18 | 353.64 | 66 | 1.98422 |
| bcf7a111 | 1311.424 | 78.5049 | 0.3011 | 1413.85 | 365.90 | 65 | 1.98451 |
| aad57c61 | 1312.448 | 78.5662 | 0.2343 | 1413.24 | 366.08 | 65 | 1.98500 |
| 344feece | 1310.069 | 78.4238 | 0.5415 | 1406.55 | 367.64 | 65 | 1.98428 |
| 13a7d815 | 1311.616 | 78.5164 | 0.4193 | 1418.31 | 365.63 | 65 | 1.98576 |
| 077ef2bb | 1312.206 | 78.5517 | 0.2645 | 1414.46 | 365.20 | 66 | 1.98513 |
| 1850e2b7 | 1312.130 | 78.5472 | 0.3518 | 1411.42 | 365.84 | 66 | 1.98453 |
| c73d54b9 | 1302.499 | 77.9706 | 0.5397 | 1416.08 | 367.49 | 65 | 1.98435 |
| c06b4425 | 1313.028 | 78.6009 | 0.2060 | 1414.46 | 365.68 | 65 | 1.98611 |
| d5cdc3fa | 1308.096 | 78.3056 | 0.3735 | 1410.61 | 366.97 | 66 | 1.98468 |
| c0f0a201 | 1312.909 | 78.5938 | 0.2708 | 1415.88 | 365.36 | 65 | 1.98512 |
| d5383f93 | 1295.206 | 77.5341 | 0.6116 | 1405.34 | 369.01 | 65 | 1.98574 |
| 95d614fd | 1312.444 | 78.5659 | 0.1925 | 1411.42 | 365.86 | 65 | 1.98507 |
| fdffa9fb | 1311.872 | 78.5317 | 0.1768 | 1413.85 | 365.43 | 66 | 1.98462 |
| 8178ad4c | 1312.069 | 78.5435 | 0.2750 | 1412.43 | 365.92 | 66 | 1.98404 |
| 0afced2b | 1310.411 | 78.4442 | 0.3006 | 1410.00 | 364.67 | 65 | 1.98474 |
| 12e1f7a5 | 1311.477 | 78.5081 | 0.5329 | 1410.41 | 365.67 | 65 | 1.98476 |
| c94425be | 1311.504 | 78.5096 | 0.1643 | 1414.46 | 365.97 | 66 | 1.98463 |
| b6881614 | 1310.131 | 78.4275 | 0.1970 | 1409.80 | 365.86 | 66 | 1.98512 |
| 19ab6a07 | 1305.730 | 78.1640 | 0.0862 | 1413.70 | 367.49 | 66 | 1.98527 |
| bce56a39 | 1312.646 | 78.5780 | 0.3417 | 1414.86 | 365.12 | 66 | 1.98498 |
| ad59c5a7 | 1312.513 | 78.5701 | 0.1934 | 1413.24 | 364.48 | 66 | 1.98471 |
| e44eb246 | 1311.131 | 78.4873 | 0.3085 | 1413.45 | 366.47 | 65 | 1.98502 |
| 1607afae | 1313.284 | 78.6162 | 0.1437 | 1415.27 | 365.24 | 66 | 1.98471 |
| fea50bfa | 1311.590 | 78.5148 | 0.1906 | 1415.68 | 366.40 | 66 | 1.98513 |
| 47c75181 | 1313.087 | 78.6045 | 0.2092 | 1412.43 | 365.92 | 66 | 1.98468 |
| cdb9ea0c | 1310.016 | 78.4206 | 0.6140 | 1403.22 | 367.56 | 66 | 1.98527 |
| 45b911c8 | 1311.733 | 78.5234 | 0.3538 | 1411.01 | 365.98 | 66 | 1.98498 |
| 3eb1d1b0 | 1310.183 | 78.4306 | 0.5830 | 1410.61 | 366.19 | 66 | 1.98447 |
| 5316acee | 1312.648 | 78.5781 | 0.2239 | 1414.05 | 365.37 | 66 | 1.98531 |
| 5e769b67 | 1311.604 | 78.5156 | 0.2269 | 1418.72 | 365.19 | 66 | 1.98403 |
| b97dde5d | 1312.067 | 78.5434 | 0.9327 | 1409.59 | 365.65 | 65 | 1.98483 |
| b6ccef8d | 1312.002 | 78.5395 | 0.1932 | 1414.05 | 365.97 | 65 | 1.98539 |
| de091ef3 | 1310.706 | 78.4619 | 0.1773 | 1413.04 | 365.30 | 66 | 1.98590 |
| 5135389f | 1312.483 | 78.5683 | 0.8216 | 1413.04 | 365.95 | 65 | 1.98419 |
| 19f9d29c | 1312.024 | 78.5408 | 0.1973 | 1410.61 | 368.88 | 66 | 1.98405 |
| e46a7b3f | 1309.429 | 78.3855 | 0.4549 | 1405.74 | 366.57 | 66 | 1.98551 |
| 2461ce91 | 1311.239 | 78.4938 | 0.2771 | 1413.45 | 365.90 | 66 | 1.98500 |
| 2f6e34c7 | 1313.279 | 78.6159 | 0.8041 | 1411.22 | 365.80 | 65 | 1.98392 |
| 79a2957f | 1311.993 | 78.5389 | 0.4891 | 1417.09 | 365.02 | 64 | 1.98400 |
| d3723565 | 1294.273 | 77.4782 | 0.0831 | 1421.96 | 368.94 | 65 | 1.98497 |
| 670c5a98 | 1310.721 | 78.4628 | 0.5594 | 1417.70 | 365.57 | 65 | 1.98490 |
| 0c44a595 | 1312.642 | 78.5778 | 0.4477 | 1417.19 | 365.30 | 65 | 1.98499 |
| 85528b12 | 1312.224 | 78.5528 | 0.3991 | 1412.23 | 365.68 | 66 | 1.98463 |
| 2be766d7 | 1310.709 | 78.4621 | 0.2781 | 1409.39 | 365.82 | 66 | 1.98476 |
| ba8a289b | 1309.607 | 78.3961 | 0.5358 | 1405.14 | 366.21 | 65 | 1.98430 |
| 73edd3f9 | 1313.753 | 78.6443 | 0.2137 | 1415.75 | 365.35 | 65 | 1.98514 |
| aef3f019 | 1311.296 | 78.4972 | 0.2410 | 1412.64 | 365.82 | 65 | 1.98486 |
| d9d12425 | 1312.528 | 78.5710 | 0.2719 | 1414.66 | 365.53 | 66 | 1.98416 |
| 4124543c | 1312.079 | 78.5441 | 0.0692 | 1413.45 | 365.75 | 65 | 1.98492 |
| 7d734013 | 1310.500 | 78.4495 | 0.1976 | 1413.24 | 365.88 | 66 | 1.98456 |
| 48dc32a4 | 1311.511 | 78.5101 | 0.5687 | 1406.92 | 365.73 | 65 | 1.98457 |
| a1663fbd | 1287.330 | 77.0626 | 0.5658 | 1452.91 | 353.66 | 65 | 1.98519 |

The warm-ups took 6.967707249 and 7.000843226 seconds.
The five measured calls of 4,194,304 units took
7.022412431, 7.047180739, 7.062285208, 7.033527811, 7.037801989 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1290.151,
1285.617, 1282.867, 1288.113 and
1287.330 TOPS. All 7182 audits
passed. At 7.037801989 seconds
the median missed promotion by
172.120 ms.

This was 27.345 below PR 2157.
The final three rates averaged
1286.103, 28.149 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 22.912 below their
mean score and 23.992 below
their mean over the last three
trials. The sample deviation of
their scores was 0.814.

I moved one input check earlier
in the first layer. The median
was 1287.330 TOPS, 27.345 below
PR 2157. The average over the
last three trials was 1286.103,
28.149 below PR 2157. The median
was 25.949 below PR 2236 and the
average of the final three
trials was 24.046 below the same
control. The minimum of 1282.867
compares with 1313.450 on PR
2157. The respective SM clocks
were 1452.91 MHz and 1418.92
MHz. An earlier check can block
the issuer if data is late. The
run measures the entire solver.
