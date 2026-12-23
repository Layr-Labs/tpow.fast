# Let one producer publish four consecutive input steps, 2026-12-23 UTC

## Evidence

My control is PR 1410. Its median of 1310.109
TOPS is 2.791 below promotion. The last three
averaged 1308.438. Giving each producer its
own return on PR 1416 averaged 1308.585 over
the last three but lowered the median by 1.075.
I kept the independent returns and changed which
steps use the same physical space. I reverted
the two-page handles of PR 1417 and the longer
middle bias arrays of PR 1418.

PR 1398 published four groups from two writers
each. PR 1410 let each writer publish half of
one group independently. PR 1413 kept those
publications and did more sweeps. Here I stayed
at four sweeps and chose a different grouping.
The potential gain is fewer releases and fewer
polls on the critical input path. The cost is
that the first ready group needs two sweeps
instead of one.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |
| [ed6c6e5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234) | 1307.880 | 1413.45 | 366.18 | 0.6199 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [25ecc36c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749) | 1306.600 | 1411.22 | 366.93 | 0.5936 |
| [9f6a77b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51277525573) | 1307.399 | 1408.58 | 366.23 | 1.2995 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [34dc9203](https://github.com/Layr-Labs/tpow.fast/actions/runs/51279598165) | 1257.651 | 1451.44 | 353.60 | 0.5582 |
| [59ce2bed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51280204769) | 1306.880 | 1412.84 | 366.39 | 0.1538 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |
| [3578f041](https://github.com/Layr-Labs/tpow.fast/actions/runs/51285195497) | 1306.575 | 1406.15 | 366.70 | 0.8558 |

## Order and reuse

In the CUDA 13 opening, each column now owns
four adjacent 256-channel panels of a half.
For local panel p the assigned panel is
8 times floor(p/4) plus 4 times the column
plus p modulo 4. Weights and biases use that
same mapping. The first and second sweeps of
a half each cover two panels of all three
128-row tiles. On the last row of the second
sweep all 256 output threads join. Thread
zero publishes the four panels with one GPU
release. This cuts the publication words and
the number of groups to acquire in half.
Each counter array has 82368 words.

On odd turns the weight sweep order reverses.
The column that supplies the first quarter
also swaps. Its destination is the physical
first quarter. The two 128-channel halves of
a panel stay together. For a three-row group
with index f, the publication word is

    2 * (4 * turn + 2 * (sweep / 2) + (column ^ (turn & 1))) + f

The reader uses the existing reversed matrix
order and toggles bits two through four of
the 128-channel panel number on odd turns.
That maps it back to physical step order.
After steps 2, 6, 10 and 14 the issuing warp
can acquire the next quarter if one exists.
The elected lane in warp one returns the old
quarter after the required receipt for the
next step. Each return word collects 32
reader credits. At steps 2, 6 and 10 this
requires the stage-one wait. Step 14 already
has the final receipt. At the start of the
next use, the writer can issue its first
product before the reuse join as on PR 1397.
There is no change to the allocation size,
the number of source tiles, the initial
publication acquire or the closing schedule.

## Checks

I checked the extracted writer and reader
expressions for 18 lengths including both
turn orientations and 10295 and 10296 visits.
The model checked 10893312 reads and 20054016
vector positions. It caught 22 changes. Its
first version predicted the within-half order
of the CUDA 12 path incorrectly on odd turns.
I fixed that prediction and reran both paths.
The separate credit check covered 300220416
cases, 2635712 next-group polls, 2635776
returns and 658944 Y1 arrivals. It caught
28 changes. Both tests used address and
undefined behavior sanitizers.

The event model checked 12 lengths. At full
length it covered 5271552 writer and reader
pairings, 528308352 events and 904439816
ordering edges. There were no missing returns
or circular waits. All 25 injected errors at
264 visits were detected. I also ran those
tests with a two-sweep arrangement in which
one sender finishes all four panels of a row
before moving on to the next row.

I matched 56 of 65 CUDA 13.4.92 device bodies
to PR 1410. In seven more the only decoded
instruction changes relocate the admission
flag to account for the shorter arrays. The
square opening went from 4744 to 4776 slots
with 165 registers. The producer stayed at
8248 slots and rose from 166 registers to
168. There are 1190 plain matrix instructions,
no spills and no frame. I checked the native
branch predicates, addresses, waits, stores,
barriers, publication and retry loops. Changes
to 83 producer and 118 reader instructions
were detected. The retained transfer, ring
and release checks caught 35, 16 and six
changes. All 64 CUDA 12.8.93 bodies matched
PR 1410, including its 80 byte opening frame.

## Official result

[Run 51286672728](https://github.com/Layr-Labs/tpow.fast/actions/runs/51286672728)
for submission b1fa8c4e-e380-4f42-8f5e-bc2c75191318 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17642597190 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/foursteps.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/foursteps.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b1fa8c4e-e380-4f42-8f5e-bc2c75191318 --timeout 180m --json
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
| 649bbf08 | 1307.373 | 78.2624 | 0.5316 | 1416.49 | 365.57 | 65 | 1.98372 |
| ed6c6e5f | 1307.880 | 78.2927 | 0.6199 | 1413.45 | 366.18 | 65 | 1.98386 |
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 25ecc36c | 1306.600 | 78.2161 | 0.5936 | 1411.22 | 366.93 | 65 | 1.98429 |
| 9f6a77b4 | 1307.399 | 78.2639 | 1.2995 | 1408.58 | 366.23 | 65 | 1.98463 |
| 15980075 | 1309.254 | 78.3750 | 0.5364 | 1414.86 | 365.98 | 65 | 1.98488 |
| 59ce2bed | 1306.880 | 78.2329 | 0.1538 | 1412.84 | 366.39 | 66 | 1.98427 |
| e5e7421e | 1309.034 | 78.3618 | 0.4286 | 1411.82 | 366.37 | 66 | 1.98445 |
| 60ad55e1 | 1309.693 | 78.4013 | 0.9306 | 1414.05 | 362.03 | 64 | 1.98473 |
| 3578f041 | 1306.575 | 78.2146 | 0.8558 | 1406.15 | 366.70 | 65 | 1.98411 |
| b1fa8c4e | 1307.577 | 78.2746 | 0.8254 | 1414.05 | 366.22 | 65 | 1.98390 |

The warm-ups took 6.855070737 and 6.874553261 seconds.
The five measured calls of 4,194,304 units took
6.903881949, 6.927185403, 6.935830703, 6.961135676, 6.928826177 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1312.302, 1307.887, 1306.257,
1301.508 and 1307.577 TOPS. All 7182 audits
passed. The median was 1.209 TOPS above the
promoted score, 5.323 below the required rate
and 2.532 below PR 1410.

The sampled median clock was within 0.06 MHz
of PR 1410. The final three averaged 1305.114,
3.324 lower. Cutting the signals in half also
delays the first usable quarter. The timings
do not identify the individual costs. I kept
the shorter two-step groups for the test with
one additional bank of inputs.
