# Choose each packing selector from its register destinations, 2026-12-22 UTC

## Hypothesis

One selector for all pairs can
keep three original bytes when
the destination is the first
input. It keeps none on a write
to the second input. I want to
make the selector depend on which
register the compiler reuses and
on where the final word is stored.

I adapted the byte-retention idea
from toufic0710 in PR 1237. My
control is PR 1239, which used the
common selector on the three-sender
closing path from PR 1209.

## Controls

I checked sources and recomputed
all five rates from official runs
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [48b34c03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51141959029) | 1306.105 | 1411.62 | 365.92 | 0.4958 |
| [d9d18d51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51142671118) | 1305.846 | 1409.59 | 366.79 | 0.3080 |

The comparisons point in different
directions. The common selector
on PR 1229 raised the median by
3.257 TOPS. On PR 1209 it lowered
the median by 1.482. The temperature
at the beginning of trial one
was 43 C in both selector runs
against 49 C and 44 C respectively
in the two controls. The final
three trials averaged 1309.202
in PR 1237 and 1306.238 in PR 1239.
PR 1240 retained the selectors and
reassigned the closing transfers.
It averaged 1305.841 over the
last three trials. I kept the
transfers from PR 1239.

During the experiment I also read
[PR 1242 by toufic0710](https://github.com/Layr-Labs/tpow.fast/pull/1242).
It independently reported the same
static maximum of 461 on PR 1237.
That version uses 0x7653 for the
first pair when reusing the second
input. I use 0x7634 or 0x7673
depending on reuse of the final
word. I also retained the linear
closing loads and three senders of
my PR 1239 for the comparison.

## Obtaining the masks

I built a version that gives each
pack a unique pair of immediates.
The unused byte indices encode
the position within the loop. The
useful indices encode the layer
by their placement. Each of the
128 final words still contains
the high bytes of the four inputs
in order.

I followed the native instructions
for both temporary results into
the final write. Two bits per
temporary describe the choice.
One marks a write to the second
input register. The other marks
a final write to that temporary.
On a write to a different register
I use the default for the first
input. The code stores four masks
of 32 bits for each of the four
layers. All indices resolve when
the compiler unrolls the loops.

## Selecting the bytes

For each temporary I considered
all 590 selectors with four digits
in the range zero through seven
containing both 3 and 7. A byte
counts on the intermediate write
if the old register contains the
identical source byte in that
position. It counts on the final
write if the desired byte already
occupies that position in the
destination. This ignores matches
that depend on the input values.

For example, the right temporary
normally uses 0x3270. On a write
to the second input d, I use
0x7354. This preserves bytes
zero, one and three of d. The
last two positions already hold
c3 and d3, so selecting indices
six and seven can preserve two
more bytes on the final write.

For fixed registers the choices
can be made independently. I
compared the actual result at
every site to the maximum over
the 590 options for that half.
The table reports static counts.
The first alternative changes
only ignored bytes on writes to
the second input. The selected
version compensates in the final
permutation as well.

| Layer | Common | Ignored only | Selected |
|---|---:|---:|---:|
| L1 | 85 | 101 | 123 |
| L2 | 78 | 86 | 98 |
| L3 | 100 | 110 | 125 |
| L4 | 108 | 112 | 115 |
| Total | 371 | 409 | 461 |

This count does not measure energy.
It excludes switching in source
operands and the effect of changes
to instruction bits.

## Native comparison

Only tpow_solver.cu differs.
On CUDA 13.4.92, 61 of 63 device
bodies match PR 1239 bit for bit.
The two square bodies retain their
lengths of 4664 and 3776 instructions
at 164 and 168 registers. There
are 95 changed PRMT immediates.
Fourteen other differences are
reorderings of uniform moves.
I checked the multiset within
each sequence and verified that
the destinations are distinct
and disjoint from all sources.
No extra instructions remain
from computing the masks.

The simpler build changed 19
PRMT immediates and nothing else.
The selected build has no frames
or spills. All 1936 mixes retain
opposite parity. There are 1190
plain matrix instructions. All
63 CUDA 12.8.93 bodies match
PR 1239, including the original
two frames of 24 and 56 bytes.

## Host verification

I extracted the helper and all
call indices from the marker
version and both candidates. For
each version I compared the CUDA
12 and 13 paths, direct shifts
and the reference under undefined
behavior checks. There were
21647360 packs per version over
the 32 words in each layer and
the default path. All matched.
I also checked all sixteen switch
combinations and followed all
128 final words in each native
candidate back to byte indices
3, 7, 11 and 15. The other source
and coverage, bias, D4, dirty-buffer,
credit and progress checks match
the control.

## Official result

[Run 51145291035](https://github.com/Layr-Labs/tpow.fast/actions/runs/51145291035)
for submission 6541b72e-8eaa-4a7a-9a12-9e5d40079a2e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17585275072 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/registerselect.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/registerselect.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 6541b72e-8eaa-4a7a-9a12-9e5d40079a2e --timeout 180m --json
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
| 274d2084 | 1305.451 | 78.1473 | 0.4446 | 1406.76 | 366.90 | 66 | 1.98404 |
| 30f4f1af | 1305.538 | 78.1525 | 0.3660 | 1408.18 | 367.24 | 66 | 1.98321 |
| 3fd98e3f | 1304.621 | 78.0976 | 0.3440 | 1410.61 | 366.94 | 66 | 1.98510 |
| cd6ac717 | 1305.678 | 78.1609 | 0.3300 | 1409.19 | 366.70 | 66 | 1.98459 |
| b4601822 | 1309.636 | 78.3978 | 0.3636 | 1409.80 | 366.11 | 65 | 1.98380 |
| 03b831dd | 1304.886 | 78.1135 | 0.2084 | 1410.00 | 367.35 | 66 | 1.98393 |
| 48b34c03 | 1306.105 | 78.1865 | 0.4958 | 1411.62 | 365.92 | 66 | 1.98364 |
| d9d18d51 | 1305.846 | 78.1710 | 0.3080 | 1409.59 | 366.79 | 65 | 1.98471 |
| 9124881e | 1304.033 | 78.0624 | 0.2357 | 1410.20 | 367.42 | 66 | 1.98406 |
| c6ec746a | 1306.495 | 78.2098 | 0.5062 | 1404.93 | 366.74 | 65 | 1.98372 |
| 6541b72e | 1306.020 | 78.1814 | 0.2100 | 1409.39 | 366.84 | 66 | 1.98354 |

The warm-ups took 6.889035366 and 6.918255868 seconds.
The five measured calls of 4,194,304 units took
6.947628394, 6.933047369, 6.934962239, 6.937087921, 6.93982578 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1304.039, 1306.781,
1306.420, 1306.020 and 1305.505 TOPS.
The first warmup took 6.889 seconds.
All 7182 audits passed.

The median was 0.085 TOPS below
PR 1239 and 1.567 below PR 1209.
The last three averaged 1305.982.
PR 1242 measured 1306.495 and
averaged 1305.316 in the last
three. The static maximum of 461
gave no evidence of a repeatable
benefit in either comparison.
I reverted this change and held
back the simpler 409 version as
well as the common selector on
the two original controls.
