# Poll the Y1 reuse word and the next input word together in the issuing warp

## Hypothesis

The elected transfer lane has two
independent global checks at step 14
of the L1 writer. It waits for the
previous Y1 row to be free and checks
when the next chunk of input becomes
available. With adjacent lanes in the
same warp a single load instruction
can check both counters. The cost is
a stronger ordering condition. I must
see the next input before completing
step 15 of the current visit.

## Evidence

I compared the top-level sources with
the public manifests. I recomputed
the medians from the five measured
trials for each H100 NVL run below.
The runs used CUDA 13.4 with driver
595.112.07 at the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [18a8ca08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51070962486) | 1303.113 | 1410.61 | 367.57 | 0.0777 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |

I used my PR 1160 source exactly as
the starting point. The paired L2 and
supplemental kernels of PR 1163 ran
1.164 TOPS below it. Moving more
notifications to warp one cost 9.102 ms
in PR 1165. PR 1173 changed only input
placement and measured 1304.351 TOPS.
I kept the dense input of PR 1160.

## Change

Only the online L1 writer changes.
The elected lane checks the next input
word. A shuffle with distance one picks
its neighbor to check the previous Y1
row. The target for the first lane is
two. The target for the second is 64
times the current zero-based visit.
The test for the first visit disables
the previous-row lane. The test for
the last visit disables the next-input
lane before forming that address.

Each active lane executes the same
GPU acquire load loop. A full-warp
synchronization follows both loads.
The issuer still executes the global
async proxy fence before using the
next input and still makes the release
arrival after reserving the transaction
count. This uses no additional named
barrier. My PR 1171 had a collision
between a named barrier and the
existing slot release.

The corrected [PR 1175](reusegateresult.md)
with a separate barrier measured
1305.174 TOPS. That result trailed
PR 1160 by 0.187 TOPS. The single-warp
path tests whether a shared load site
works better on this schedule.

Warp one keeps the same input returns
at steps 6 and 14. Warp zero still
checks for the second chunk at step 6.
After the optional issue of the next
step zero the issuer acquires the
completion of step 15 itself. The row
publisher, Y1 reader, closing path, CPU
settings and all math are unchanged.

## Dependencies

On the second chunk of visit i the
early input check is for the first
chunk of visit i plus one. That input
reuses the first chunk of visit i.
The return at step 6 must therefore
provide the credit for reuse before
the step 14 check can succeed. No
producer has to wait on the current
second chunk to write that first chunk.

I moved the graph edge from the next
input publication to step 15 ready
instead of the release of step 14.
The stage completion still precedes
that release. For each of the 64
writers I checked the exact word and
the required transfer, acquire and use
order on every visit. I checked twelve
sizes from 34 to 17160. All drained.
At full size the graph had 873238080
events and 1495594960 edges. I checked
3294528 ordered uses. All thirty
injected faults at one grid triggered
a cycle or a mismatch.

## Lane checks

I extracted the predicates, addresses
and load loop. I modeled a failed poll
one below target and a second load at
or above the target. I checked every
thread with all elected positions at
both ends of five schedule lengths.
On the full schedule I varied the
elected lane by row, visit and column
and checked its neighbor on every
step 14.

The 471106560 cases included 2196416
polls for input, 2196480 input returns,
1098240 Y1 returns, 1098240 arrivals
and 1098176 lookaheads. The 68640
words each had 32 returns. I detected
26 mutations under bounds and undefined
behavior checks. I also matched eleven
other generated tests against PR 1145.
These checks cannot establish runtime
on an H100.

## Compiler comparison

The CUDA 13.4.92 main opening went
from 4656 to 4648 instruction slots
and from 161 to 158 registers. There
was no stack. All other 63 bodies
matched PR 1160 byte for byte. I saw
one SHFL.BFLY at distance one and a
single strong global load site before
warp synchronization, the proxy fence
and the stage arrival. All 1190 static
integer matrix sites kept saturation.

On CUDA 12.8.93, the first build with
paired loads grew the main opening
frame from 24 to 40 bytes. Reducing
the prefetched bias and changing the
descriptor calculation separately left
40 bytes. A different loop shape and
a build using two fixed lanes each
used 32. I kept the original two polls
on CUDA 12. I compared the code for
each compiler branch with its control
and verified all 64 CUDA 12 kernel
bodies against PR 1160 and all 64
CUDA 13 bodies against the initial
paired load build.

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
