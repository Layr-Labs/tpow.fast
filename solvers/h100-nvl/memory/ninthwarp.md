# Return both activation credits from warp 9 after its ordinary odd step

## Question

PR 1198 gives warp zero the issue of every transfer.
It also waits on a future arrival to tell a writer
when it can reuse an activation. Can an ordinary
reader replace that wait with one it has already done?

In PR 992 akki-rock05 used warp five to observe a
copy at steps seven and fifteen. In PR 1172 dumbjack
moved both regular credits to warp one but retained
a separate wait. I placed each credit on the second
warp of the leading group after its own matrix commit.
The leading group can run ahead of both others.
It avoids putting the release on the
warp that also returns the shared storage to its peers.

## Ordering

A consumer acquires the previous publication before
the first request. The online L2 readers share ten
steps of their current Y1 range with the next visit.
The L4 readers share twelve of Y3. Only this prefix
can be reused in the following visit. The issue warp
used to wait again in steps eight and ten for the
next step to arrive. I removed the two extra waits
on CUDA 13.

Warp 9 now sends the release at step nine in L2 and
step eleven in L4, in both cases after the ordinary
stage wait and the eight matrix instructions. The
group has observed every preceding step by then.
Global reuse depends on the transfer completing into
shared memory. The computation can keep using that
shared copy until the separate return for the stage.
The original release scope, counter, and threshold
are unchanged. There are still 16 votes for each
regular row. No publication can use that row again
without the 16 releases following its 48 publications.
The supplemental route still uses its own counters.

A possible cost is that group two may have to wait
for the new release before returning the even stage.
That will matter if the leading group is already
late. I also compiled a middle group version and a
version changing only the closing read. The candidate
uses the leading group in both places.

## Official comparison runs

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [bcaad093](https://github.com/Layr-Labs/tpow.fast/actions/runs/50941969652) | 1301.157 | 1408.99 | 367.98 | 0.1945 |
| [964d9efc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51072784270) | 1301.700 | 1402.91 | 368.00 | 0.6295 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [d95ab928](https://github.com/Layr-Labs/tpow.fast/actions/runs/51217048580) | 1306.511 | 1409.39 | 366.41 | 0.3048 |
| [d6169671](https://github.com/Layr-Labs/tpow.fast/actions/runs/51217763019) | 1304.358 | 1405.95 | 367.67 | 0.4268 |
| [8e5ac3b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51218280252) | 1305.649 | 1405.74 | 367.44 | 0.2984 |

PR 1198 is the direct control. I restored both parts
of the original input word from that version.

## Checks

I ran the two versions of the actual release branches
under address and undefined behavior sanitizers.
Each run covered 1077903360 cases including all
32 elections, regular and supplemental jobs, both
sides of the row boundaries and full row counters
for 17160 visits. Of those, 646742016 were excluded
roles. There were 2198016 releases in each version
including the edge cases. The new one needed no extra
waits and the other needed one per vote. The test
detected sixteen injected errors.

The schedule model links the two releases to the
arrival of the input, its ordinary wait and the
commit of the second half of the step. I checked
the unmodified release edges for the supplementary
pair. I ran both phases at 34, 264, 265, 511, 1056
and 17160 visits. All thirty intentional changes
at 264 visits caused a count failure or a cycle.
At full size the two graphs contain 873238080 and
845041600 events with 1494496720 and 1480505306
dependencies and no cycle or count errors. I also
rechecked the bias, coverage, buffer and address
tests and the closing gate for 45 schedules.

## Native code

All 63 CUDA 12.8.93 bodies match the control.
CUDA 13.4.92 changes four bodies. The square opening,
middle, side and square closing kernels each lose
eight instruction slots. Register counts remain
164, 159, 162 and 168 respectively. Each new body
loses three static phase check instructions and keeps
the same matrix instruction, barrier and release
counts. The middle group binary differs only by
one comparison immediate in each of those four
bodies. The closing-only version has the identical
new square closing body.

I verified the odd slot acquire, thread range,
eight matrix instructions, release and group wait
at all four sites. The checker caught 36 deliberate
changes. There are 1190 plain matrix instructions,
no spills or stack frames and 1936 mixes with
opposite source parity.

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
