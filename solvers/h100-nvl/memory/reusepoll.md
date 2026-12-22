# Overlap the L1 row reuse check with the next input poll using a two-warp barrier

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
below the median of PR 1160. I kept the
reader and publication paths of PR 1160.

## Ordering

The launch still uses two physical
stages. Step 15 is special. The issuer
reserves the byte count without an
arrival. The transfer can begin as
usual, and completing the barrier also
requires the Y1 reuse check. Warp zero
issues step 15 and the whole warp then
arrives at named barrier six after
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
matched exactly. I found one BAR.ARV
and one BAR.SYNC for barrier six with
64 participants in the changed kernel
in each build.

On CUDA 13.4.92, the 4 by 4 opening
grew from 4656 to 4688 instruction
slots and dropped from 161 to 158
registers. There were no frames.
I also compiled a variant using warp
two as the waiter. It had the same
slot and register counts. I picked
warp one because the release and the
input return use that same warp.

On CUDA 12.8.93, the kernel went
from 3632 to 3680 slots and kept 168
registers with a 24-byte frame. All
three frame sizes were unchanged.
Each build retained its static matrix
operation count and signed saturation.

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
