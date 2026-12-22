# Pause only on a failed Y1 writer poll with the original PR 1160 reader schedule

## Hypothesis

A producer that reaches the next Y1
row before the previous readers return
their credits can repeat a global
acquire many times. A pause after a
failed poll may reduce competition
with the readers for the same cache
line. A pause after an almost complete
wait can instead leave the writer idle.
The first check must stay immediate.

## Public comparisons

I compared the top-level sources with
their manifests and recomputed each
median using the five timed trials.
All runs below used an H100 NVL at the
400 W setting with CUDA 13.4 and driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [964d9efc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51072784270) | 1301.700 | 1402.91 | 368.00 | 0.6295 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [c5373a22](https://github.com/Layr-Labs/tpow.fast/actions/runs/51074290988) | 1304.892 | 1410.41 | 366.72 | 0.1387 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |

PR 1172 used the additional reader and
publisher assignments from PR 1165.
The GPU paths matched after excluding
a comment. The CPU target and cap went
from 1.988 and 1.997 to 1.996 and 1.999.
PR 1172 also moved the packed CPU
launch forward in the branch that
overlaps the first batch.

I checked all ten source files from
PR 1174 against PR 1172. The only
difference was a two-line insertion
in the Y1 wait. With the new delay
the median rose by 3.192 TOPS, the
spread fell by 0.4908 percentage
points and the median frequency rose
by 7.50 MHz. The fastest trial of the
lower-scoring entry exceeded either
median. These two runs alone cannot
separate the wait policy from the
clock variation.

I used my PR 1160 as the control for
this experiment. Its median exceeded
both results. PR 1175 used an extra
warp for the reuse check. It trailed
the control by 0.187 TOPS. I retained
the original ownership for this test.
I also checked the single-warp paired
load in PR 1178. That version took
another 1.971 ms over PR 1175.

While preparing this comparison I
verified all 473 files of the newly
promoted PR 1177. Its median of
1306.368 TOPS beat PR 1160 by 1.007.
It keeps fixed bias pairs in registers,
changes the distribution of four-row
strips, uses linear closing weights,
disables the existing retry delay and
uses the other integer multiply mode.
I staged on that revision. I retained
the PR 1160 settings in this test to
isolate the writer delay. In particular
the PR 1177 delay setting of zero would
remove the new instructions.

## Change

Only tpow_solver.cu differs from PR
1160. The two inserted lines are from
dumbjack in PR 1174. I compared the
resulting function byte for byte with
that source.

The online writer calls the helper
at step 14 only on visits after the
first. On visit i it needs 64i credits
in the word for its row. If the count
is too low the issuer requests a 512 ns
pause before checking again. Each check
retains the GPU acquire. The elected
lane still arrives on the reuse barrier
after reaching the target. No new
participant or barrier is required.

The reader checks for 64i plus 48.
It keeps its original loop with no
pause and its proxy fence after the
last load. The final step acquisition
by the transfer issuer remains in both
online layers. The CPU target and cap
stay at 1.988 and 1.997. I retained
the dense input, mapped weights and
original closing schedule.

## Retry checks

I extracted the helper and modeled
each acquire, delay and fence. The
test requires the correct row word on
every read. It checks that each writer
delay follows one failed load and
precedes the next acquire. It also
checks that the reader fence occurs
once and only after success.

I covered all 17159 writer waits and
17160 reader waits for all four rows.
I used every combination of zero to
sixteen initial failures and a final
value zero to sixteen above target.
The 39672764 cases took 357054876
loads, 158686432 delay requests and
19836960 proxy fences. The bounds and
undefined behavior checks caught ten
injected faults including wrong row,
wrong target, missing fence and an
extra delay on a read.

I regenerated and compared eleven
host test sources with PR 1145. The
opening graph and individual credit
tests matched PR 1160. That graph
drained 873238080 events with 1495594960
edges for 17160 visits and checked
3294528 ordered buffer uses. The model
does not measure how long a hardware
pause lasts.

## Compiler check

On each toolkit 63 of 64 bodies matched
PR 1160 byte for byte. The main online
opening gained one NANOSLEEP 0x200
site. CUDA 13.4.92 retained 4656 slots,
161 registers, no frame and all 1190
saturating integer matrix sites across
the worker. All 1936 inspected mixes
used opposite register parity.

CUDA 12.8.93 kept the 3632 slots, 168
registers and 24-byte frame in this
body. Total frame sizes stayed at 128
bytes. All 886 integer matrix sites
kept saturation and 1808 mixes kept
opposite parity.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
