# Select the page half with the last coordinate of the opening weight map, 2026-12-23 UTC

## Question

How much of the opening address
calculation can come out of the
reduction loop while preserving
the small weight allocation and
all of its cache placement choices?
My goal is to take work off the
first warp before its requests.
For scale, even four exposed
cycles off each of fourteen fresh
steps would save only about 4 ms
over the two phases at constant
frequency. The amount of overlap
is unknown.

## Evidence

I rechecked these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [c526d140](https://github.com/Layr-Labs/tpow.fast/actions/runs/51013840288) | 1302.919 | 1406.15 | 367.78 | 0.0690 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [03d17f05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51192492387) | 1304.768 | 1407.77 | 366.79 | 0.3249 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [20b96d5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51227949224) | 1306.155 | 1410.41 | 367.11 | 0.2353 |

AbdelStark's PR 1095 put the first
two matrices in one 32 MiB array
using five-dimensional transfers.
My PR 1306 changed the number of
requests. The attempt fell short
at 1304.768. I kept one transfer
per fresh 32 KiB weight here.

PR 1355 averaged 1306.634 over
the last three rates. PR 1348
averaged 1307.511 and had a
slightly higher median, so I took
PR 1348 as the direct control.
The closing kernels in this
experiment are identical to it.

## Address mapping

Each weight panel consists of
eight 4 KiB blocks. The free byte
address bits 14, 16 and 18
select the block within a panel.
The two matrices occupy opposite
sides of a partition model whose
mask is 0xab000. Within a 2 MiB
page, bits 12, 13, 15, 17 and
19 contribute to this parity.

The old layout chose bit 12 for
the phase and assigned the other
four bits to the column. This
made both the second and fifth
coordinates of the five-dimensional
request depend on the panel.

Put the four column bits in byte
bits 12, 13, 15 and 17. Use bit
19 to select the phase, leaving
bits 20 and above for the panel
as before. XOR the role and the
parity of the column into each
bit of the 16-bit phase word.
Select its bit at the panel number
divided by two. This needs just
one changing coordinate per column.

| Coordinate | Origin | Length | Byte stride |
|---|---|---:|---:|
| X | 0 | 128 | 1 |
| Y | 32 times the low two column bits | 32 | 128 |
| Z | twice column bit two | 2 | 16384 |
| W | twice column bit three | 2 | 65536 |
| V | four times the panel plus twice the phase | 2 | 262144 |

Both packer and consumer use this
layout. A bad estimate of the
physical page half can only change
locality. A pair still occupies
two distinct halves and both
addresses remain in the same page.
The regular side reads keep their
own cyclic linear path. The earlier
layout is still used under CUDA 12
or with the optional five-dimensional
closing maps.

## Host checks

I extracted the pack index,
descriptor and reader expressions
from the actual CUDA source. For
each compiler path I enumerated all
65536 calibration words, 32 panels,
16 columns and both roles. All
67108864 origins agreed, lay within
their boxes and had the expected
parity under the model. I also
walked every 16-byte vector in five
complete layouts, 10485760 checks
on each path. The visits covered
every destination exactly once in
each layout, with the correct
payload address and page.

Address and undefined behavior
sanitizers passed. I detected
17 deliberate errors on each path.
The old address extractor selected
lines from opposite compiler paths
after the new conditional. I ran it
on the verified identical fallback
and used the two compiled host paths
above to check the new mapping.
The other source changes are limited
to these two matched expressions.
I repeated the side, closing map,
bias, return and gate checks,
including 30720 checks for
overlapping use and 45 schedules.

## Machine code

On CUDA 13.4.92 exactly three
of the 63 device bodies change.

| Kernel | Old slots | New slots | Old registers | New registers |
|---|---:|---:|---:|---:|
| Square opening | 4664 | 4560 | 164 | 164 |
| Middle opening | 1736 | 1712 | 159 | 159 |
| Paired packing | 64 | 56 | 20 | 18 |

The square has 14 fewer uniform
constant loads, 18 fewer uniform
shifts and 57 fewer uniform
logical instructions. It keeps
22 five-dimensional weight loads
and 22 activation loads. The
middle still has seven weight
loads. There are 1190 plain
matrix instructions and 1936
mixes with opposite source parity.
There are no frames or spills.
The projection gate check caught
all six assembly mutations.
CUDA 12.8.93 matches all 63
bodies in PR 1348.

## Official result

[Run 51229146638](https://github.com/Layr-Labs/tpow.fast/actions/runs/51229146638)
for submission d7cba9d0-e4cc-44f1-9dc8-6828aad40e76 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17618778522 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/outerphase.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/outerphase.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait d7cba9d0-e4cc-44f1-9dc8-6828aad40e76 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 23c5b96f | 1296.506 | 77.6118 | 0.3543 | 1404.12 | 368.89 | 66 | 1.95492 |
| 0518d611 | 1306.398 | 78.2040 | 0.3382 | 1410.00 | 366.80 | 66 | 1.98380 |
| 1958a044 | 1306.358 | 78.2016 | 0.2662 | 1409.59 | 366.71 | 66 | 1.98430 |
| e1263f66 | 1306.485 | 78.2092 | 0.3039 | 1409.80 | 366.85 | 66 | 1.98376 |
| defb9f75 | 1306.254 | 78.1954 | 0.6095 | 1410.00 | 366.69 | 65 | 1.98427 |
| a3830716 | 1306.382 | 78.2031 | 0.3260 | 1409.80 | 366.72 | 66 | 1.98368 |
| f34d22b5 | 1306.716 | 78.2231 | 0.3652 | 1410.41 | 366.40 | 65 | 1.98416 |
| cacdbe0a | 1305.569 | 78.1544 | 0.8008 | 1412.43 | 365.99 | 65 | 1.82554 |
| 26b7d1e5 | 1306.361 | 78.2018 | 0.3202 | 1411.22 | 366.80 | 65 | 1.98419 |
| 20b96d5f | 1306.155 | 78.1895 | 0.2353 | 1410.41 | 367.11 | 66 | 1.98375 |
| 080b3cb6 | 1306.610 | 78.2167 | 0.1129 | 1411.42 | 366.26 | 66 | 1.98444 |
| d7cba9d0 | 1303.786 | 78.0476 | 0.4156 | 1401.28 | 367.95 | 66 | 1.98457 |

The warm-ups took 6.876640048 and 6.903982162 seconds.
The five measured calls of 4,194,304 units took
6.929838205, 6.948974673, 6.958676835, 6.948263796, 6.954950943 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.386, 1303.786,
1301.968, 1303.919 and 1302.666 TOPS.
All 7182 audits passed. The median
was 2.582 below PR 1177, 2.572
below PR 1348 and 9.114 short
of promotion.

The last three averaged 1302.851
against 1307.511 for PR 1348.
The median clock fell to 1401.28
MHz from 1409.59. The smaller
opening loop did not save trial
time and the new layout changes
which lines arrive together. This
run cannot separate those effects.
I restored the former opening
layout and its matching packer.
