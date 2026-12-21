# Begin the regular fourth layer when fourteen column tiles are ready

## Why split publication

The older role trace reported in e0037b79 put the four
regular L3 side pairs at 85.052 ms with no reported wait.
They own columns 14 and 15 on each row. The main and
middle L3 groups owning the first fourteen columns had
several milliseconds of slack, and the L4 main group
spent 0.840 ms waiting. These are measurements from a
different build and a shorter bundle. The present build
uses 32 grids. The question is whether a late pair can
still stall the entire fourth layer.

I keep the assignment of rows, columns and work unchanged.
I move the first use of the last two columns into the
middle of a visit, then allow an earlier start when all
the other columns are ready. There are no extra buffers,
no new producer atomics and no extra copies. The price
is one additional counter acquisition per regular L4
block per visit. If the side producers limit sustained
throughput, or have no significant delay, the earlier
start may not cover that cost.

## Controls

I use [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
combined with the persistent weight ordering of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I matched the ten solver
sources to the archived manifests of 327415e6 and
79313c3c. Here are the two official 400 W H100 NVL
controls with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |

The half percent rule at 1299.391 requires a median near
6937.79 ms or better. Against the faster control that
means saving 30.1 ms across the call. If concentrated in
the closing pair this is roughly 0.9 percent of its time.
Earlier eligibility can absorb temporary waits. It cannot
raise the rate at which a saturated side pair runs.

## Counter and copy order

For each regular row the twelve main columns and two
middle columns have three writers each. Each of these
42 writers adds eight after its usual group barrier.
The six side writers each add one. All adds retain GPU
release order and all counter reads retain GPU acquire
order. The last row uses the same weights in the drain.
The counter starts at zero as before.

Even if all six side writers finish first, 41 of the
other writers can bring the count to at most 334. It
takes all 42 to reach 336, and all 48 to reach 342.
There is no carry into the upper field from the six
side arrivals. The same elected lane that issues the
copies acquires 336 at the usual cold or lookahead
site. It acquires 342 after committing step four,
before it can issue the copy for step six. Both waits
explicitly select the async proxy fence in pipe_wait_ge.
The authorization for overwriting a row still needs
all sixteen consumer completions after their last
transfer. Supplemental counts, opening counts and
the opposite placement use their previous protocol.

The regular consumer now selects panel pairs with
a constant XOR of eight on the pair index for both
operands. On even visits this puts the side columns
at steps six and seven, and on odd visits at steps
eight and nine. The first six copies always read
columns covered by the first threshold. The parity
change still exchanges steps fourteen and fifteen
with zero and one in the same slots. The two panels
inside each step retain their previous order. Each
visit covers all 4096 terms once. Even at 16384 per
term in absolute value, any partial sum plus the
initial offset is within signed 32-bit range. No
saturating operation can change the sum.

## Checks before timing

I exhausted the 301 pairs of completed writer counts.
Their multiplicities cover all 2^48 writer subsets.
A host check using the solver transfer helper verified
131104 regular steps, 262208 panel uses, 32772 retained
panels and 540928 row indices across the bundle sizes
one through 32. Six injected threshold, order, reuse
and timing errors all failed as intended.

I separated the side and earlier publication events
in the dependency graph. Its edges enforce the two
waits before their first possible dependent requests,
including the next cold step after a lookahead. Both
layer pairs at one and eight grids admitted complete
topological orderings. At eight grids the closing
graph had 104079360 events and 181839578 edges.
Fourteen negative cases produced count errors or
cycles. The model checks dependencies and cannot
establish hardware progress or elapsed time.

A host evaluation traversed the new L4 panel order
on alternating rows. It matched eight standard digests,
six activation prefixes, three further Rust reference
digests and a 512-unit regression. The independent
admission check passed 73101 cases.

Only the regular four-by-four and four-by-two closing
kernels differed in their machine code from the controls.
The routed kernel grew from 3424 to 3480 instruction
slots and from 162 to 163 registers on CUDA 13.4.92.
On CUDA 12.8.93 it grew from 3144 to 3184 slots while
staying at 163 registers. Both builds showed zero stack
and local storage across all 55 bodies. I checked the
native waits on both toolchains. Three static checks of
336 and one of 342 each used a strong GPU load and a
FENCE.VIEW.ASYNC.G on success before any bulk copy.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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
