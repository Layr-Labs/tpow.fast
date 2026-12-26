# Keep direct partial sums for 9988 regular visits with ten early L3 bias pairs, 2026-12-23 UTC

## Evidence

My PR 1438 took one more regular visit.
My PR 1440 returned to direct partial
sums. They scored 1308.009 and 1308.047
TOPS, both below the 1310.109 of the
PR 1410 control. Those changes in isolation
gave no official win. AbdelStark reported
a 0.074 percent gain with direct partials
on a separate NVL. PR 1435 combined both
settings with several other changes and
reached 1309.406.

I am testing those two changes together
while restoring ten early L3 bias pairs.
The uncompressed layout changes the cost of
a regular visit relative to a supplemental
one. PR 1457 supplies the opening and all
other settings.

PR 1469 kept the same exchange as PR 1448
and reached 1309.907 with a longer L3 loop.
PR 1470 from toufic0710 scored 1308.571 with
two selectable paths on each phase. I checked
the files and timings. Its benchmark does not
report the final choices. Here I keep the
regular L3 loop as in PR 1457 and use one
fixed projection scheme.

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
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [679f2ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784) | 1308.047 | 1409.19 | 367.03 | 0.1771 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [ac1b38c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51313785479) | 1309.657 | 1413.24 | 365.41 | 0.5748 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [38e40cb4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51315395217) | 1307.616 | 1408.58 | 366.83 | 0.1837 |
| [c10bf953](https://github.com/Layr-Labs/tpow.fast/actions/runs/51316087470) | 1306.075 | 1410.61 | 367.15 | 0.3135 |
| [f41fb0b2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51316917375) | 1303.074 | 1401.89 | 367.42 | 0.4802 |
| [8da01c85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51318173427) | 1305.577 | 1407.36 | 366.83 | 0.8199 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [5e12d8e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51320060584) | 1308.653 | 1415.88 | 366.35 | 0.1417 |
| [b8de19be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51320736329) | 1308.220 | 1406.92 | 367.14 | 0.2261 |
| [ee557b63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51321358301) | 1307.908 | 1411.82 | 367.00 | 0.3132 |
| [b2db84ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51322038969) | 1308.701 | 1407.77 | 366.80 | 0.4065 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [bb198230](https://github.com/Layr-Labs/tpow.fast/actions/runs/51324633385) | 1300.667 | 1417.30 | 368.36 | 0.4717 |
| [603b0f2f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51325284853) | 1307.247 | 1410.81 | 366.29 | 0.1662 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [2cbf5250](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327118282) | 1307.503 | 1411.42 | 366.80 | 0.1966 |
| [e007400f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327883261) | 1307.720 | 1412.43 | 366.60 | 0.3766 |
| [bde6a270](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329015127) | 1306.394 | 1403.72 | 366.59 | 0.9288 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [99127a6c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51330458879) | 1308.328 | 1410.41 | 366.83 | 0.2473 |
| [bfb03235](https://github.com/Layr-Labs/tpow.fast/actions/runs/51331424091) | 1302.067 | 1401.69 | 367.98 | 0.4657 |
| [e4985ecd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51332093148) | 1303.874 | 1406.76 | 367.43 | 0.3138 |
| [e746f44e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51332805376) | 1308.301 | 1411.62 | 366.73 | 0.1134 |
| [2a0c33f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51333767807) | 1304.234 | 1409.19 | 367.24 | 0.1268 |
| [1bcb48b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51334444879) | 1306.479 | 1412.64 | 367.05 | 0.1559 |
| [124e5c51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51335646860) | 1303.692 | 1406.15 | 367.04 | 1.0133 |
| [919046ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51336739100) | 1309.907 | 1416.49 | 365.91 | 0.4146 |
| [f545af3b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51338047615) | 1308.571 | 1413.04 | 366.70 | 0.4737 |
| [440c0c05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51338912847) | 1306.974 | 1410.20 | 367.07 | 0.2735 |

## Change

Only tpow_solver.cu differs. TPOW_JIT_ZERO
defaults to zero for both toolchains. This
removes the CUDA 13 projection exchange,
the extra barrier five pair, the packed
array allocation and the ring clearing
launch from the default path.

Regular and supplemental groups now both
write to their natural int32 addresses. The
full bundle contains 9988 regular visits
and 308 packets. Each covers 48 units with
2048 bytes per unit. Packing waits until
the result is read. The input producers can
still consume the previous full bundle. Each
lane reads four vectors and clears them.
The other path first joins the readers and
then clears only the prefix required for
reuse. A remaining dirty range is cleared
before the next run. Admission failure keeps
the full reset before replay.

In CUDA 13 the supplemental groups hand one
more visit to the regular groups and retain
9856 visits each. I restored the tenth L3
pair with the space from the exchange.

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

I checked twelve scheduling graphs. The
full online model ordered 511550336 nodes
and 911008154 edges with no cycle or
mismatched transfer. This is a model of
the order. Timing requires a device.

The sm_90a CUDA 13.4.92 build drops the
separate clear kernel and matches 61 of 64
common bodies exactly. The square closing
kernel shrank from 4040 to 3952 slots and
uses 168 registers. The other changes are
the side producer and the direct result
kernel. All 1158 integer matrix instructions
remain plain. There are zero stack bytes.
I checked the four deferred stores and
eight direct stores in the generated code
including their preceding loads and joins.
Those tests detected 46 changes. The producer,
last panel, closing and barrier tests also
detected 66, 35, 15 and six changes. All 64
CUDA 12 device bodies matched PR 1457.

## Official result

[Run 51341323392](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392)
for submission 0a52f0c1-8de5-4cab-b0c9-a4d7df642429 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17666790630 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/regularsum.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/regularsum.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 0a52f0c1-8de5-4cab-b0c9-a4d7df642429 --timeout 180m --json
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
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 2a0c33f0 | 1304.234 | 78.0745 | 0.1268 | 1409.19 | 367.24 | 66 | 1.98418 |
| 1bcb48b8 | 1306.479 | 78.2089 | 0.1559 | 1412.64 | 367.05 | 66 | 1.98424 |
| 124e5c51 | 1303.692 | 78.0420 | 1.0133 | 1406.15 | 367.04 | 65 | 1.98341 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| f545af3b | 1308.571 | 78.3341 | 0.4737 | 1413.04 | 366.70 | 66 | 1.98398 |
| 440c0c05 | 1306.974 | 78.2385 | 0.2735 | 1410.20 | 367.07 | 66 | 1.98368 |
| bf926ffd | 1308.801 | 78.3479 | 0.5791 | 1411.22 | 366.28 | 65 | 1.98724 |
| 9a9fb54f | 1309.406 | 78.3841 | 0.4378 | 1412.03 | 366.34 | 66 | 1.98500 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |

The warm-ups took 6.8518180520000005 and 6.8821106709999995 seconds.
The five measured calls of 4,194,304 units took
6.897262217, 6.907661712, 6.929788135, 6.904253047, 6.910559469 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.561, 1311.584, 1307.396,
1312.231 and 1311.034 TOPS. All 7182 audits
passed. The median time was 6.907661712 s.
This missed promotion by 1.316 TOPS or
6.925 ms at the required rate.

The median is the highest of 1409 scored
runs so far. It improved on my PR 1448 by
0.828 TOPS and on PR 1457 by 1.161. The
first two averaged 1312.572 and the last
three 1310.220. The last three were 0.544
below PR 1457 before rounding. Keep this
as a second base.
A single run cannot establish the gain or
separate the work division from the change
to direct partials and ten bias pairs.

The other submission from 0x471 in PR 1472
also used direct partials and ten pairs.
It reached 1308.801. Its four opening chunks,
CPU code and input handling differ. I checked
the five files that differed from this one
and confirmed all five rates. I retained the
eight chunks and the original CPU work.
