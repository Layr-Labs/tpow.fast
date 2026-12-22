# Form the L2 output address while step six runs, 2026-12-22 UTC

## Hypothesis

PR 1252 moved address formation
into the multiply for a new Y2
layout. Try this independently in
the square L2 worker on the dense
array of PR 1198. The address uses
the visit number, output quadrant,
column block and thread number.
All are known at entry. The work
can overlap the matrix pipeline
if the pointer stays in registers.

## Evidence

I recomputed all five official
rates on the 400 W H100 NVL with
CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [fdd01972](https://github.com/Layr-Labs/tpow.fast/actions/runs/51152544996) | 1306.361 | 1415.27 | 366.34 | 0.1811 |
| [564d2427](https://github.com/Layr-Labs/tpow.fast/actions/runs/51154760605) | 1303.262 | 1410.61 | 367.16 | 0.1660 |
| [f2575a5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51155809835) | 1306.390 | 1407.36 | 366.88 | 0.6454 |

The placement test by 0xChqrles
in PR 1252 reached 1306.361 at a
median 1415.27 MHz. Their paired
measurements suggest an earlier
address can help that layout. Their
initialization control also showed
why the first two trials can give
a misleading difference.

PR 1252 averaged 1306.518 on
its last three trials. My PR 1198
averaged 1307.442 and PR 1209
averaged 1307.292. I used the
former as the control here.
No virtual memory allocation or
change to initialization is needed.

## Change

Only tpow_solver.cu differs.
The square L2 specialization on
CUDA 13 forms the destination
directly after committing step
six. This is a separate step in
the peeled loop. It precedes the
even-step branch of warpgroup
two so all threads execute it
once. The register dependency
constrains the compiler. There
is no additional synchronization,
load or store in the new block.
The final eight vector stores
still use their original offsets.

The square L1 branch keeps its
original ring arithmetic. The
middle and side blocks keep
their existing destinations.
The closing pair is unchanged.

## Address check

The strip stride is 768 rows
of 4096 bytes each. The stride
product uses size_t. Quadrant
and column are decoded from
the same metadata as at the
original store. Each group of
128 threads advances 8192 bytes
within a 192-row tile.

For thread t the previous row
was 16 times floor(t / 32) plus
floor((t mod 32) / 4). Its high
part divided by 64 gives exactly
floor(t / 128). Its low six bits
are the row fed to xvec. The
column advances by two panels
per 256-channel block. The eight
addresses use the unchanged 512,
4096 and 49152 byte increments.

I extracted the new destination
expressions and the epilogue store
offsets. The host replay checked
all 17160 visits and all sixteen
columns, including the columns
assigned to narrower clusters as
an extra check. It covered four
row groups and all 384 threads.
I checked the whole 3 MiB window
for holes, duplicates and invalid
alignment and compared each
address to both PR 1198 and an
independent swizzle calculation.

The test covered 421724160 bases
and 3373793280 stores across
53980692480 bytes. All ten fault
cases failed as intended. These
included a 32-bit pointer, a bad
final visit, wrong quadrant or
column, and each store stride.
The coverage, graph, bias, D4,
dirty buffer, host schedule, walk,
credit and address checks matched
the prior controls after path
normalization and removal of the
tested address selector in the
unrelated bias check.

## Machine code

I compared three schedules in
the square opening body with CUDA
13.4.92. Slots are static positions
in the disassembly starting at zero.

| Address schedule | Registers | Slots | First L2 store |
|---|---:|---:|---:|
| Original | 164 | 4664 | 1851 |
| Step six | 165 | 4656 | 1838 |
| Step fourteen | 167 | 4656 | 1834 |
| Carried to next visit | 166 | 4664 | 1845 |

The wide multiply by 3145728
moves from slot 1809 to 1029.
The pointer pair is complete by
1032, before the final matrix
step. I chose step six for the
lower register count of the two
shorter variants. These positions
cannot measure elapsed cycles.

The compiler also rescheduled
three older opening bodies with
the front path disabled. All three
became shorter on both toolchains.
The CUDA 13 build retains 59 of
63 bodies byte for byte, 1190 plain
matrix instructions and all 1936
counted mixes at opposite source
parity. There are no frames or
spills. On CUDA 12.8.93 all 60
other bodies match PR 1198 and
the prior 24 and 56 byte frames
remain.

## Official result

[Run 51158009337](https://github.com/Layr-Labs/tpow.fast/actions/runs/51158009337)
for submission a09a87ef-4cee-46e3-a0e5-02f70c7b4439 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17589686868 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/addresssix.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/addresssix.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a09a87ef-4cee-46e3-a0e5-02f70c7b4439 --timeout 180m --json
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
| d61e7b95 | 1304.193 | 78.0720 | 0.2892 | 1409.59 | 367.39 | 66 | 1.98417 |
| 1ff20b53 | 1296.283 | 77.5985 | 0.5761 | 1398.04 | 369.35 | 66 | 1.98402 |
| c7264430 | 1304.708 | 78.1028 | 0.7407 | 1405.34 | 367.36 | 65 | 1.98434 |
| fdd01972 | 1306.361 | 78.2018 | 0.1811 | 1415.27 | 366.34 | 65 | 1.98424 |
| ebcc649d | 1302.760 | 77.9862 | 0.3304 | 1412.23 | 366.99 | 66 | 1.98389 |
| 1de4b2ff | 1305.654 | 78.1595 | 0.3256 | 1410.41 | 367.50 | 66 | 1.98318 |
| 564d2427 | 1303.262 | 78.0163 | 0.1660 | 1410.61 | 367.16 | 66 | 1.98422 |
| f2575a5f | 1306.390 | 78.2035 | 0.6454 | 1407.36 | 366.88 | 66 | 1.98410 |
| ec4d2d33 | 1306.551 | 78.2132 | 0.3195 | 1409.59 | 366.54 | 66 | 1.98435 |
| b20a3800 | 1306.735 | 78.2242 | 0.1602 | 1410.41 | 366.89 | 66 | 1.98354 |
| a09a87ef | 1305.346 | 78.1410 | 0.2643 | 1407.16 | 367.01 | 66 | 1.98499 |

The warm-ups took 6.891328643 and 6.919537931 seconds.
The five measured calls of 4,194,304 units took
6.9370781489999995, 6.949371713, 6.931029598, 6.94067242, 6.944341961 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.022, 1303.711,
1307.162, 1305.346 and 1304.656
TOPS. All 7182 audits passed.
The first warmup took 6.891 seconds.

The median was 2.057 below PR 1198
and 1.015 below PR 1252. The last
three trials averaged 1305.721
against 1307.442 for PR 1198.
The earlier multiply in the listing
did not yield higher throughput.
I restored the original address
computation.
