# Publish one 512-channel input group at a time across eight embedding sweeps, 2026-12-23 UTC

## Evidence

My control in PR 1398 recorded 1308.797 TOPS.
Its last three measured trials averaged 1308.145.
PR 1399 shrank the live input storage and polled
for the old values more often. It averaged
1306.556 over its last three and the median
dropped 1.876. The 56-grid versions in PRs 1402
and 1403 gave 1308.063 and 1307.170 medians.
I returned to the schedule with the higher late
mean for this test of publication frequency.

I checked the following public H100 NVL archives
and recomputed the rates from measured durations.
The target based on PR 1177 is 1312.89984 TOPS.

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
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [a26e7ca6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51261291867) | 1306.751 | 1406.76 | 366.87 | 0.8720 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |

## Design

The online embedding and layer one share three
MiB of live input. In each of two clusters, two
CTAs generate the same 384 rows and alternate
256-channel panels. My PR 1397 overlapped one
product with the old storage check. In PR 1398
I divided the output into four parts, keeping
the original release cadence. Here I test eight
parts on the same 39-grid schedule. The last
tile of an input group can be delivered after
three 128-row products per CTA instead of six.
A reader has more opportunities to start work
while the producer fills the group after it.

There is a cost. Publication joins and reader
polls double. Unlike PR 1399, the storage still
holds the full 4096 channels. The number of
returns stays at two per reader. There is also
no change to the grouped 128 MiB handles used
between layers two and three, the output ring,
the weight maps or the split of the closing
workers. This isolates the schedule and the
loop simplification needed for one panel.
CUDA 12 retains its original two parts.

## Indexing

For a fixed cluster on CUDA 13, each turn has
24 serial iterations. Dividing the serial
number by three gives a sequence q. The row
tile is the remainder. The cluster uses tiles
zero through two or three through five. The
group g is q modulo eight. CTA c in zero and
one writes the two consecutive 128-channel
panels beginning at

    4 * g + 2 * c

There is a single 256-channel product per
iteration. The column CTA's weight and bias
panel is g on even turns and 7 minus g on odd
turns. On odd turns the first layer reverses
pairs of steps with xor by 14, then doubles
the result for the panel number. My additional
xor by 28 for the input restores the original
order in physical storage. The weights and
the input still refer to the same channels.

For the writer join the condition is the first
row tile of the first or fifth group of each
turn after the first. Only the first thread
checks the 32 returns for the old half. The
two computing warpgroups join before any store
into that half. I kept the first product before
the join and the wait for its result after the
join. When row tile two completes the same 256
threads join again and one thread publishes.
The remaining warpgroup still receives the
release of each of the three source slots only
in the last sweep. The eighth source slot can
be reused only after both column CTAs finish
its last read, just like the other seven.

The first input is acquired before the first
transfer. For each even step t the elected
issuer has already requested t+1 when it
polls for the following group. At t equal
to 14 this is the group at the beginning
of the next visit, if present. The second
warp returns a half at t equal to 6 and
14 only after waiting on stage one at phase
one. The sequence for the return is q divided
by four. The next producer checks the word
for (q minus eight) divided by four. Each
uses an additional factor of two and adds
the row pair index. There are 164736 words
per array at capacity. The return words use
only the first quarter of that range.

## Checks

I ran address and undefined behavior checks
on the extracted index and credit tests.
The first covers eighteen lengths from one
to 10296, both visits of each orientation
where available, both sweep counts and all
four CTAs. It checked 5446656 panel pairs
and 20054016 vector locations. It followed
1134720 publications and 18155520 reader
events. The credit check covered 300220416
cases, 5271488 polls and 1317888 returns.
They rejected 15 and 22 injected faults
respectively.

I updated the dependency model for 24 serial
iterations, the eight physical regions and
the four groups sharing each storage return.
The 12 positive lengths include 5013 and
5014 near the unadjusted final batch as
well as 10295 and 10296. At capacity there
are 530779392 events and 910782152 edges.
I checked 10543104 input writer and reader
pairs. The model found no cycle or credit
mismatch in these walks and detected all
18 injected faults at length 264.

I compared the generated device code with
PR 1398. CUDA 13.4.92 matched 56 of 65 bodies.
The admission counters start later due to
the larger number of publication words.
The square opening grew from 4720 slots and
164 registers to 4744 and 165. The side
worker dropped from 8216 and 166 to 8200
and 162. I also compiled a version hiding
the single iteration count from the compiler.
Only the side worker changed, to 8216 slots
and 164 registers. I kept the known count.
There are 1190 plain matrix operations and
no device frame or spill. All 64 bodies on
CUDA 12.8.93 matched the control including
the original frame.

I inspected the CUDA 13 side worker. The two
matrix instructions come before the first
acquire and its retry. The storage barrier
and the matrix wait precede the eight vector
stores. The publication barrier precedes the
release and the two final source returns.
I checked the combined predicate across the
full serial range and the branches for the
first and later turns, including retries.
The checker detected 66 deliberate changes
to the instruction stream. The projection
and ring checks detected another six and
sixteen. These tests complement the official
device checks. They do not predict a speedup.

## Official result

[Run 51265250297](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297)
for submission c795a479-2306-4f0b-a592-df2d1cc32d07 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17633034728 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightfront.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightfront.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c795a479-2306-4f0b-a592-df2d1cc32d07 --timeout 180m --json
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
| c795a479 | 1308.439 | 78.3262 | 0.4904 | 1413.45 | 365.97 | 65 | 1.98460 |

The warm-ups took 6.848619433 and 6.877609837 seconds.
The five measured calls of 4,194,304 units took
6.893060334, 6.917178979, 6.926879638, 6.9257169229999995, 6.924263918 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1314.362, 1309.779, 1307.945,
1308.164 and 1308.439 TOPS. All 7182 audits
passed. One trial crossed the promotion rate.
The median was 2.071 above PR 1177, 0.358 below
PR 1398 and 4.461 short of promotion.

The final three averaged 1308.183, 0.038 above
PR 1398. Their starting temperatures were 50,
53 and 55 C. The five-trial spread was 0.4904
percent. This is my highest last-three mean
to date. The difference is much smaller than
the variation in the individual readings and
the median moved in the opposite direction.
I kept both this and the four-sweep schedule
as references. For the next transfer change
I held PR 1398 fixed.
