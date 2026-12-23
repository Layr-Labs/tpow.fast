# Fit 48 grids to 99 complete page groups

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

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
