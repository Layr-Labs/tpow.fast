# Use the two possible ring phases for later activation requests

## Hypothesis

I inspected the actual CUDA 13
instructions around step fifteen.
The elected lane issues step zero
of the next visit after a bounds
check. The generic copy function
still contains code to acquire the
very first input and load the first
weight. That arm is unreachable in
this call. It adds instructions for
checking the visit and may affect
scheduling across the empty wait.

I want to remove the redundant
tests from the live path. The
first transfer of the entire loop
remains separate. I kept identical
addresses, requests and barriers.

## Controls

I checked the archives and recomputed
all five rates on the 400 W H100 NVL
with driver 595.112.07 and CUDA
13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [03b831dd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51140547948) | 1304.886 | 1410.00 | 367.35 | 0.2084 |
| [446aad48](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160020469) | 1299.612 | 1408.38 | 368.64 | 0.6160 |
| [07c1a452](https://github.com/Layr-Labs/tpow.fast/actions/runs/51175569048) | 1303.009 | 1405.34 | 367.44 | 0.5215 |
| [b8363a7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177111952) | 1300.077 | 1405.74 | 367.74 | 0.6324 |

PR 1238 had an extra warp for
transfers and PR 1261 moved the
second request. I restored the
original scheduling of both. PR
1282 removed 336 instruction slots
by changing the weight layout. The
last three trials averaged 1301.516.
I reverted that change. I keep
PR 1198 as the control. Moving the
request to warp four in PR 1284
lost 7.326 TOPS. I retained warp
zero for this experiment.

## Why the shorter index works

In the two-sweep opening there are
three facts about the call to issue
step zero.

1. Its visit j is iter plus one.
   It is a later visit even on the
   first loop iteration. The actual
   bounds check uses j.
2. The L1 source is the fixed
   input ring. Its K panel is zero
   for even j and twelve for odd j.
   L2 reads a pair of overlapping
   Y1 pages. Its K panel is zero or
   twenty-eight. The Y1 shift uses
   the same parity bit. The two
   weights left in shared memory
   are from step fourteen of the
   preceding visit. Their physical
   K indices always match.
3. No new bias or weight transfer
   occurs here. The expected count
   is two 24 KiB activation panels.
   The empty word is always at
   offset sixteen and parity one.

The two arguments 2 and 3 therefore
represent all later calls at this
point. I used 2 OR the low bit of j.
Only the argument to the inlined
copy changes. The epoch numbers,
publication positions, total count
and output indices still use the
full visit. The first request uses
zero as before. The separate opening
pass retains the full index. The
side path preserves a full index
for any supplemental role.

## Native results

I compared square-only and combined
versions. The combined version keeps
the same square change and covers
the narrow groups as well. Each
affected body uses the original
register count.

| Body | Before | After | Registers | Removed weight sites |
|---|---:|---:|---:|---:|
| Square | 4664 | 4560 | 164 | 2 |
| Middle | 1736 | 1688 | 159 | 1 |
| Side with embedding | 8080 | 8016 | 162 | 2 |

These are static slots. The three
functions together have seven fewer
strong global loads and four fewer
global async fences in the image.
The runtime transfer counts are the
same. The live epoch acquire still
precedes the empty wait. This is a
small change on the executed path.
Only an official run can establish
the timing effect.

The other sixty functions match
the control exactly. All 1190 plain
matrix instructions and 1936 mixes
with opposite argument parity
remain. No stack, local storage or
C751 warning appeared on CUDA 13.
On CUDA 12.8.93 all 63 bodies
match PR 1198 exactly.

## Verification

I extracted the request logic, the
two calls, the route and the address
expressions. I compared the real
visit and the reduced index against
one another and an independent
calculation. This covered each of
128 block roles over 17159 transitions
and two additional index boundaries.
I checked 2196608 requests per
design including both boundaries.
Each test detected fourteen changes
to the phase, address, count, mask,
wait, flags or slot.

The dependency and bias model inputs
still match PR 1198. The 45 final
gate tests also passed with all 51
faults detected.

I also ran 468910080 credit cases
per version. They checked the early
returns and that the issuer has
its own final wait. All eighteen
deliberate faults were caught.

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
