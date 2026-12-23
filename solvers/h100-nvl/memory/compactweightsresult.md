# Fit a full opening panel pair in one page with four dimensions, 2026-12-23 UTC

## Evidence

My PR 1433 kept each eight-block request in
a single two MiB page and put eight columns
of each layer on that page. It used 64 MiB
more scratch than PR 1410. Its first two
trials averaged 1310.916 and its final three
1307.507. The median was 1308.478 TOPS, only
0.029 more than PR 1430.

I looked for a denser placement that preserves
the requested phase of every block and keeps
a short address calculation. I found a layout
with two shorter strides in place of the long
one. It fits the complete opening pair in the
original scratch allocation and saves one
coordinate compared with PR 1410.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [25ecc36c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749) | 1306.600 | 1411.22 | 366.93 | 0.5936 |
| [9f6a77b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51277525573) | 1307.399 | 1408.58 | 366.23 | 1.2995 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [34dc9203](https://github.com/Layr-Labs/tpow.fast/actions/runs/51279598165) | 1257.651 | 1451.44 | 353.60 | 0.5582 |
| [59ce2bed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51280204769) | 1306.880 | 1412.84 | 366.39 | 0.1538 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |
| [3578f041](https://github.com/Layr-Labs/tpow.fast/actions/runs/51285195497) | 1306.575 | 1406.15 | 366.70 | 0.8558 |
| [b1fa8c4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51286672728) | 1307.577 | 1414.05 | 366.22 | 0.8254 |
| [efaf30fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51288155480) | 1307.419 | 1411.01 | 367.11 | 0.5685 |
| [2c94480a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51290382539) | 1305.010 | 1406.92 | 367.15 | 0.5477 |
| [da9ab2f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51292758861) | 1309.282 | 1410.62 | 366.41 | 0.9722 |
| [169a062c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51294007561) | 1309.829 | 1419.73 | 365.82 | 0.4475 |
| [cb1f3264](https://github.com/Layr-Labs/tpow.fast/actions/runs/51295841884) | 1308.397 | 1422.97 | 362.19 | 0.8074 |
| [51125aed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51297210419) | 1308.804 | 1415.68 | 366.13 | 0.3368 |
| [5acd1b5c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51298261392) | 1308.020 | 1417.09 | 366.18 | 0.5805 |
| [94ca208e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51299495775) | 1305.139 | 1407.57 | 366.99 | 0.8527 |
| [9e45759c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51300796338) | 1308.449 | 1411.42 | 366.23 | 0.9046 |
| [ed833809](https://github.com/Layr-Labs/tpow.fast/actions/runs/51301861297) | 1307.035 | 1409.80 | 366.97 | 0.2748 |
| [bb8fc6b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51302586246) | 1306.455 | 1407.12 | 367.05 | 0.1899 |
| [f5addfa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51304084855) | 1308.478 | 1416.28 | 366.40 | 0.6550 |

## Change

Only tpow_solver.cu differs from PR 1410.
The opening places both layers and all sixteen
columns of a panel in one two MiB page. It uses
the original 64 MiB of temporary storage and
the existing page probe over each half. All
three model preparation paths pack after the
dense weights are available. Probe launch or
map failure leaves the online path disabled.
Side streams continue to use the dense weights.

Divide the page into eight groups of 64 blocks
of 4 KiB. Columns 2g and 2g plus one live in
group g. Their starting indices are two and
four. For a transfer the eight offsets from
its start are 0, 3, 6, 9, 16, 19, 22 and 25.
The first column thus reads 2, 5, 8, 11, 18,
21, 24 and 27. The second reads 4, 7, 10, 13,
20, 23, 26 and 29. These two sets have opposite
parity under mask 0xab and neither crosses
the boundary at 32.

Adding 32 reverses parity. I use that choice
to place the two layers in opposite halves
of the group. The first layer cancels the
parity of its starting index and uses the
page vote, while the second gets the other
location. The two sets stay disjoint even if
the vote is wrong. The constant table holds
the origin and 32 selector bits per column
and role. One bit is read for each panel.

The tensor map has inner shape 128 by 32.
The last two axes give four blocks at 12 KiB
spacing and two groups at 64 KiB spacing. The
second dimension ends 25 blocks early. The
packing kernel uses the same offsets in 4 KiB
units. The read and write orders of the shared
matrix operands remain unchanged.

## Checks

Both eight-input host suites passed. I tested
the actual page selector, descriptor, issuer
and packing function with 65608 phase inputs.
This covered 67182592 box origins and 537460736
blocks. Each block had the right page and
modeled parity. No two overlapped. All were
inside the allocation. Eight full layouts also
checked 16777216 individual vectors of 16 bytes.
The suite detected 20 injected faults under
address and undefined behavior sanitizers.
The model does not measure live cache hits.

CUDA 13.4.92 matched 62 of 65 bodies to PR 1410.
The square went from 4744 to 4464 slots at 165
registers and the middle from 1768 to 1728 at
159. The packing kernel went from 64 at 20 to
48 at 17. The 22 and seven weight requests
changed from five to four dimensions. The
square still has 22 activation requests. The
1190 plain matrix instructions remain with
no spills or frame. The producer, last packet,
ring and gate checks detected 66, 35, 16 and
six native changes. On CUDA 12.8.93 all 64
bodies match PR 1410 with its 80 byte frame.

## Official result

[Run 51305306234](https://github.com/Layr-Labs/tpow.fast/actions/runs/51305306234)
for submission 5442ac51-5157-459e-926b-12631484087f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17650247696 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/compactweights.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/compactweights.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 5442ac51-5157-459e-926b-12631484087f --timeout 180m --json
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
| 169a062c | 1309.829 | 78.4094 | 0.4475 | 1419.73 | 365.82 | 65 | 1.98403 |
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 51125aed | 1308.804 | 78.3480 | 0.3368 | 1415.68 | 366.13 | 65 | 1.98368 |
| 5acd1b5c | 1308.020 | 78.3011 | 0.5805 | 1417.09 | 366.18 | 65 | 1.98491 |
| 94ca208e | 1305.139 | 78.1287 | 0.8527 | 1407.57 | 366.99 | 65 | 1.98509 |
| 9e45759c | 1308.449 | 78.3268 | 0.9046 | 1411.42 | 366.23 | 65 | 1.98487 |
| ed833809 | 1307.035 | 78.2421 | 0.2748 | 1409.80 | 366.97 | 66 | 1.98478 |
| bb8fc6b6 | 1306.455 | 78.2074 | 0.1899 | 1407.12 | 367.05 | 66 | 1.98420 |
| f5addfa3 | 1308.478 | 78.3286 | 0.6550 | 1416.28 | 366.40 | 65 | 1.98439 |
| 5442ac51 | 1308.579 | 78.3346 | 0.3857 | 1415.07 | 365.42 | 65 | 1.98355 |

The warm-ups took 6.854682709 and 6.876036491 seconds.
The five measured calls of 4,194,304 units took
6.901751691, 6.924817478, 6.919899357, 6.923523845, 6.928389222 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1312.707, 1308.334, 1309.264,
1308.579 and 1307.660 TOPS. All 7182 audits
passed. Even the fastest trial was short of
the required rate. The median was 2.211 above
the promoted result, 4.321 below the threshold
and 1.530 below PR 1410.

The first two averaged 1310.520 and the last
three 1308.501. This improves the last-three
mean of PR 1433 by 0.994 but its median by
only 0.101. The smaller allocation and the
ability to request a half box by shortening
the fourth axis make it a useful candidate
for testing the closing layers.
