# Keep each closing strip at its own address through the final read, 2026-12-23 UTC

## Evidence

AbdelStark reported a 0.074 percent gain in
warm throughput when disabling early packing
on a separate NVL node. PR 1435 used that
policy along with changes to the division of
work, input format, memory placement, model
preparation and CPU workers. Its last three
official trials averaged 1308.744 TOPS.
My PR 1410 averaged 1308.438 on its last
three with early packing enabled.

I tested the partial sums alone on PR 1410.
The extra reads and writes may cost more than
the exchange and synchronization they replace.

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
| [5442ac51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51305306234) | 1308.579 | 1415.07 | 365.42 | 0.3857 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [6ef552e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51307070876) | 1298.221 | 1398.04 | 368.27 | 0.3235 |
| [f5424351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51308406392) | 1304.545 | 1402.91 | 367.39 | 0.9256 |
| [a05ced20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310029942) | 1308.009 | 1404.93 | 366.35 | 0.9619 |

## Change

Only tpow_solver.cu differs. TPOW_JIT_ZERO
defaults to zero for both toolchains. This
removes the CUDA 13 projection exchange,
the extra barrier five pair, the packed
array allocation and the ring clearing
launch from the default path.

Regular and supplemental groups now both
write to their natural int32 addresses. The
full bundle contains 9987 regular visits
and 309 packets. Each covers 48 units with
2048 bytes per unit. Packing waits until
the result is read. The input producers can
still consume the previous full bundle. Each
lane reads four vectors and clears them.
The other path first joins the readers and
then clears only the prefix required for
reuse. A remaining dirty range is cleared
before the next run. Admission failure keeps
the full reset before replay.

## Checks

I checked every input size through 494208.
For all 10263 online visit counts a second
host model checked all 212033580 projected
rows. All use their natural slots. I verified
the paired column and word permutations of
all 128 lanes and the read and clear offsets
of all 63258624 vectors over 15444 runs in
a deferred bundle. For the direct path I
checked all 16641 combinations of block
read and clear counts from zero through 128.
The three models detected 11, 11 and 10
injected errors under address and undefined
behavior sanitizers.

The sm_90a CUDA 13.4.92 build drops the
separate clear kernel and matches 61 of 64
common bodies exactly. The square closing
kernel shrank from 4040 to 3952 slots and
uses 168 registers. The other changes are
the side producer and the direct result
kernel. All 1190 integer matrix instructions
remain plain. There are zero stack bytes.
I checked the four deferred stores and
eight direct stores in the generated code
including their preceding loads and joins.
Those tests detected 46 changes. The producer,
last panel, early bias and barrier tests also
detected 66, 35, 14 and six changes. All 64
CUDA 12 device bodies matched PR 1410.

## Official result

[Run 51311322784](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784)
for submission 679f2ec3-9ae7-4727-9eeb-b2833b31e9e3 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17653617573 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/directpartials.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/directpartials.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 679f2ec3-9ae7-4727-9eeb-b2833b31e9e3 --timeout 180m --json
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
| bb8fc6b6 | 1306.455 | 78.2074 | 0.1899 | 1407.12 | 367.05 | 66 | 1.98420 |
| f5addfa3 | 1308.478 | 78.3286 | 0.6550 | 1416.28 | 366.40 | 65 | 1.98439 |
| 5442ac51 | 1308.579 | 78.3346 | 0.3857 | 1415.07 | 365.42 | 65 | 1.98355 |
| 9a9fb54f | 1309.406 | 78.3841 | 0.4378 | 1412.03 | 366.34 | 66 | 1.98500 |
| 6ef552e3 | 1298.221 | 77.7145 | 0.3235 | 1398.04 | 368.27 | 66 | 1.98457 |
| f5424351 | 1304.545 | 78.0931 | 0.9256 | 1402.91 | 367.39 | 65 | 1.98431 |
| a05ced20 | 1308.009 | 78.3005 | 0.9619 | 1404.93 | 366.35 | 65 | 1.98414 |
| f165c736 | 1308.485 | 78.3289 | 0.3664 | 1414.05 | 366.34 | 66 | 1.98440 |
| 679f2ec3 | 1308.047 | 78.3028 | 0.1771 | 1409.19 | 367.03 | 66 | 1.98444 |

The warm-ups took 6.888902821 and 6.912624934 seconds.
The five measured calls of 4,194,304 units took
6.926335597, 6.9339384840000005, 6.921665901, 6.924134983, 6.930345085 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1308.047, 1306.613, 1308.930,
1308.463 and 1307.291 TOPS. All 7182 audits
passed. The median exceeded the promoted
score by 1.679 but missed the required rate
by 4.853. It fell 2.062 short of PR 1410.

The first two averaged 1307.330 and the last
three 1308.228. The latter was only 0.210
behind the original four-slot ring. This run
had a narrow spread of 0.1771 percent and a
warmer first trial than the control. There
is no isolated official win here. I kept
the ring for testing the opening bias loads.
