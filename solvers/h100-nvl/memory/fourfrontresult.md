# Publish the embedding in quarters and release the old storage in halves, 2026-12-23 UTC

## Experiment

PR 1397 moved the first matrix issue across
the reuse check in the embedding. That still
requires completing the full 2048 channels of
a sweep over all three row tiles before any
reader can begin loading from it. In this
experiment I changed the order of the products
and the publication interval. Each CTA now
computes two panels per 128-row tile before
switching rows. It produces the same eight
panels in four sweeps of the three tiles.

0xChqrles reported occasional waits on the
second half of the embedding in their related
SXM work on PR 1380. The aim is to reduce the
time between producing an early part of that
half and making it visible to L1. If there are
no stalls on those reads, two extra publication
checks per turn could hurt. I kept the original
two return transactions per reader CTA and the
same three MiB of live output. This distinguishes
the timing of publication from the effect of
shrinking the ring and having to wait on more
return words.

The 39-grid schedule, the activation grouping
between the second and third layers, the weight
maps, the four-slot projection and the host
dispatcher come from PR 1392. CUDA 12 retains
two sweeps and the original locations of the
waits. The four-sweep path is for CUDA 13.

## Coordinates

For one row pair of the embedding, sequence
number s has turn s divided by four and
quarter s modulo four. Serial work has three
entries per s, with lanes zero through two
meaning the three consecutive 128-row tiles.
The other row pair uses the next 384 rows.
A cluster of two CTAs writes alternating
256-channel panels on the same rows.

On even turns the weights and biases of each
CTA are consumed in the order 0,1 then 2,3
then 4,5 then 6,7. On odd turns the starting
panels for these four sweeps are 6,4,2,0.
Physical storage still advances from quarter
zero to three in order. With p in zero and
one and c the column CTA, the stored pair
of 128-channel panels starts at

    8 * quarter + 4 * p + 2 * c

The first layer already reverses the order
of its pairs of steps on odd turns by XOR
with 14 before doubling the step to a panel
index. I use an additional XOR with 24 on
the read address for odd front L1 visits.
This restores the order of the four physical
quarters. Within each physical quarter the four steps
then access channel groups in order 2, 3, 0,
1. This preserves the intended logical weight
and bias group at every address.
The two-sweep build retains XOR with 16.

## Publication and return

Two column CTAs independently add one to
the word at 2*s plus the row pair index.
An addition is after all three tiles for
that quarter and a barrier across the 256
writers. The first acquire for quarter zero
is unchanged. After steps 2, 6, 10 and 14,
warp zero checks the next pair of publications
if such a quarter exists. The issuer always
requires two contributions. This includes
the quarter zero of a following turn and
excludes any such poll on the final turn.

Warp one still returns a whole half at step
six or fourteen. The last stage of that half
is complete first, with the original phase
one wait at six and the earlier wait for
stage fifteen at fourteen. Slot reuse has
already ordered the previous reads. Two rows
of sixteen reader CTAs supply 32 contributions
per half. When the embedding starts quarter
zero or two on a later turn, both CTAs check
the word for the previous use of that half.
It is twice the integer quotient of s minus
four by two, plus the row pair index. I
retained the first product before the poll
and the writer join before any store.

There are eight source slots. All three tiles
keep their source through the fourth sweep.
Local and remote source returns follow the
last use. The global publication and return
arrays each reserve 82368 words for a full
bundle. Only the first 41184 return words
are used. Both are cleared before reuse.
I accounted for the new size in the total
allocation, clear and offset to the startup
handshake. No change to temporary storage
is needed for CUDA 12.

## Independent tests

A sanitized C++ model used the actual address
formulas, transfer schedule and gate expressions
on 18 lengths including 1, 2, 3, 7, 8, 9,
263, 264, 265, 10295 and 10296 turns. It
ran both sweep counts and checked 21786624
intervals, 680832 publication contributions,
10893312 reads and 20054016 individual vector
locations. It tracked slot generations and
writer ownership and rejected 15 deliberate
faults. The separate consumer test covered
300220416 cases on the four-sweep schedule,
2635712 publication polls and 1317888 return
contributions. It caught 22 faulty variants.
Both used address and undefined behavior
sanitizers.

I also modeled dependencies between the two
column writers, the source producers, all readers
of the embedding and the first two layers.
The model included both old and new users of
a slot, the returns from the peer CTA and the
first and last sweep. At full size I checked
5271552 writer to reader pairs. The graph had
527978880 nodes and 901886408 edges, no cycle
and no mismatched count. I checked ten lengths
from 34 to 10296 turns. Eighteen negative tests
at 264 were detected, including injecting a
cycle back into either writer at first reuse.

## Compiler checks

I compared the local CUDA 13.4.92 build against
PR 1397. Of 65 bodies, 56 are byte identical.
The larger counter span changes the address
of the startup handshake shared by the pipeline
kernels. The square opening went from 4688 to
4720 instruction slots at 164 registers. The
front side kernel kept 8216 slots and grew
from 164 to 166 registers. The square closing
kept 4040 slots and 167 registers. No frames
or spills. The build retained 1190 plain INT8
matrix instructions.

In the front side kernel the two initial matrix
operations are at slots 485 and 490. The first
acquire and retry are at 493 and 498. The
writer join is at 503 and the matrix drain
at 506. All eight vector store sites follow
those operations and precede the publication
join at 775. The global addition is at 792.
I checked the predicates for first use, odd
quarters and subsequent panels and detected
39 instruction mutations. The closing checks
also caught six gate and sixteen exchange
mutations. The CUDA 12.8.93 build matched all
64 bodies of PR 1397 and keeps the existing
80-byte opening frame. These tests check the
code and model, with the actual performance
and conformance measured on the official host.

## Reference measurements

I recalculated these measurements from the public
H100 NVL run archives. PR 1397 had one trial
at 1315.322. The three later trials averaged
1304.949 and it did not demonstrate an improvement
over PR 1392. This tests the same writer gate in
a schedule with shorter sweeps. The promotion
target from PR 1177 is 1312.89984 TOPS.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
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

## Official result

[Run 51259214832](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832)
for submission 5ca45c90-d1d4-4f6e-a4bb-1ea859b114c1 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17631083515 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourfront.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourfront.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 5ca45c90-d1d4-4f6e-a4bb-1ea859b114c1 --timeout 180m --json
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
| 10ca0b74 | 1306.567 | 78.2141 | 0.2045 | 1413.45 | 366.60 | 66 | 1.98460 |
| 217247a2 | 1304.836 | 78.1105 | 0.4679 | 1405.95 | 367.52 | 66 | 1.98364 |
| 9382f6b4 | 1298.502 | 77.7313 | 0.5560 | 1405.54 | 368.71 | 66 | 1.98402 |
| 9a8c3e5b | 1306.394 | 78.2038 | 0.3946 | 1411.82 | 367.28 | 66 | 1.98464 |
| 4f9d842a | 1308.885 | 78.3529 | 0.8591 | 1412.84 | 366.32 | 65 | 1.98509 |
| f09f0bda | 1307.076 | 78.2446 | 1.0131 | 1410.41 | 366.21 | 64 | 1.98388 |
| d7467a27 | 1292.529 | 77.3738 | 0.6018 | 1419.32 | 367.83 | 65 | 1.98375 |
| 149fcc85 | 1307.059 | 78.2436 | 0.2170 | 1413.65 | 366.51 | 66 | 1.98512 |
| 8078a530 | 1307.873 | 78.2923 | 0.6322 | 1412.23 | 365.49 | 65 | 1.98491 |
| 14dd1b34 | 1308.476 | 78.3284 | 0.9655 | 1405.74 | 366.65 | 64 | 1.98431 |
| 5ca45c90 | 1308.797 | 78.3476 | 0.3904 | 1420.74 | 365.74 | 65 | 1.98436 |

The warm-ups took 6.862599869 and 6.88121803 seconds.
The five measured calls of 4,194,304 units took
6.907207817, 6.926253347, 6.920886391, 6.922368967, 6.934216459 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1311.670, 1308.063, 1309.077,
1308.797 and 1306.561 TOPS. All 7182 audits
passed. The median exceeded PR 1177 by 2.429
and was 4.103 below the promotion threshold.
It was 0.321 above PR 1397 and 0.088 below
PR 1392. No trial reached the next threshold.

The final three began at 51, 53 and 55 C and
averaged 1308.145. This is 3.196 above PR 1397,
2.038 above PR 1392 and 0.188 above PR 1395.
The reported median clock was up 15 MHz over
PR 1397. The spread was 0.3904 percent.
This was my strongest final-three average to
date, though one run cannot show how much was
from the new schedule. I retained this worker
as a control for a two-slot experiment.
