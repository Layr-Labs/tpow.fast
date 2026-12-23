# Choose four disjoint runs for three-dimensional opening weights, 2026-12-23 UTC

## Evidence

My PR 1424 used a single line coordinate in a
five-dimensional descriptor. PR 1425 restored
the original descriptor and kept just the
phase word. It gave a median of 1309.829 and
a final-three mean of 1308.784. PR 1410 still
had the stronger median. Both weight trials
used the same set of eight offsets in a two
MiB page. Those offsets let the worker select
the desired cache half for every block using
three upper coordinates.

I tested a different trade. Keep the 4 KiB
blocks but spread them across the 64 MiB
scratch allocation at a single stride. This
loses the guarantee of ideal placement from
the measured bits but removes two dimensions.
The original dense buffers, scheduling and
activation maps are those of PR 1410.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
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

## Choice of pages

Only tpow_solver.cu changes. After the four
dense matrices have been written, the original
64 MiB scratch space is available. I sample the
upper half as well as the lower half at setup.
The measured bits affect the layout only.

The half at offset one MiB has the same cache
parity as the lower half under mask 0x0ab000.
I therefore treat the scratch buffer as 64
one MiB slots. For each spacing from one to
eight slots, I group the slots by their residue
modulo that spacing. Each chain is ordered by
address. A legal run contains eight consecutive
items from one chain. Its value is the number
of votes for its majority phase.

A prefix table with columns zero through four
keeps the best total for each number of runs.
At every item it either skips that item or
appends the run ending there to a solution
ending at least eight items earlier. The
first seven items of each chain may only be
skipped as endpoints. A spacing of one always
has a legal choice. The test stops early only
at the maximum of 32 agreeing votes. Ties
retain the shorter spacing. This takes no
timed trials and selects no arithmetic path.

## Address

Every run takes eight successive weight panels
for both layers. An origin uses 128 byte lines.
Its slot contributes a multiple of 8192 lines.
Panel position in the run occupies bits 10 to
12 and the column occupies bits 6 to 9. The
two roles select opposite values at bit 5.
The choice cancels the parity from the panel
and column bits and includes the majority phase.
So even an inaccurate probe leaves every pair
of roles disjoint. The packing kernel uses
the same line and the in-panel 4 KiB block
number. The square and middle use one tensor
request of shape 128 by 32 by eight. The long
axis is shortened by the reach of seven strides
so that its upper bound stays inside the buffer.

Side pairs retain their dense cyclic reads.
All three model preparation paths pack after
the dense output. If discovery, map setup or
constant transfer fails, the online path remains
disabled. The old map is retained for CUDA 12.

## Checks

I ran both eight-input host suites. I extracted
the placement routine, tensor dimensions, issuer
and packing address. An independent reverse
interval solver checked the optimum and the
tie rule for 65608 sampled and structured bit
patterns. I checked 67182592 box origins and
537460736 block positions. Eight complete
layouts covered 16777216 vectors of 16 bytes.
The test checked uniqueness, bounds and agreement
with every descriptor axis. There were 1858898
agreeing votes out of 2099456, or 88.54 percent
in the synthetic set. That is not a measurement
of device locality. The address and undefined
behavior sanitizer runs detected 20 injected
faults in each of two builds.

CUDA 13.4.92 matched 62 of 65 bodies to PR 1410.
The opening square fell from 4744 to 4416 slots
at 165 registers and the middle from 1768 to
1752 at 159. The packing kernel fell from 64
to 48 at 14 registers instead of 20. The 22 and
seven weight requests changed from five to three
dimensions. The square still has 22 activation
loads. Both variants have 1190 plain matrix
instructions and no spills or frame. Storing
the column contribution separately in the other
build shortened the middle to 1712 slots. I
used the version with just the panel table.
The producer, last packet, ring and gate checks
detected 66, 35, 16 and six changes. All 64
CUDA 12.8.93 bodies still match the control.

## Official result

[Run 51300796338](https://github.com/Layr-Labs/tpow.fast/actions/runs/51300796338)
for submission 9e45759c-2e63-4c6e-98e4-85d15c901ca1 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17649291184 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/weightspan.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/weightspan.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9e45759c-2e63-4c6e-98e4-85d15c901ca1 --timeout 180m --json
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
| 2c94480a | 1305.010 | 78.1209 | 0.5477 | 1406.92 | 367.15 | 65 | 1.98396 |
| fcb3dbf3 | 1307.885 | 78.2930 | 0.1790 | 1411.82 | 366.79 | 66 | 1.98396 |
| da9ab2f2 | 1309.282 | 78.3766 | 0.9722 | 1410.62 | 366.41 | 65 | 1.98498 |
| 169a062c | 1309.829 | 78.4094 | 0.4475 | 1419.73 | 365.82 | 65 | 1.98403 |
| cb1f3264 | 1308.397 | 78.3236 | 0.8074 | 1422.97 | 362.19 | 63 | 1.98474 |
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 51125aed | 1308.804 | 78.3480 | 0.3368 | 1415.68 | 366.13 | 65 | 1.98368 |
| 5acd1b5c | 1308.020 | 78.3011 | 0.5805 | 1417.09 | 366.18 | 65 | 1.98491 |
| 94ca208e | 1305.139 | 78.1287 | 0.8527 | 1407.57 | 366.99 | 65 | 1.98509 |
| 9e45759c | 1308.449 | 78.3268 | 0.9046 | 1411.42 | 366.23 | 65 | 1.98487 |

The warm-ups took 6.853202348 and 6.875618178 seconds.
The five measured calls of 4,194,304 units took
6.897486114, 6.912284737, 6.934784549, 6.960206591, 6.924212749 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.519, 1310.706, 1306.454,
1301.682 and 1308.449 TOPS. All 7182 audits
passed. One trial reached the required rate.
The official median was 2.081 above the promoted
score, 4.451 below the threshold and 1.660 below
my PR 1410.

The first two averaged 1312.112 and the last
three 1305.528. The fourth trial pulled the
latter down. We cannot infer the selected
spacing or actual locality from this timing
archive. I retained the placement logic as
a control to change just the inner dimensions.
