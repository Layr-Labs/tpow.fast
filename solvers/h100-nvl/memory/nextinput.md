# Move the next layer two input request to the first warp of group one

## Hypothesis

PR 1198 gives one warp three jobs
near the end of layer two. It checks
for the next Y1, collects the credit
for step fourteen and requests the
next input. The middle group is
waiting for the last group to commit
step fifteen. I want to put part of
the first warp's work in this wait.

I moved one acquisition and one
transfer together. A long wait for
Y1 can still hold up the whole block.
There is no new credit and the
number of requests is unchanged.

## Measurements used

I recomputed all five official rates
on the H100 NVL at 400 W with
CUDA 13.4.92 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [03b831dd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51140547948) | 1304.886 | 1410.00 | 367.35 | 0.2084 |
| [66e92b8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51146711050) | 1305.546 | 1409.59 | 366.91 | 0.1169 |
| [446aad48](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160020469) | 1299.612 | 1408.38 | 368.64 | 0.6160 |

My PR 1238 used two issuers for
recurring requests. The extra waits
and control flow cost 2.517 TOPS
relative to PR 1198. PR 1245 moved
the collection of credits on some
steps. It measured 1.857 lower.
PR 1261 moved the second request
into conversion and lost 7.791.

I kept the collector in warp zero.
The second request stays after
conversion. All twelve warps keep
their existing arithmetic. This
test changes the boundary between
two visits for the three square
clusters reading Y1. It leaves the
first visit's initial request in
warp zero.

## Handoff on CUDA 13

After committing step fourteen,
the elected lane of warp four polls
the Y1 epoch if another visit exists.
It uses the original GPU acquire and
async proxy fence in that lane. Warp
four waits for group one's matrix
work to finish and contributes to
the join at barrier six. Warp zero
still waits on that join to release
slot zero. Group two can finish its
step fifteen before returning its
earlier slot as usual.

At the start of step fifteen the
same lane of warp four waits for
the empty generation at offset
sixteen from the start of the credit
array. That wait covers the previous
use of the alternating buffer.
Then it posts the new input transfer
and acquires its own current step.
On the final visit it still performs
the acquire. All other lanes use
the ordinary wait.

Group one joins group two on barrier
four before issuing step fifteen.
Group two only arrives there, so
it can continue to return its older
slot. Group one's first warp joins
barrier seven after its final matrix
wait. Warp zero must complete that
join before it asks for step one
of the next visit. This carries the
input acquisition across to the
following requests. No new named
barrier or shared storage is needed.
The separate early reader return
and both L1 input sweeps stay put.

## Native inspection

I compiled three expressions for
the same predicate. Selecting it
in a local variable or with a
conditional in the stage changed
other bodies in the binary. I
limited the new argument to the
last two explicit stages of the
square loop.

The square kernel went from 4664
to 4672 instruction slots. It still
uses 164 registers and has two more
R2UR instructions. The other 62
device functions match exactly.
The image retains 1190 plain matrix
instructions and 1936 mixes with
opposite operand parity. There are
no spills or C751 warnings.
All 63 bodies on CUDA 12.8.93 match
PR 1198 exactly.

I checked the warp selection in
the CUDA 13.4.92 binary. The thread
index masked by 0xffffffe0 compares
to 0x80 under the election predicate.
I found the acquire loop, proxy fence,
credit wait, next activation copy
and both waits on the last ready
word. Barrier four follows both
paths. The matrix group contains
eight operations before the arrival
and the join for slot one remains
after the drain.

## Checks

I compared the actual stage text
against the previous code and a
separate predicate implementation.
I covered 86016 predicate cases per
design across two compiler versions,
including the two control variants
that move the first layer or both.

The credit test covered 468910080
cases per design, varying elected
lanes, terminal visits and roles.
It caught all eighteen mutations
per design. The dependency model
checked the handoff back to the
original issuer and detected all
thirty faults tested at 264 visits.

For the submitted design a full
opening model traversed 873238080
nodes and 1495594960 edges. It
verified 1098176 acquisitions after
startup and 1098240 returns. The
16645-visit closing model traversed
845041600 nodes. Neither model
reported cycles or mismatches.
These models check ordering. Only
the ranked run measures latency.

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
