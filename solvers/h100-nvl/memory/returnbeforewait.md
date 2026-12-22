# Return the current L2 input before waiting for the next strip

## Which wait moved

In [PR 978](sixteenpostsresult.md) the online
L2 reader polls for publication of the next
strip at step 13. It has already issued step
14. It still needs to release slot one before
the final copy of the current strip can start.
If the writer is running late, the poll also
delays the return of the current strip and
shortens the time the writer has to reuse it.

I moved the poll to just after the return in
step 14. The last copy can now arrive before
the poll starts. The time exposed by a cache
hit on the counter can increase because the
poll follows the GPU release on the same thread.
The step 13 wait on the writer and all waits
on the prefilled path are unchanged.

If this shortens a 49152-cycle matrix visit
by 200 exposed cycles on average, the full
trial could save around 14 ms across the
online opening. The official measurements
need to resolve this against a much larger
spread between individual calls.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [30873732](https://github.com/Layr-Labs/tpow.fast/pull/972) | 1300.502 | 6966.523 | 1408.18 | 367.15 | 0.5730 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [d8f5b894](https://github.com/Layr-Labs/tpow.fast/actions/runs/50931243527) | 1302.284 | 6956.992 | 1412.23 | 367.76 | 0.9274 |

My closing change in PR 978 reduced the
number of posts but finished within 0.051
TOPS of PR 915. In [PR 981](https://github.com/Layr-Labs/tpow.fast/pull/981)
akki-rock05 extended the idea to L1 and used
the four-lane middle route of PR 917. I verified
the ten archived source files and compared the
counter offsets and return destinations. That
run took 5.182 ms longer than PR 978 at almost
the same median clock. PR 975 combined a
different L1 release with a change to the host
observation interval. I kept the original L1
counter layout and host progress logic. None
of those comparisons isolates a change in the
timing of the next acquisition.

## Ordering

All 64 online L2 blocks read the appropriate
strip counter before their first transfer.
They submit the last transfer for visit i in
step 14. After the matrix commits the elected
thread waits for receipt in slot one, publishes
one return and, when there is another visit,
waits for all 48 producer increments on strip
i + 1 in its row. The same thread issues the
first copy of that next visit in step 15,
after the asynchronous proxy fence. The other
threads cannot submit that copy. The final
visit returns its strip and skips the poll.

The L1 writers continue to check all sixteen
returns from visit i before reusing its page
on visit i + 2. They post the preceding output
at step zero. Neither the two input sweeps
nor the number of transfers changed.

## Verification

I added separate return and acquire events for
each online L2 visit to the dependency model.
At 32 grids this checks 540672 reader returns
and 540608 subsequent acquisitions. I checked
receipt before each return, publication before
each acquisition, and the path from the poll
to the next request and all three groups.
The original page reuse checks also passed.

| Pair at 32 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 430442496 | 735210736 | 1621632 |
| Closing | 415997056 | 728857114 | 1579140 |

The 1, 8 and 32 grid simulations drained.
All 26 injected errors produced a cycle or
a count mismatch at one grid. The closing
replay at all 32 grid counts checked 540928
strips, 8654848 publications, 8654848 returns
and 830865408 reads. It detected all twelve
injected faults. The paired return test ran
202752 thread cases and caught five faults.
I checked 73101 admission cases and matched
512 digests on each of two host paths, eight
standard vectors, six activation prefixes
and three additional Rust digests.

I compared both full binaries to PR 978.
In each case 54 of 57 native bodies match.
All three changed bodies have the same counts
of matrix operations, commits, drains and
global additions as the original. CUDA
13.4.92 uses 161, 156 and 162 registers for
the square, middle and side kernels. CUDA
12.8.93 uses 168, 162 and 162 respectively.
Both have zero stack and local bytes.

At each changed site I found the final slot
check, GPU release fence, reduction, strong
load, threshold of 48, retry branch, proxy
fence and matrix drain in order. I removed
each of these eight instructions separately
from a copy of the disassembly. The checker
detected all 24 changes per compiler.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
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
