# Delay the lane calculation to retain ten L3 bias pairs across the projection exchange, 2026-12-23 UTC

## Question

PR 1365 kept seven pairs of
layer three biases through the
projection exchange. Can the
square worker retain ten without
spilling? Its lane offset for
the stores is invariant over the
loop. Keeping that offset across
the exchange makes the required
consecutive register groups
harder to allocate.

The middle closing path already
has a way to delay the use of
the thread index. I enabled the
same option for the square L3
conversion when the projection
ring is present. The empty
assembly statement has the index
as an input and output in the
same register. Every bit is
preserved. That allows the
compiler to compute the offsets
after the last matrix wait.

## Evidence

I recomputed all five rates in
each linked run on the 400 W
H100 NVL with driver 595.112.07
and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [2b34ca7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51238088385) | 1300.143 | 1416.49 | 367.42 | 0.2758 |

PR 1359 had nine pairs on its
own configuration. Directly
putting nine in my PR 1365
produced a four-byte spill.
I checked the disassembly. A
live phase value occupied a
register needed for the four
zeros of the exchange.

A constant phase operand and
a separate move of zero still
spilled. Deriving it from the
issuing warp and delaying the
column calculation together
allowed nine pairs. Delaying
the thread index was simpler
and fit ten.

The other change I considered
was joining all 256 threads on
gate ten. PR 1372 lost 6.716
TOPS to PR 1365 and I reverted
it. This preserves the private
join and one-way signal.

## Native checks

I compared the CUDA 13.4.92
images to the seven-pair control.
The 63 other bodies match exactly.
The table is for the square closing
kernel. Slots count instructions
including padding.

| Early pairs | Late pairs | Registers | Slots |
|---|---:|---:|---:|
| 7 | 25 | 168 | 3792 |
| 9 with a derived phase | 23 | 168 | 3800 |
| 9 with a late lane | 23 | 167 | 3792 |
| 10 with a late lane | 22 | 168 | 3792 |
| 10 with late lane and column | 22 | 168 | 3800 |

Only the fourth row is submitted.
The benefit would be three fewer
shared pair reads per thread on
subsequent visits. Some of that
saving may go to recomputing the
address. I counted the loads on
both sides of the drain and
checked the early offsets from
0x38040 through 0x38160 by 32.
They occupy slots 1371 to 1380,
followed by the drain at 1381.

In this body the exchange is
at 604 and its packed store at
800. The last reduction at
3375 precedes the barrier five
arrival at 3500. The step ten
join at 2187 precedes the L4
read credit. The release on
barrier ten at 2986 still
precedes the W5 load at 3003.
The checks caught 17 load and
schedule mutations and six
separate gate mutations.

There are 1190 plain matrix
instructions in the CUDA 13
image, no frames or spills,
and opposite register parity
on 1936 of 1940 mixes. The
CUDA 12.8.93 branch preserves
the original count and lane
calculation.

## Host checks

I compared every source file
against PR 1365 and checked the
two differences directly. I
regenerated the transfer, ring
and dependency models. The new
count changes the bias model.
The ring and schedule tests
match the previous sources
byte for byte.

With address and undefined
behavior sanitizers I checked
50985664 bias visits and
3263082496 bias words. The
number of redundant loads
skipped across the model cases
increased from 126330240 to
132979200. Those counts include
several different input lengths.

The projection test checked
103626240 clear lines, 215181312
packed vectors, 221989248
fetches and 105431040 deferred
reads. The bias test caught
all 18 injected faults and the
projection test caught all 22.

## Official result

[Run 51240510908](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908)
for submission 68bd6d2a-78f5-4239-a523-cfbefd73c1c0 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17624251805 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/latelane.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/latelane.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 68bd6d2a-78f5-4239-a523-cfbefd73c1c0 --timeout 180m --json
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
| e8b691a8 | 1304.829 | 78.1101 | 0.2318 | 1406.96 | 367.60 | 66 | 1.59246 |
| 8f330f6e | 1306.528 | 78.2118 | 0.3442 | 1408.58 | 366.87 | 66 | 1.98493 |
| fea75732 | 1304.731 | 78.1042 | 0.4285 | 1405.34 | 367.54 | 66 | 1.98449 |
| 754faccf | 1303.401 | 78.0246 | 0.3756 | 1408.58 | 367.48 | 66 | 1.59217 |
| f04a260a | 1304.391 | 78.0839 | 0.5044 | 1405.34 | 367.32 | 66 | 1.98395 |
| a3d57cfa | 1304.083 | 78.0654 | 0.5336 | 1404.32 | 367.36 | 65 | 1.98381 |
| 2b34ca7b | 1300.143 | 77.8296 | 0.2758 | 1416.49 | 367.42 | 66 | 1.98355 |
| 25276210 | 1306.170 | 78.1904 | 0.3035 | 1410.20 | 366.60 | 66 | 1.98385 |
| 65c310af | 1306.367 | 78.2021 | 0.4255 | 1406.35 | 366.90 | 65 | 1.98455 |
| 0d6bd38c | 1304.265 | 78.0763 | 0.6145 | 1402.70 | 367.62 | 65 | 1.98375 |
| 68bd6d2a | 1306.500 | 78.2101 | 0.4068 | 1410.00 | 367.05 | 66 | 1.98328 |

The warm-ups took 6.882236333 and 6.905917218 seconds.
The five measured calls of 4,194,304 units took
6.936936583, 6.9531276680000005, 6.924879163, 6.934538017, 6.934281675 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.049, 1303.007,
1308.323, 1306.500 and 1306.549 TOPS.
All 7182 audits passed. The median
exceeded PR 1177 by 0.132 but
fell short of promotion by 6.400.
It was 0.359 below PR 1365.

The last three rates averaged
1307.124 against 1307.304 on
PR 1365. Fitting the ten pairs
removed three repeated reads
but the measured rate does
not establish a gain.

I kept this as the compiler
control for a test on the
other two layers. The opening
covers more fixed workers with
the same conversion routine.
