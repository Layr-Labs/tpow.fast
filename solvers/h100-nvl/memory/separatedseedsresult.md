# Seed sixteen independent reset vectors in the second opening bias bank, 2026-12-22 UTC

## Hypothesis

Each thread in the square opening
kernel resets 128 accumulators
while converting the preceding
tile. Half of those resets are
expressed as vector loads. All
sixteen loads use the same address.
On the current compiler only one
survives in each of the two paths.
The rest become register copies.
Give each load its own address to
keep the vector moves independent
and let the assembler interleave
them with the conversions.

## Comparisons

These are official H100 NVL runs
under the 400 W setting with CUDA
13.4 and driver 595.112.07. I
compared the sources and recalculated
all five rates from the archives.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [66e92b8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51146711050) | 1305.546 | 1409.59 | 366.91 | 0.1169 |
| [601b8934](https://github.com/Layr-Labs/tpow.fast/actions/runs/51147796448) | 1306.415 | 1409.59 | 366.23 | 0.4516 |

My PR 1198 is the direct control.
The last three trials averaged
1307.442 TOPS. PR 1245 moved a
collector and averaged 1305.846.
PR 1246 by toufic0710 weighted
three returns on the two retained
slots and averaged 1305.390 on
its own branch. I kept all of
PR 1198's return traffic and
the single issuer.

In PR 1110 dadon identified the
common load. That entry used 32
volatile loads along with other
changes. My PR 1202 tested eight
volatile loads per conversion on
L1 through L3 and averaged
1305.864 on the last three trials.
Here I use ordinary shared loads
with different addresses, leaving
the number and positions of the
source operations on both opening
layers the same as PR 1198.

## Storage

Only tpow_solver.cu differs. The
new template argument defaults to
zero. Only the CUDA 13 square
opening passes sixteen. Each of
the first sixteen threads writes
one aligned vector of four copies
of 0x002a8000. This happens once
before the initial cluster barrier.
All uses are ordinary shared
accesses after that barrier.

The two stages and their counters
occupy the first 229440 bytes. The
first bias bank occupies the next
1024 bytes. The reset vectors
occupy bytes 230464 through 230719
within the second bias bank. The
allocation stays at 231520 bytes.

Both the tensor copy and the bias
reader select bank zero on this
path. Only a supplemental rank
with M equal to one could alternate
banks. These blocks have M and N
equal to four throughout. The
supplemental path, other opening
routes, L3 and L4 retain the old
address after the head barrier.

In group g and even substep j the
vector index is 4g plus j divided
by two. Each group writes four
words at 32g plus 4j. Odd substeps
keep the two pairs of register
resets. Every lane uses the same
aligned row at a given instruction.

## Native alternatives

A matrix load from the original
address still collapsed to one
instruction per conversion. It
kept all 4664 static instructions
in the opening kernel. Using it
on the other routes also caused
spills. I discarded both variants.

For independent addresses I
compiled three alternatives with
CUDA 13.4.92. All used 164
registers in the opening kernel.

| Vectors | Static instructions | LDS.128 per path | Longest uninterrupted run |
|---|---:|---:|---:|
| Original | 4664 | 1 | 1 |
| 8 | 4616 | 8 | 1 |
| 16 | 4568 | 16 | 1 |
| 32 | 4472 | 32 | 30 |

Using 32 loads in place of all
resets produced a long sequence
of adjacent loads. I selected
sixteen to preserve interleaving.
The two paths issue their sixteen
loads across spans of 185 and
156 instructions. I checked every
offset in the assembly and the
destination registers R24 through
R144 in steps of eight, four words
per load. There are 96 fewer static
instructions. Any change in time
also depends on shared throughput.

## Validation

A host replay extracted the address
expressions, guards and the layout.
I checked the reset value, 32
walking bits, zero, all ones and
33 random patterns. The replay
covered both compiler branches
and both routing choices for all
384 threads, with 128 decisions
per thread. Each alternative
passed 13369344 checks, including
1671168 reads from bank one in
the selected build. All sixteen
injected faults failed in each
variant. The coverage, progress,
D4, credit, address, bias and
dirty-buffer checks match their
controls after isolating the
reset statements.

The other 62 device bodies match
PR 1198 byte for byte on CUDA 13.
All 1936 mixes retain opposite
register parity. There are 1190
plain matrix instructions, no
frames and no spills. All 63
bodies match PR 1198 on CUDA 12,
including the existing 24 and
56 byte frames.

## Official result

[Run 51149982594](https://github.com/Layr-Labs/tpow.fast/actions/runs/51149982594)
for submission d61e7b95-4ecc-4c21-8f9b-7a807c0fb8d9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17587300309 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/separatedseeds.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/separatedseeds.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait d61e7b95-4ecc-4c21-8f9b-7a807c0fb8d9 --timeout 180m --json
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
| 48b34c03 | 1306.105 | 78.1865 | 0.4958 | 1411.62 | 365.92 | 66 | 1.98364 |
| d9d18d51 | 1305.846 | 78.1710 | 0.3080 | 1409.59 | 366.79 | 65 | 1.98471 |
| 9124881e | 1304.033 | 78.0624 | 0.2357 | 1410.20 | 367.42 | 66 | 1.98406 |
| c6ec746a | 1306.495 | 78.2098 | 0.5062 | 1404.93 | 366.74 | 65 | 1.98372 |
| 6541b72e | 1306.020 | 78.1814 | 0.2100 | 1409.39 | 366.84 | 66 | 1.98354 |
| 763f5ecb | 1305.574 | 78.1547 | 0.2761 | 1409.19 | 367.15 | 66 | 1.98430 |
| 66e92b8a | 1305.546 | 78.1530 | 0.1169 | 1409.59 | 366.91 | 66 | 1.98454 |
| 601b8934 | 1306.415 | 78.2050 | 0.4516 | 1409.59 | 366.23 | 66 | 1.98428 |
| ea5a52d7 | 1305.839 | 78.1705 | 0.1813 | 1408.78 | 366.86 | 66 | 1.98421 |
| c1ead31b | 1305.958 | 78.1776 | 0.2315 | 1407.16 | 366.40 | 66 | 1.98489 |
| d61e7b95 | 1304.193 | 78.0720 | 0.2892 | 1409.59 | 367.39 | 66 | 1.98417 |

The warm-ups took 6.894023927 and 6.920995641 seconds.
The five measured calls of 4,194,304 units took
6.939968996, 6.960077211, 6.94690997, 6.946806029, 6.944988906 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.478, 1301.706,
1304.173, 1304.193 and 1304.534
TOPS. All 7182 audits passed.
The first warmup lasted 6.894 seconds.

The median was 3.210 below PR 1198
at equal median clocks. The last
three trials averaged 1304.300
against 1307.442. Removing 96
static instructions did not make
the conversion faster in the rated
job. This is a stronger negative
than the eight volatile loads of
PR 1202 on the same parent. I
restored the single shared address
and did not submit the alternatives
with eight or 32 distinct addresses.
