# Reuse the first panel coordinate at 56 grids with four input sweeps, 2026-12-23 UTC

## Comparison

The 56-grid opening with four input publications
and two returns reached 1308.063 TOPS in PR 1402.
This compares two versions of the closing on that
schedule. With this change, the four-row workers
compute the base for a visit once. They reuse it
for sixteen panel positions. This removes part
of the work between a commit and the next
activation transfer. It costs a register in
the square closing. PR 1393 measured a loss of
1.809 TOPS compared with PR 1392 at 39 grids
on the two-sweep opening. Its higher spread and
the overlapping trial ranges made the effect
difficult to resolve.

This experiment completes a second comparison.
PR 1395 at 56 grids already has the saved line.
With PR 1395 as the control, the difference
is the earlier first product of PR 1397 and
four sweeps from PR 1398. In PR 1395 the last
three rates averaged 1307.957 and in PR 1402
they averaged 1306.894. The median instead
favored PR 1402 by 1.004. Only a small fraction
of a tile is available to recover and either
effect could be smaller than the timing noise.

I also checked all ten source files and the
measurements in PR 1401 by toufic0710. It has a
seven-page Gray order, different step encoding,
relative placement of the buffers and alternate
byte selectors. Those simultaneous changes
gave 1305.693. I kept all four of these choices
as in my control. The target based on PR 1177
is 1312.89984 TOPS. I recomputed the rates from
the five timed trials in each official H100 NVL
archive.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [d7467a27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51253997132) | 1292.529 | 1419.32 | 367.83 | 0.6018 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [a26e7ca6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51261291867) | 1306.751 | 1406.76 | 366.87 | 0.8720 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |

## Address calculation

Each activation line contains 128 bytes. Six
handles supply the six blocks of a panel, at
the same position within their respective
pages. The first regular sender owns the low
three blocks and the other the high three
in the four by four shape. In the four by
two shape a sender transfers all six. During
a visit, the group, plane, row, phase and
sender half are fixed. Handle and page bases
are aligned to 16384 lines.

The strip parity occupies line bit 13, the
row occupies bits 11 and 12 and the sender's
panel half occupies bit 7. The moving part
comes from the step. Its bit zero goes into
bit 6, and the other three go to bits 8, 9
and 10. The mask 0xab000 in bytes selects
line bits 5, 6, 8, 10 and 12. The phase bit
at 5 must therefore change with the parity
of step bits 0, 1 and 3. On odd visits the
original traversal xors the step with 14.
That flips line bits 8, 9 and 10 together,
leaving parity unchanged.

I keep the original position for panel zero
or one and xor it with 0x700 on odd visits.
Then the displacement for step t is

    ((t & 1) << 6) | ((t >> 1) << 8) | (parity(t & 11) << 5)

The same elected lane xors this with the base
before waiting on the slot. The lane issues
the initial step only for nonempty work and
issues the next visit's first request during
the last step only when there is another
visit. The address never passes between lanes.
This path requires CUDA 13, the original
mask and the existing reversal. The one-row
workers keep the full calculation. Their
supplemental sequence changes columns within
the packet.

## Tests

I generated the address comparison using the
direct calculation of PR 1402 and the new
source. I compared the result with a separate
physical page and plane calculation for seven
probe tables and sixteen sizes from empty
through 14784. The test visits all four rows,
four square senders and two middle senders.
It checked 2688 calls, 9945936 visits,
159134976 requests and 636539904 planes with
address and undefined behavior checks enabled.
The highest line was 727187424. Thirteen
deliberate changes to the first step, row,
sender, stride, turn and step bits all failed.

I also regenerated the opening credit, physical
turn and dependency tests and compared them
byte for byte with the tested models for PR
1402. Those checks covered 410517504 consumer
cases, 22413312 vector positions and 758123520
events on the largest opening. The models of
partitioning, host behavior, bias loads, plane
storage and the output walk matched PR 1395
by token. These checks cover arithmetic and
dependencies without a timing model.

Only the square and middle closing bodies
changed in CUDA 13.4.92. All other 63 bodies
matched PR 1402. The square went from 4040
to 3808 slots and from 167 to 168 registers.
The middle went from 2224 to 2000 and 155
to 156. There are 1190 plain matrix operations
with no frame or spill. The native checks
detected 39 embedding faults, 16 exchange
faults and six projection release faults.
All 64 CUDA 12.8.93 bodies matched PR 1402.
They retain the same 80 bytes of frame.

## Official result

[Run 51264143122](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122)
for submission 7c786d8a-e984-40b4-9511-e13f4be1bd59 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17633672221 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/combinedline.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/combinedline.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7c786d8a-e984-40b4-9511-e13f4be1bd59 --timeout 180m --json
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
| f09f0bda | 1307.076 | 78.2446 | 1.0131 | 1410.41 | 366.21 | 64 | 1.98388 |
| d7467a27 | 1292.529 | 77.3738 | 0.6018 | 1419.32 | 367.83 | 65 | 1.98375 |
| 149fcc85 | 1307.059 | 78.2436 | 0.2170 | 1413.65 | 366.51 | 66 | 1.98512 |
| 8078a530 | 1307.873 | 78.2923 | 0.6322 | 1412.23 | 365.49 | 65 | 1.98491 |
| 14dd1b34 | 1308.476 | 78.3284 | 0.9655 | 1405.74 | 366.65 | 64 | 1.98431 |
| 5ca45c90 | 1308.797 | 78.3476 | 0.3904 | 1420.74 | 365.74 | 65 | 1.98436 |
| b27c052c | 1306.921 | 78.2353 | 0.5910 | 1414.52 | 366.73 | 65 | 1.98434 |
| a26e7ca6 | 1306.751 | 78.2251 | 0.8720 | 1406.76 | 366.87 | 64 | 1.98405 |
| 494f3512 | 1305.693 | 78.1618 | 0.6964 | 1404.45 | 365.85 | 65 | 1.98361 |
| d9db827a | 1308.063 | 78.3037 | 0.2487 | 1415.68 | 365.66 | 66 | 1.98400 |
| 7c786d8a | 1307.170 | 78.2502 | 0.5344 | 1415.88 | 365.89 | 65 | 1.98475 |

The warm-ups took 6.859450234 and 6.883584233 seconds.
The five measured calls of 4,194,304 units took
6.903553399, 6.93098617, 6.940498978, 6.927329852, 6.937891066 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1312.364, 1307.170, 1305.378,
1307.860 and 1305.869 TOPS. All 7182 audits
passed. The median exceeded PR 1177 by 0.802
and fell 5.730 below promotion. The strongest
rate fell short by 0.536.

The median was 0.893 below PR 1402 and 0.111
above PR 1395. The last three averaged 1306.369
against 1306.894 and 1307.957 respectively.
At 39 grids in PR 1393 and at 56 here the
saved instruction slots have not justified
the extra live state. I retained the direct
calculation and the smaller input experiment
on 39 grids.
