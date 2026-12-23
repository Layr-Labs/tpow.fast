# Pair consecutive output planes in a single two MiB page, 2026-12-23 UTC

## Evidence

My fastest median is still the adjacent input
worker of PR 1410. Returning to the original
weight geometry in PR 1425 improved the last
three trials over PR 1424 by 2.138 TOPS. I
kept PR 1410 as the control for this change
so there is no difference in weight addressing
when comparing against PR 1417.

PR 1417 grouped two pages per handle and scored
1309.693. It averaged 1313.911 in its first
two trials and 1306.254 in the last three.
Four MiB spacing still means that the six
planes of one panel are in six different pages.
PR 1317 showed that one MiB spacing was
feasible, on a much earlier worker with 56
grids, another phase selector and a later
address calculation. I tested it here with
39 grids, preparation before the wait and a
per-pair decision as in PR 1380 by 0xChqrles.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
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

## Change

Only tpow_solver.cu changes from PR 1410.
The opening writes the hidden state for the
next pair of layers. Each strip has 32 panels
in each of four row partitions. Each panel
has six 4 KiB planes. One of two slots in each
8 KiB interval is chosen by the phase rule.
The low 20 bits fit in a one MiB half page.
Bit 20 does not participate in mask 0x0ab000.

I removed strip parity from bit 20 for a run
of one page. Instead the strip begins at its
own multiple of six MiB and the six planes
start at successive one MiB offsets. Thus a
pair of strips occupies exactly six pages and
a three-plane tensor read crosses one page
boundary at most. Both the early and late
addresses use the new layout. Each writing
group retains its middle pointer and emits the
two halves at opposite offsets. The tensor
stride is now independent of the allocation
handle size.

For 10296 strips the worker uses 30888 handles
of two MiB each, totaling 64776830976 bytes.
There is no partial group. A handle now has
one measured bit. Within either value at most
five handles can remain after making full groups.
The sum of both remainders is a multiple of six.
That leaves at most one mixed group, so at most
three of the sampled pages can disagree with the
vote. This bound is for the first probe. I kept
the independent second check, the 90 percent
minimum agreement, the 12 second setup guard
and the ordinary buffer fallback. Driver time
is a risk when mapping so many handles.

## Checks

I ran both eight-input host suites. The layout
test checked 15814656 plane positions across
both phases. It counted 1518206976 tensor lines
and 4048551936 vector stores by factoring the
address. The largest end address was the byte
size of the allocation. The independent layer
walk checked 26592704 writes, closing inputs
and projections apiece, 850966528 panel reads
and 494208 partial and final results each.
The layout and walk tests ran with address and
undefined behavior sanitizers and detected
nine and ten injected errors respectively.

The allocation mock used the full 30888 handles.
All 128 unmodified patterns reached the second
mapping. Two deliberately inconsistent samples
fell back. I checked the error paths during
allocation, mapping, access setup and cleanup
including partial maps and the time and space
guards. The mock checked 369910 adverse cases,
370038 cases in all.

On CUDA 13.4.92, 59 of 65 bodies matched PR
1410 byte for byte. The opening square, middle
and producer fell from 4744 to 4728, 1768 to
1760 and 8248 to 8240 instruction slots at
165, 159 and 166 registers. The closing square,
middle and side fell from 4040 to 3992, 2224
to 2184 and 5488 to 5408 at 167, 155 and 163
registers. There are 1190 plain matrix operations
and no spills or frame. The producer, last panel,
ring and gate checks detected 66, 35, 16 and six
native changes. On CUDA 12.8.93, 58 of 64 bodies
matched PR 1410. The existing 80 bytes of frame
remain in the opening square.

## Official result

[Run 51295841884](https://github.com/Layr-Labs/tpow.fast/actions/runs/51295841884)
for submission cb1f3264-f269-490d-aa82-60ae5f808442 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17647315815 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/neighborplanes.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/neighborplanes.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait cb1f3264-f269-490d-aa82-60ae5f808442 --timeout 180m --json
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
| e5e7421e | 1309.034 | 78.3618 | 0.4286 | 1411.82 | 366.37 | 66 | 1.98445 |
| 60ad55e1 | 1309.693 | 78.4013 | 0.9306 | 1414.05 | 362.03 | 64 | 1.98473 |
| 3578f041 | 1306.575 | 78.2146 | 0.8558 | 1406.15 | 366.70 | 65 | 1.98411 |
| b1fa8c4e | 1307.577 | 78.2746 | 0.8254 | 1414.05 | 366.22 | 65 | 1.98390 |
| efaf30fc | 1307.419 | 78.2651 | 0.5685 | 1411.01 | 367.11 | 65 | 1.98349 |
| f76e8118 | 1305.433 | 78.1463 | 0.3823 | 1409.19 | 367.31 | 66 | 1.98419 |
| 2c94480a | 1305.010 | 78.1209 | 0.5477 | 1406.92 | 367.15 | 65 | 1.98396 |
| fcb3dbf3 | 1307.885 | 78.2930 | 0.1790 | 1411.82 | 366.79 | 66 | 1.98396 |
| da9ab2f2 | 1309.282 | 78.3766 | 0.9722 | 1410.62 | 366.41 | 65 | 1.98498 |
| 169a062c | 1309.829 | 78.4094 | 0.4475 | 1419.73 | 365.82 | 65 | 1.98403 |
| cb1f3264 | 1308.397 | 78.3236 | 0.8074 | 1422.97 | 362.19 | 63 | 1.98474 |

The warm-ups took 6.846387182 and 6.872131372 seconds.
The five measured calls of 4,194,304 units took
6.887561889, 6.909236132, 6.930512526, 6.9433254380000005, 6.924487849 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1315.411, 1311.285, 1307.259,
1304.847 and 1308.397 TOPS with zero failures
in 7182 audits. The median led the promoted
score by 2.029 and missed promotion by 4.503.

The first two averaged 1313.348 and the last
three 1306.834. The median fell 1.296 below
PR 1417 and 1.712 below PR 1410, despite a
clock 8.86 MHz above PR 1410. Setup took
6.546 to 6.723 seconds across the seven
trials. The rates do not tell us the actual
page hit rate or address translation cost.
I kept the large handles for the next trial.
