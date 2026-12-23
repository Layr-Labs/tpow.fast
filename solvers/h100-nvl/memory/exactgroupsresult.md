# Fit 48 grids to 99 complete page groups, 2026-12-23 UTC

## Evidence

PR 1410 measured 1310.109 TOPS. That leaves a
2.791 TOPS gap to promotion. Its 39 grids fit
into 81 groups of six 128 MiB handles. Of 31104
pages, 216 are unused. PR 1402 compared 56 grids
to the 39 grids of PR 1398. The median fell
0.734 TOPS. PR 1403 also changed when the input
address is computed and lost a further 0.893.
Both preceded the equal upper and lower packets
of PR 1405, the sender layout of PR 1407 and the
adjacent input steps of PR 1410.

The four-step publications of PR 1419 and the
extra 3 MiB bank of PR 1420 finished behind PR
1410. The last three trials averaged 1305.114
and 1305.867 versus 1308.438. I kept one bank,
two steps per signal and the original address
computation. Here I changed just the number of
grids and the accompanying split of the closing
phase. This tests whether fewer boundaries are
worth the larger working set on that schedule.
The measurements are separate runs and cannot
resolve small effects by themselves.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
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
| [f76e8118](https://github.com/Layr-Labs/tpow.fast/actions/runs/51288802333) | 1305.433 | 1409.19 | 367.31 | 0.3823 |

## Geometry and ownership

Each grid has 264 visits of 48 units. With
48 grids the full batch has 608256 units and
12672 visits. There are exactly 6336 pairs of
visits, or 99 groups of 64. The 594 handles
contain 38016 pages, totaling 79725330432 bytes
or 74.25 GiB. Every page is assigned. The two
parity alternatives within each page and the
ordinary allocation fallback are unchanged.

For T visits, the number of four-row packets is
floor(95 T / 3168). A full batch sends 380 packets
to the supplemental pair, giving it 12160 visits.
There are 12292 regular visits, a difference of
132. At 39 grids the corresponding counts are
9888 and 9987. The split uses whole packets,
including for short final batches. The final
buffer still holds the last three regular strips
and a distinct range for supplemental outputs.

For 4194304 units before CPU work, six full
batches leave 544768 units. For example, when
the reported CPU progress and the 4096-unit
reserve allow 42 full grids, that launch takes
532224 units, leaving 12544 before the final
CPU deduction. These numbers illustrate the
existing scheduler. No input length is selected
by the code. A full digest can still be deferred
only when the next full batch and CPU allowance
fit and the launch is outside the final handoff.

## Checks

I compared the ten files to PR 1410. Only the
batch and the moved packet constants changed.
I checked the extracted address code for both
parities, 19464192 planes, 1868562432 tensor
lines and 4982833152 factored vector positions.
A walk through the outputs checked 34347968
writes through both following layers, 1099134976
panel reads, and 608256 finalized units. The
virtual memory test ran 7560 cases with 7441
injected failures. It exercised the mapping,
cleanup, timing and phase threshold paths.
The length model covered all 608256 positive
sizes including 12639 distinct online visit
counts. The host test checked 413322 online
cases and 4005437 deferrals. The credit model
checked 358612992 cases with 6488000 polls
and 1622016 returns. Together with the ring
and bias checks these tests detected 96 faults.

The input sweep test checked 20 sizes and
detected 20 changes. The two final packet
tests each checked 786688 stages, 1573376
packets, 6293504 deliveries and 90223673344
bytes. They caught 30 and 14 changes for
CUDA 13 and 12 respectively. The address,
coverage, order, delivery, bias, virtual
memory and host checks used address and
undefined behavior sanitizers.

I ran the opening and closing event models at
13 lengths. The full opening had 12976128
writer and reader pairings, 650225664 events
and 1116502568 edges. The full closing had
629553152 events and 1121226842 edges with
1376496 ownership edges. The counts agreed
and there were no cycles. The two models
detected 21 and 37 changes at 264 visits.

I matched 56 of 65 CUDA 13.4.92 device bodies
and 55 of 64 CUDA 12.8.93 bodies exactly to
PR 1410. In each build the other nine differed
only in the address of the admission flag. It
moved from 0x192400 to 0x1ef000 on CUDA 13
and from 0xa0f00 to 0xc6000 on CUDA 12.
Register counts and instruction slots stayed
the same. CUDA 13 still has no frame or spills
and CUDA 12 keeps its 80 byte opening frame.
The native input, final transfer, exchange and
handoff tests rejected 66, 35, 16 and six
instruction changes respectively.

## Official result

[Run 51290382539](https://github.com/Layr-Labs/tpow.fast/actions/runs/51290382539)
for submission 2c94480a-d005-4311-ba86-4f5593116102 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17642774925 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/exactgroups.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/exactgroups.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2c94480a-d005-4311-ba86-4f5593116102 --timeout 180m --json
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
| 25ecc36c | 1306.600 | 78.2161 | 0.5936 | 1411.22 | 366.93 | 65 | 1.98429 |
| 9f6a77b4 | 1307.399 | 78.2639 | 1.2995 | 1408.58 | 366.23 | 65 | 1.98463 |
| 15980075 | 1309.254 | 78.3750 | 0.5364 | 1414.86 | 365.98 | 65 | 1.98488 |
| 59ce2bed | 1306.880 | 78.2329 | 0.1538 | 1412.84 | 366.39 | 66 | 1.98427 |
| e5e7421e | 1309.034 | 78.3618 | 0.4286 | 1411.82 | 366.37 | 66 | 1.98445 |
| 60ad55e1 | 1309.693 | 78.4013 | 0.9306 | 1414.05 | 362.03 | 64 | 1.98473 |
| 3578f041 | 1306.575 | 78.2146 | 0.8558 | 1406.15 | 366.70 | 65 | 1.98411 |
| b1fa8c4e | 1307.577 | 78.2746 | 0.8254 | 1414.05 | 366.22 | 65 | 1.98390 |
| efaf30fc | 1307.419 | 78.2651 | 0.5685 | 1411.01 | 367.11 | 65 | 1.98349 |
| f76e8118 | 1305.433 | 78.1463 | 0.3823 | 1409.19 | 367.31 | 66 | 1.98419 |
| 2c94480a | 1305.010 | 78.1209 | 0.5477 | 1406.92 | 367.15 | 65 | 1.98396 |

The warm-ups took 6.873092677 and 6.897660383 seconds.
The five measured calls of 4,194,304 units took
6.922797284, 6.9470547, 6.960810621, 6.936940979, 6.942456352 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1308.716, 1304.146, 1301.569,
1306.048 and 1305.010 TOPS. The official check
found zero failures in 7182 audits. The median
was 1.358 TOPS below the promoted score and
5.099 below PR 1410. The final three averaged
1304.209 against 1308.438 for the control.

The sampled clock was also lower by 7.19 MHz.
I cannot separate the effects of batch count,
closing balance and clock variation here. The
full groups saved padding but required more total
memory, and none of the five trials reached
promotion. I returned to the 39-grid schedule.
