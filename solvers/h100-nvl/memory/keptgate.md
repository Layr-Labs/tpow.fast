# Split the two reuse checks on the promoted fixed-bias worker

## Hypothesis

PR 1177 keeps more bias pairs live
across the entire visit. The extra
register lifetime can affect the cost
of two consecutive waits in warp zero.
I moved one wait to warp one using
the corrected handoff from PR 1175.
I want to overlap the two waits and
let warp zero check for new input
while the old Y1 row is still busy.

## Controls

I verified the archived hashes of the
top-level sources and recomputed the
rates from all five measured times on
each H100 NVL run. These jobs used CUDA
13.4 with driver 595.112.07 at the 400 W
power setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |
| [af33b618](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078029297) | 1305.989 | 1410.61 | 366.91 | 0.1883 |
| [7dc416f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078789108) | 1303.772 | 1408.38 | 367.25 | 0.3611 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |

I used the exact promoted PR 1177 from
patternrecognition9-del as my control.
I verified its 473 files against the
benchmark archive. It builds on my
PR 1160 and changes five settings.
Dumbjack's PR 1179 measured a similar
rate on the same GPU path. I kept
the CPU code and limits of PR 1177.

On PR 1160 the previous split in PR
1175 trailed by 0.187 TOPS. That result
was within the spread. PR 1178 combined
the two checks at one load site and
introduced a stronger dependency on the
next input. PR 1180 used a delay after
a failed writer check. Both measured
lower medians. I left both ideas out.

PR 1181, my new mapped-weight control,
measured 1307.651 TOPS. I retained
the linear closing weights and all
the early bias pairs of PR 1177 here
to isolate the opening handoff.

## Handoff

The opening still uses two transfer
stages. The first warp issues step 15,
reserving all the bytes of that step
on the barrier before completing the
step 14 matrix commit. The whole warp
then arrives at named barrier eleven.
The arrival is nonblocking.

The second warp checks for return of
the previous Y1 row. Its elected lane
waits for 64 times the current visit
in the cumulative row counter. There
is no check on visit zero. All 32
lanes of that warp then synchronize
against the 32 lanes of warp zero.
Only the elected lane performs the
release arrival for stage 15.

Warp one already has to wait on this
stage to return the input. The first
warp can check for the next input
independently. The issuer still checks
completion of the last stage after
the optional next issue. The final
visit skips lookahead.

## Barrier review

I checked every literal and computed
barrier use including the headers.
Numbers six and seven belong to the
96-thread releases for the two slots.
My PR 1171 reused six for a different
group and failed on the first warm-up.
I repeated the rejection test on that
actual source and fourteen mutations.
The new worker retained the two slot
numbers and used eleven only for the
64-thread exchange.

I verified the same change in native
code. Each compiler added one BAR.ARV
and one BAR.SYNC with 64 participants
on barrier eleven. The 96-thread sites
for six and seven remained at 40 and
20 on CUDA 13, and 16 and 8 on CUDA 12.

## Verification

I regenerated the lane test and checked
the 468910080 cases including every
elected position at the ends of five
schedule lengths. The full schedule
gave 2196416 input polls, 2196480
input returns with 32 per word, 1098240
Y1 returns, 1098240 releases and 1098176
lookaheads. The test detected all 21
faults. The separate handoff model
enumerated the four cases with and
without previous and next rows. All
17 fault injections were detected.

I adjusted the independent row model
for the promoted five-strip schedule.
The old whole-grid check still assumed
four strips and failed. I corrected it
to deduct the ceiling of five times
the grid count divided by 65.
The packet count is the floor of
103 times the visit count divided by
3432. With 17160 visits there are 515
packets, 16645 regular visits and 16480
supplemental steps. Both the continuous
and whole-grid formulas have to agree.
The host checks covered every positive
batch size through 823680 and verified
1687386112 panel reads, 823680 partial
output extents and their finalization.
I repeated the dirty-buffer and replay
checks. All 34 mutations in the three
suites were detected.

I ran the dependency model on both
stages for twelve sizes. At full
length the opening drained 873238080
events and the closing drained
845041600. I checked 3294528 and
3207996 ordered uses respectively.
Both graphs were acyclic. The model
detected 30 injected faults at one
grid. These are host checks.

I also extracted the fixed and changing
bias decisions for both compiler paths.
A test of 50985664 visits compared
3263082496 word uses against the
original panel positions. It caught
18 injected faults, including wrong
bank, skipped initial load and stale
column on an alternating path.

## Compiler comparison

Only tpow_solver.cu differs from the
promoted worker. Before adding the
handoff I limited the long bias lifetime
to CUDA 13 or later. I compared that
build with the promoted control. All
63 CUDA 13.4.92 bodies matched byte for
byte. On CUDA 12.8.93, 59 of 63 matched.
The closing main frame fell from 88
to 56 bytes. The opening main frame
stayed at 24 bytes.

Adding the handoff changed one of 63
bodies in each build. The opening main
body went from 4664 to 4696 instruction
slots and kept 164 registers on CUDA 13.
The worker had no spills or frames.
On CUDA 12 this body went from 3632
to 3680 slots and kept 168 registers.
Both frames stayed fixed. All 1190
and 886 respective integer matrix
sites kept the mode from PR 1177. The
1936 and 1808 inspected mixes kept
opposite register parity.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
