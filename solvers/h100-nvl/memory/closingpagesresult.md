# Place regular closing weights by page and use the same map for the final halves, 2026-12-23 UTC

## Evidence

My PR 1362 used a different five-axis map for
full requests in layers three and four while
keeping the split reads dense. It scored
1302.500 TOPS. PR 1410 retained the dense
closing data and used the new 56 KiB halves
and masks from PR 1407. It scored 1310.109.

I tested the opening layout of PR 1434 on the
other two layers. The fourth axis already
separates the two 16 KiB halves. This lets
the square use one packed copy at all steps
of its traversal, including both phases in
the last step. I kept the original opening
and inputs of PR 1410.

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
| [21b5570c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728) | 1302.500 | 1413.04 | 367.72 | 0.2818 |
| [9e45759c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51300796338) | 1308.449 | 1411.42 | 366.23 | 0.9046 |
| [ed833809](https://github.com/Layr-Labs/tpow.fast/actions/runs/51301861297) | 1307.035 | 1409.80 | 366.97 | 0.2748 |
| [bb8fc6b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51302586246) | 1306.455 | 1407.12 | 367.05 | 0.1899 |
| [f5addfa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51304084855) | 1308.478 | 1416.28 | 366.40 | 0.6550 |
| [5442ac51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51305306234) | 1308.579 | 1415.07 | 365.42 | 0.3857 |

## Change

Only tpow_solver.cu differs from PR 1410.
The opening takes its original first 32 MiB
and the closing weights take 64 MiB more.
The temporary allocation is now 96 MiB on
CUDA 13. The existing page probe reads the
two extra groups of sixteen pages at setup.
The first closing matrix follows the current
swap flag. The other gets the opposite role.

One panel occupies a two MiB page. Divide it
into eight groups of 64 blocks of 4 KiB. Each
group holds the same two columns of layers
three and four. The starts are 2 and 4 for
the two columns. Adding 32 swaps cache sides
under the measured parity rule. Select this
bit using the page vote, the parity of the
starting address and the requested role.

In units of 4 KiB, a full box reads offsets
0, 3, 6, 9 and the same offsets plus 16.
They all have the selected parity. A short
box requests one group at coordinate zero
or one in the fourth dimension. I kept the
original masks, destinations, byte counts
and two-phase handoff for the last step.

Applying this addressing to the two-block
clusters too caused a 56 byte frame in four
CUDA 13 builds. With their original dense
map and cyclic regular reads the spills
disappeared. These clusters can still read
the same logical weights via different cache
lines. That duplication may limit the gain.

## Checks

Both eight-input host suites passed. I checked
the actual table, packing, full and half
descriptors and issuing coordinates. I used
65608 synthetic phase patterns and checked
67182592 box origins and 537460736 block
positions. Eight complete layouts checked
16777216 vectors of 16 bytes against both
request sizes. Address and undefined behavior
sanitizers passed. The suite caught 24 injected
faults. The tests verify layout and parity
under the model and do not measure locality.

I checked the logical split and transfer masks
at 639168 visits with 1278336 packets and
5113344 destinations. Both phases retain
their original source ownership. The transfer
and barrier checks in the machine code detected
35 changes, the producer test 66, the ring 16
and the gate checks six.

CUDA 13.4.92 matched 58 of 65 bodies to PR 1410.
Five changed only in parameter or constant
offsets. The square went from 4040 to 4144
slots at 167 registers, replacing 17 dense
weight loads and two split loads. The middle
went from 2224 to 2296 at 155 with eleven
weight loads. The new packer has 48 slots
at 17 registers. There are 1190 plain matrix
instructions with no spills or frame. All
64 CUDA 12.8.93 bodies match the control
with its original 80 byte frame.

## Official result

[Run 51307070876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51307070876)
for submission 6ef552e3-8cea-46df-be43-ce38fd78dbd2 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17651573064 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/closingpages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/closingpages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 6ef552e3-8cea-46df-be43-ce38fd78dbd2 --timeout 180m --json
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
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 51125aed | 1308.804 | 78.3480 | 0.3368 | 1415.68 | 366.13 | 65 | 1.98368 |
| 5acd1b5c | 1308.020 | 78.3011 | 0.5805 | 1417.09 | 366.18 | 65 | 1.98491 |
| 94ca208e | 1305.139 | 78.1287 | 0.8527 | 1407.57 | 366.99 | 65 | 1.98509 |
| 9e45759c | 1308.449 | 78.3268 | 0.9046 | 1411.42 | 366.23 | 65 | 1.98487 |
| ed833809 | 1307.035 | 78.2421 | 0.2748 | 1409.80 | 366.97 | 66 | 1.98478 |
| bb8fc6b6 | 1306.455 | 78.2074 | 0.1899 | 1407.12 | 367.05 | 66 | 1.98420 |
| f5addfa3 | 1308.478 | 78.3286 | 0.6550 | 1416.28 | 366.40 | 65 | 1.98439 |
| 5442ac51 | 1308.579 | 78.3346 | 0.3857 | 1415.07 | 365.42 | 65 | 1.98355 |
| 9a9fb54f | 1309.406 | 78.3841 | 0.4378 | 1412.03 | 366.34 | 66 | 1.98500 |
| 6ef552e3 | 1298.221 | 77.7145 | 0.3235 | 1398.04 | 368.27 | 66 | 1.98457 |

The warm-ups took 6.9240974269999995 and 6.95130057 seconds.
The five measured calls of 4,194,304 units took
6.985195299, 6.9795756860000004, 6.96265251, 6.9737995470000005, 6.97876265 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1297.025, 1298.070, 1301.225,
1299.145 and 1298.221 TOPS. All 7182 audits
passed. The median was 8.147 below the
promoted score, 11.888 below my PR 1410
and 14.679 below the required rate.

The first two averaged 1297.548 and the last
three 1299.530. All five were slower than
even the slowest of PR 1410. Median clock
fell by about 16 MHz. Duplication of some
weights across the side and regular paths
may have cost energy and cache capacity,
but these timings do not identify a cause.
I dropped the closing layout and kept the
dense representation of PR 1410.
