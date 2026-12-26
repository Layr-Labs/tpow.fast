# Group two pages per handle for the L2 output, 2026-12-23 UTC

## Evidence

PR 1410 scored 1310.109 TOPS. Its last three
trials averaged 1308.438. PR 1416 returned two
parts of the same input half independently for
1309.034 overall and 1308.585 over the last
three. I retained the original return schedule
of PR 1410 here. PR 1414 by toufic0710 lost
throughput after moving one producer to separate
work, so I kept the four producers.

I went back to the cycle measurements in the notes
of 0xChqrles on PR 1380. The closing worker can
prepare the address before a wait. The opening
worker still writes to six planes 128 MiB apart.
PR 1396 shortened the spacing to 16 MiB for a
56-grid batch and beat PR 1395 by 0.814 TOPS.
Its last three runs averaged 0.627 less, so that
test did not settle the effect of spacing. Here I
tested a 4 MiB interval on the 39-grid schedule
with two consecutive input panels per producer.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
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

## Placement

The only source change relative to PR 1410 is
TPOW_HOME_RUN from 64 to 2. A full batch has
10296 visits and 5148 pairs. Each of the 2574
groups owns six handles. That requires 15444
handles, 30888 pages and 64776830976 bytes.
PR 1410 used 486 handles and 31104 pages. The
new count removes 216 pages of padding. The
six 4 KiB planes of a panel now start within
20 MiB of each other and a three-plane request
covers an 8 MiB interval between its first and
last plane origins.

Integer division by six gives a zero error
tolerance on two sampled bits. Each of the
four possible patterns therefore gets its own
grouping whenever six handles are available.
At most five handles remain per pattern. Their
total is divisible by six, hence at most 18.
Even if the remaining three groups are mixed,
a majority decision loses at most three pages
per position, or 18 pages in all. This bound
applies to the first set of sampled bits.
Physical placement and errors on a second
reading must still be checked on the GPU.
The second observation, 90 percent minimum
agreement, 12 second setup guard and ordinary
buffer fallback remain in place. More mapping
calls and a longer setup are the main costs.

## Checks

I checked all 15814656 plane positions using
both choices of phase, 1518206976 tensor lines
and 4048551936 vector stores by factoring the
address. The largest end address was exactly
the allocation size. The independent layer
walk checked 26592704 writes, closing inputs
and projections apiece, 850966528 panel reads
and 494208 partial and final results each.
The two tests detected nine and ten injected
errors. I ran both under address and undefined
behavior sanitizers and also checked layouts
with one and four pages per handle.

The host allocation mock exercised 185214
cases. All 128 input patterns reached the
second mapping. Two deliberately inconsistent
observations fell back. I exercised failures
during allocation, mapping, access setup and
cleanup, including partial maps and the time
and space checks. The mock checked recovery
in all 185086 adverse cases. This cannot tell
us the driver cost of so many small mappings.

I compared the CUDA 13.4.92 binaries against
PR 1410. 59 of 65 device bodies are identical.
The opening square, middle and producer went
from 4744 to 4736, 1768 to 1760 and 8248 to
8240 instruction slots with 165, 159 and 166
registers. The closing square still has 4040
slots and 167 registers. There are 1190 plain
matrix instructions and no spills or frame.
The checks of the last panel, projection ring,
release order and producer detected 35, 16,
six and 66 changes in native code respectively.
58 of 64 CUDA 12.8.93 bodies matched PR 1410
and the existing 80 bytes of frame remain in
the square opening.

## Official result

[Run 51283860712](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712)
for submission 60ad55e1-315e-4451-a766-4253e006ce65 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17641264607 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twopages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twopages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 60ad55e1-315e-4451-a766-4253e006ce65 --timeout 180m --json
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
| c57040ff | 1309.406 | 78.3841 | 0.5222 | 1416.28 | 365.57 | 65 | 1.98547 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 649bbf08 | 1307.373 | 78.2624 | 0.5316 | 1416.49 | 365.57 | 65 | 1.98372 |
| ed6c6e5f | 1307.880 | 78.2927 | 0.6199 | 1413.45 | 366.18 | 65 | 1.98386 |
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 25ecc36c | 1306.600 | 78.2161 | 0.5936 | 1411.22 | 366.93 | 65 | 1.98429 |
| 9f6a77b4 | 1307.399 | 78.2639 | 1.2995 | 1408.58 | 366.23 | 65 | 1.98463 |
| 15980075 | 1309.254 | 78.3750 | 0.5364 | 1414.86 | 365.98 | 65 | 1.98488 |
| 59ce2bed | 1306.880 | 78.2329 | 0.1538 | 1412.84 | 366.39 | 66 | 1.98427 |
| e5e7421e | 1309.034 | 78.3618 | 0.4286 | 1411.82 | 366.37 | 66 | 1.98445 |
| 60ad55e1 | 1309.693 | 78.4013 | 0.9306 | 1414.05 | 362.03 | 64 | 1.98473 |

The warm-ups took 6.839644944 and 6.855497422 seconds.
The five measured calls of 4,194,304 units took
6.883714849, 6.907180412, 6.917632627, 6.941927552, 6.94805482 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1316.146, 1311.675, 1309.693,
1305.110 and 1303.959 TOPS. All 7182 audits
passed. The median was 3.325 TOPS above the
promoted score, 3.207 short of the required
rate and 0.416 below PR 1410.

Initialization took 3.548 to 3.600 seconds
including the warmups. The first timed run
started at 41 C. The first two rates averaged
1313.911 TOPS. The last three averaged 1306.254,
2.184 below PR 1410. The spread reached 0.9306
percent. A longer setup, lower initial temperature
and a strong first trial make it hard to separate
the benefit of the shorter strides from run
conditions. I kept the original 64-page handles
for the test of bias retention.
