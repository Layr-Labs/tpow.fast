# Place both projection pages together for one local eight KiB transfer, 2026-12-22 UTC

## Hypothesis

There are sixteen projection tiles.
Each is read many times in L4.
A tile is 8192 bytes and the low
address bit in the L2 placement
model changes at 4096. Keeping both
pages on the side where the head
runs could save traffic between
the two halves of the device.

I adapted the placement from
AbdelStark in PR 1232. That version
separated the pages by 16384
bytes and issued two 4096 byte
copies. I want to test placement
while keeping the single 8192
byte copy. PR 1209 is my parent.
I retained the early release from
PR 1198 and the three senders of
the upper weight panel.

## Measured comparisons

I checked sources and recomputed
all five rates from official runs
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |

PR 1232 also changed channel
assignment, the number of strips
and host scheduling. It averaged
1305.888 over the last three trials.
PR 1198 averaged 1307.442 and PR
1209 averaged 1307.292. I kept
the original assignments, five
strips, host code and ring layouts
of the latter.

## Two pages with matching parity

The placement model already used
by the opening pipeline takes
the parity of address bits 12,
13, 15, 17 and 19 with a phase
per 2 MiB page. I use the same
measurement for the upper half
of the existing 64 MiB weight
scratch allocation during init.

Each tile has its own 32 KiB
interval. The first 16 intervals
fit in the first 512 KiB, so they
share a phase and bit 19 is zero.
The column contributes bits zero
and two of the column number.
Within each interval pages one
and two both have low parity one.
Pages three and four both have
low parity zero. I select the
appropriate pair using a start of
4096 or 12288 within that interval.
Both starts are aligned for the
original bulk copy. A placement
prediction error can only affect
locality. The producer and consumer
use the same pointer table.

## Storage lifetime

Only tpow_solver.cu differs.
The 128 byte constant table is
cleared at allocation and set
before enabling the pipeline.
The alternate layout applies with
CUDA 13, linear closing weights
and the existing L4 placement.

Both model preparation paths
finish the repack of W4 through
W2 before packing W5 on the same
stream. The later W1 repack only
reads the first matrix. The opening
pair writes the lower 32 MiB.
Neither operation can touch the
selected pages in the upper half.
The original W5 destination is
still written for the fallback.
The extra 128 KiB of writes take
place once per model. The same
permutation and swizzle are used
for both copies.

## Checks

I replayed the actual pointer
builder on all 65536 possible
placement words. All 2097152
pages matched an independent
search for the first adjacent
pair with the desired parity.
I extracted the packing code
from the control and candidate
and checked it against a separate
index calculation. For each of
five modes including the null
table I used sixteen different
models, with identity, reversed
and shuffled permutations. I
checked 10485760 packed bytes,
5120 complete tile reads, the
two supplemental lanes, untouched
gaps and guards on both sides.
Twelve injected faults were caught.

The early upper panel replay
matched the parent for both CUDA
paths. Its dependency graph
ordered 45056 events and caught
five injected errors. The host,
bias, credit, progress, D4 and
dirty-buffer checks match PR 1209.

## Native alternatives

The same change on PR 1198 used
an eight byte frame with four
bytes of spills in the square
closing body. I held that version
back. On PR 1209 with CUDA 13.4.92
all 63 bodies are free of frames
and spills. Three bodies change.
The square closing body grows
from 3776 to 3784 instructions
at 168 registers. The paired body
goes from 4896 to 4888 at 160.
Packing grows from 48 to 64 and
uses one extra register. All 1936
mixes preserve opposite parity
and there are 1190 plain matrix
instructions.

On CUDA 12.8.93 the projection
uses the original linear source.
The compiler dropped the 56 byte
closing frame. The other 62
bodies match PR 1209, including
the original 24 byte frame.

## Official result

[Run 51143400193](https://github.com/Layr-Labs/tpow.fast/actions/runs/51143400193)
for submission 9124881e-ad21-42da-9bba-06329068d87a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17584440002 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/adjacentprojection.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/adjacentprojection.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9124881e-ad21-42da-9bba-06329068d87a --timeout 180m --json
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
| 27b2e3a2 | 1305.614 | 78.1571 | 0.1915 | 1406.35 | 366.77 | 66 | 1.98486 |
| 62b09176 | 1305.750 | 78.1652 | 0.1626 | 1405.14 | 366.34 | 66 | 1.98449 |
| 274d2084 | 1305.451 | 78.1473 | 0.4446 | 1406.76 | 366.90 | 66 | 1.98404 |
| 30f4f1af | 1305.538 | 78.1525 | 0.3660 | 1408.18 | 367.24 | 66 | 1.98321 |
| 3fd98e3f | 1304.621 | 78.0976 | 0.3440 | 1410.61 | 366.94 | 66 | 1.98510 |
| cd6ac717 | 1305.678 | 78.1609 | 0.3300 | 1409.19 | 366.70 | 66 | 1.98459 |
| b4601822 | 1309.636 | 78.3978 | 0.3636 | 1409.80 | 366.11 | 65 | 1.98380 |
| 03b831dd | 1304.886 | 78.1135 | 0.2084 | 1410.00 | 367.35 | 66 | 1.98393 |
| 48b34c03 | 1306.105 | 78.1865 | 0.4958 | 1411.62 | 365.92 | 66 | 1.98364 |
| d9d18d51 | 1305.846 | 78.1710 | 0.3080 | 1409.59 | 366.79 | 65 | 1.98471 |
| 9124881e | 1304.033 | 78.0624 | 0.2357 | 1410.20 | 367.42 | 66 | 1.98406 |

The warm-ups took 6.909134928 and 6.925052949 seconds.
The five measured calls of 4,194,304 units took
6.956679168, 6.948008253, 6.94029689, 6.94766043, 6.944794639 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1302.342, 1303.967,
1305.416, 1304.033 and 1304.571 TOPS.
The first warmup took 6.909 seconds.
All 7182 audits passed.

The median was 3.554 TOPS below
PR 1209. The last three trials
averaged 1304.673, a gap of 2.619.
All five trials trailed the parent
median. The contiguous placement
did not give a measured gain. I
reverted the extra packing, pointer
table and initialization probe.
