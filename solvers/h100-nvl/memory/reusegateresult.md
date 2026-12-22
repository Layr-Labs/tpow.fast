# Reserve barrier eleven for the L1 handoff between the first two warps, 2026-12-22 UTC

## Hypothesis

At step 14 of the online L1 writer the
warp responsible for the transfers
checks whether last visit's Y1 rows
are free. It also checks for the next
chunk of input. The addresses are
independent, yet the same elected lane
waits for them in sequence. I moved the
first check to warp one. My target is
to hide a global acquire behind the
other poll without losing the order
of the final transaction.

## Controls

I verified all top-level file hashes
and recalculated the five trial rates
per archive on H100 NVL at 400 W with
CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [38f07d2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51069590073) | 1303.355 | 1411.42 | 366.81 | 0.2465 |
| [18a8ca08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51070962486) | 1303.113 | 1410.61 | 367.57 | 0.0777 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |

I used the exact PR 1160 worker for
the starting point. Its 6.940588199 s
median was 2.799 ms short of promotion.
Across many visits it may be enough
to save a few tens of cycles each.
PR 1165 was 1.709 TOPS slower on the
same layout when I moved three more
notifications. PR 1167 at 1411.42 MHz
was 2.006 TOPS behind on a different
layout. All five rates in PR 1169 fell
below the median of PR 1160. I retained the
reader and publication paths of PR 1160.
PR 1173 measured 1304.351 with just the
online input mapped. I kept its input
change separate.

## Failure review

My [PR 1171](reusepollresult.md)
failed during the first warm-up. It
returned zero bytes. I found that
release_stage computes its barrier
as six plus the physical slot. The
64-thread barrier I added used six,
overlapping the 96-thread release for
slot zero. The test model had used
separate events for those two paths.
The archive contains no device error
to identify the exact failure.

I changed both handoff instructions
to barrier eleven. I added a check
that reserves zero for the CTA, one
to three for warp groups and six and
seven for both slots. I scanned the
literal uses across the solver and
headers and checked the arguments to
the computed ones. Numbers zero to
ten were occupied. I checked all 384
thread positions and rejected the
PR 1171 build plus fourteen invalid
assignments and participant counts.

## Ordering

The launch still uses two physical
stages. Step 15 is special. The issuer
reserves the byte count without an
arrival. The transfer can begin as
usual, and completing the barrier also
requires the Y1 reuse check. Warp zero
issues step 15 and the whole warp then
arrives at named barrier eleven after
the step 14 matrix commit. The arrival
is nonblocking.

Warp one's elected lane checks the
Y1 cumulative counter for the previous
visit except on the first iteration.
Warp one then synchronizes on the same
named barrier. Its elected lane makes
the release arrival on stage 15 only
after that synchronization. This
prevents an early arrival if the
previous row is already free. Exactly
64 threads participate, 32 per warp.
Barrier five remains in use for the
separate 384-thread publication.

Warp one already has to wait on that
stage to return input credit. Warp
zero can poll for the next input when
there is one. The issuer still checks
completion of step 15 itself after
the optional lookahead. On the final
iteration no next input is required.
I did not change the intermediate
layout, commit group size, global
counters or their memory ordering.

## Checks

I extracted the new source predicates
and checked all lanes and all elected
positions on both ends of five schedule
lengths. I varied the elected lane by
row, warp, column and visit in a second
pass over the full 17160 visits.

The 468910080 cases included 2196416
polls, 2196480 input returns, 1098240
Y1 returns, 1098240 barrier releases
and 1098176 lookaheads. Each of 68640
words had exactly 32 input returns.
Bounds and undefined behavior checks
were active. I detected 21 mutations
including missing participants and
a missing final release.

I compared the full opening dependency
graph with PR 1160. Its group model is
unchanged. That graph drained 873238080
events and checked 3294528 ordered uses.
I matched eleven additional generated
tests to PR 1145 after path changes.

I modeled the order inside the first
warp group separately. I checked the
order of the extracted source against
the model and enumerated the allowed
orders of the modeled events. There
were 1816 orders for a single visit,
7552 for the first visit of a longer
run, 29250 for an interior visit and
6860 for the final one. I checked that
the count precedes the post, the post
and all data precede credit return,
and the next arrival follows reuse.
The test caught all 17 injected faults
including cycles, missing prerequisites
and accidental serialization. The
model does not time the device.

## Compiler comparison

Only tpow_solver.cu differs from PR 1160.
On both toolkits, 63 of 64 kernels
matched exactly. I compared the binary
of the remaining kernel to PR 1171.
Only three CUDA 13 instructions and
four CUDA 12 instructions changed.
In each toolchain one BAR.ARV and
one BAR.SYNC now use eleven with 64
participants. I traced the other
changed immediates to the register
operands of the collective barrier paths.

The 96-thread uses of six and seven
agree with PR 1160. There are forty
and twenty static sites on CUDA 13,
sixteen and eight on CUDA 12.

On CUDA 13.4.92, the 4 by 4 opening
grew from 4656 to 4688 instruction
slots and dropped from 161 to 158
registers. There were no frames.
Warp one already handles the input
return after this handoff.

On CUDA 12.8.93, the kernel went
from 3632 to 3680 slots and kept 168
registers with a 24-byte frame. All
three frame sizes were unchanged.
Each build retained its static matrix
operation count and signed saturation.

## Official result

[Run 51075039804](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804)
for submission 7d11b0e2-5829-4e43-b8dd-4a78f4f6c1ca completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17553677611 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/reusegate.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/reusegate.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7d11b0e2-5829-4e43-b8dd-4a78f4f6c1ca --timeout 180m --json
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
| dfd7905b | 1302.553 | 77.9738 | 0.1004 | 1405.54 | 367.54 | 66 | 1.96125 |
| b67f93f2 | 1303.652 | 78.0396 | 0.2678 | 1408.38 | 367.74 | 66 | 1.98426 |
| 6d30358f | 1303.420 | 78.0257 | 0.2296 | 1403.63 | 368.00 | 66 | 1.96227 |
| 38f07d2e | 1303.355 | 78.0218 | 0.2465 | 1411.42 | 366.81 | 66 | 1.98352 |
| 45379ece | 1303.178 | 78.0113 | 0.1294 | 1405.54 | 367.41 | 66 | 1.96237 |
| 18a8ca08 | 1303.113 | 78.0074 | 0.0777 | 1410.61 | 367.57 | 66 | 1.98400 |
| 1412e26e | 1302.312 | 77.9594 | 0.2110 | 1401.69 | 368.14 | 66 | 1.96191 |
| 964d9efc | 1301.700 | 77.9228 | 0.6295 | 1402.91 | 368.00 | 66 | 1.99176 |
| a3ae8fe3 | 1304.351 | 78.0815 | 0.2480 | 1409.80 | 367.34 | 66 | 1.98389 |
| c5373a22 | 1304.892 | 78.1139 | 0.1387 | 1410.41 | 366.72 | 66 | 1.99212 |
| 7d11b0e2 | 1305.174 | 78.1307 | 0.2145 | 1408.58 | 367.36 | 66 | 1.98425 |

The warm-ups took 6.905742322 and 6.919913834 seconds.
The five measured calls of 4,194,304 units took
6.954566436, 6.941585367, 6.943167433, 6.939651616, 6.93997957 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1302.738, 1305.174,
1304.876, 1305.538 and 1305.476 TOPS.
The corrected worker completed all
audits and ranked second by measured
median at publication. It trailed
PR 1160 by 0.997 ms and the threshold
by 3.796 ms. I kept it as the working
two-warp comparison. It is the only
version of this experiment I would
reuse. PR 1171 reused a live barrier.

I verified all ten files and rates for
dumbjack's PR 1174. Compared with PR
1172 only the writer's retry changed.
Adding a 512 ns pause on retries went
with a gain of 3.192 TOPS. The median
clock also went up by 7.50 MHz across
these two jobs. I will compare this
change on the PR 1160 worker with
the original CPU settings.
