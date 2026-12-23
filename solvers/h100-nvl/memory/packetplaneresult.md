# Address one 12 KiB activation packet per plane on all four square layers, 2026-12-23 UTC

## Question

Can we avoid computing the row
at the start of each square
activation transfer? The copy
engine can compute it from a
constant stride and a plane index.
The old address calculations run
in the same warp that waits for
empty buffers and posts weight
requests. The actual time saved
depends on how much of this work
overlaps the matrix instructions.

## Comparisons

Here are recomputed results on
driver 595.112.07 and CUDA 13.4.92
on the H100 NVL at 400 W.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [21b5570c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728) | 1302.500 | 1413.04 | 367.72 | 0.2818 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |

In PR 1204 I changed the line
width to 1024 bytes. The median
was 1307.394 but trials three
through five averaged 1305.053.
Here I keep 128 bytes per line
and 96 consecutive lines per
transfer. The new axis has
stride 12288 bytes. The same
per-column and per-panel addresses
apply to the stored data.

PR 1365 scored 0.501 TOPS above
PR 1348, but the last three rates
averaged 1307.304 and 1307.511
respectively. I used the simpler
PR 1348 as the parent. PR 1362
lost 3.858 TOPS while changing
the physical layout of weights.
There is no new weight packing
or storage in this test.

## Schedule

For the square path on CUDA 13,
one multicast source supplies
one complete XY plane. The two
inner coordinates are zero in all
five calls. A 384-row panel holds
four consecutive planes.

A rank holds either 192-row half
of a panel. Let r be the local
row rank and c the source column
from zero through three. Let p
be the first of the two panel
numbers for the step.

    z = 128 floor(r/2)
        + 4 (p + floor(c/2))
        + 2 (r modulo 2)
        + (c modulo 2)

The low column bit selects the
12 KiB half. The high bit selects
the panel. The existing reversal,
opening half exchange and
projection split still select
p and c. The early source uses
slot three regardless of the
column of the sending block.

For X1 the starting plane is 512.
For X3 each visit advances 256
planes. For X2 and X4 the row
rank in the formula is reduced
modulo two. The row pair selects
a range of 176 or 160 planes,
respectively. Add 48 planes for
even X2 visits or 32 for odd
X4 visits. The prefix constants
still determine these values.

Both maps use the same unsigned
byte element and cache promotion
as before. The earlier comment
on TPOW_X_TMA128 describes the
two-dimensional path retained on
CUDA 12. Side and middle transfers
are unchanged.

## Address validation

I extracted the new coordinate
expressions, sizes, strides and
box shapes. I verified the two
zero coordinates, multiplier,
masks, transfer destinations,
barriers and cache policy against
the original instructions. Removing
only the added compiler branches
recovered PR 1348 byte for byte.

I enumerated 17160 visit indices
per layer, including positions
beyond the last regular closing
visit. For all 17571840 origins
I compared the new byte offset to
the old expression and an independent
calculation from visit, row, step
and column. This includes the
transition across 4 GiB. I checked
549104 additional split and lookahead
origins and every byte in a box of
both the ring and grid maps.

Address and undefined behavior
sanitizers passed. Sixteen injected
errors were detected. A second
build with six rows of 2048 bytes
gave identical kernel instructions
and passed the same checks. I kept
the original 128-byte row length
for the official comparison.

## Disassembly

The CUDA 13.4.92 binaries for
the parent and this entry have
61 of 63 bodies in common byte
for byte. Only the two square
workers changed.

| Quantity | Opening | Closing |
|---|---:|---:|
| Registers | 164 | 168 |
| Slots before | 4664 | 3712 |
| Slots now | 4584 | 3720 |
| New 3D load sites | 22 | 20 |
| Fewer uniform multiply-add sites | 35 | 36 |
| Fewer uniform shift sites | 26 | 4 |

There are still 17 two-dimensional
weight loads in the closing square.
Counts of barrier, phase check,
bulk copy and matrix instructions
match the parent. There are 1190
plain matrix instructions and
1936 mixes with opposite source
parity. There are no frames or
spills. The projection gate check
caught six assembly faults. The
CUDA 12.8.93 build matches all
63 bodies of PR 1348.

## Official result

[Run 51235656145](https://github.com/Layr-Labs/tpow.fast/actions/runs/51235656145)
for submission fea75732-ce13-4612-bf86-92dfd5635e4c completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17623085432 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/packetplane.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/packetplane.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait fea75732-ce13-4612-bf86-92dfd5635e4c --timeout 180m --json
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
| 8b5d6fec | 1305.935 | 78.1763 | 0.3307 | 1409.39 | 366.75 | 66 | 1.98372 |
| 618825f9 | 1306.075 | 78.1847 | 0.2306 | 1408.18 | 366.44 | 66 | 1.98362 |
| e7286378 | 1306.493 | 78.2097 | 0.2779 | 1405.74 | 366.87 | 66 | 1.98414 |
| 15ad04c2 | 1305.987 | 78.1794 | 0.5063 | 1408.18 | 367.36 | 66 | 1.98493 |
| 21b5570c | 1302.500 | 77.9707 | 0.2818 | 1413.04 | 367.72 | 65 | 1.98419 |
| 84dc4776 | 1306.861 | 78.2317 | 0.1960 | 1410.81 | 366.02 | 66 | 1.98357 |
| 1527e867 | 1203.076 | 72.0189 | 0.7448 | 1468.01 | 359.88 | 67 | 1.98394 |
| 895c6bf0 | 1306.859 | 78.2316 | 0.2538 | 1411.62 | 367.03 | 66 | 1.98419 |
| e8b691a8 | 1304.829 | 78.1101 | 0.2318 | 1406.96 | 367.60 | 66 | 1.59246 |
| 8f330f6e | 1306.528 | 78.2118 | 0.3442 | 1408.58 | 366.87 | 66 | 1.98493 |
| fea75732 | 1304.731 | 78.1042 | 0.4285 | 1405.34 | 367.54 | 66 | 1.98449 |

The warm-ups took 6.886927414 and 6.913003254 seconds.
The five measured calls of 4,194,304 units took
6.929685525, 6.959447336, 6.948899373, 6.943942469, 6.940265669 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.415, 1301.824,
1303.800, 1304.731 and 1305.422 TOPS.
All 7182 audits passed. The median
was 1.627 below PR 1348 and 1.637
below PR 1177. The last three rates
averaged 1304.651 against 1307.511
in PR 1348.

Changing the plane calculation
lowered the opening instruction
count but gave no measured speedup.
I reverted these activation maps
on both halves of the worker.
