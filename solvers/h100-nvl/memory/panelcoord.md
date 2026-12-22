# Select whole closing weight panels with one tensor coordinate

## Hypothesis

Try to reduce address work on
the critical path of each W3 and
W4 refill. Each source needs the
start of a 32 KiB panel. A 3D
map can accept its serial number
directly. Keep the early split
of PR 1209 for the final W4 panel.
Measure whether this approach
helps the whole worker.

## Controls

I recomputed all five official
rates for each entry on the
400 W H100 NVL with CUDA 13.4
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [c7264430](https://github.com/Layr-Labs/tpow.fast/actions/runs/51151818388) | 1304.708 | 1405.34 | 367.36 | 0.7407 |
| [1de4b2ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51154058952) | 1305.654 | 1410.41 | 367.50 | 0.3256 |

PR 1229 from toufic0710 used a
2D map. PR 1237 retained it and
changed the packing selectors.
Their final three trials averaged
1306.416 and 1309.202. The first
trial of PR 1237 started cooler.
The selector change in my PR 1239
did not repeat the improvement
on the three-source schedule.

My PR 1209 averaged 1307.292 on
its last three trials. I retained
its allocation and gates. PR 1254
saved 402 MiB but averaged 1306.017
on those three trials.

## Tensor map

Only tpow_solver.cu differs from
PR 1209. I adapted the linear
weight map from PR 1229 and used
a dimension for complete panels.
W4 immediately follows W3. The
encoder checks that relationship.

A row contains 256 words of
eight bytes. Sixteen rows occupy
one panel. The full view contains
1024 panels. The two byte strides
are 2048 and 32768. The load
selects a box of 256 by 16 by
one starting at (0, 0, b).

For a panel p and column c, b
equals 16p + c for W3. W4 adds
512. Multiplying by the outer
stride gives exactly the previous
offset in bytes. No extra swizzle,
interleave or transformation is
applied. The copy keeps the
original destination, barrier,
multicast mask and cache policy.

The square closing block still
takes a separate path at step
fifteen on W4. The three early
senders issue 12, 12 and 8 KiB.
The last sender for X issues
12 KiB. The lower portion keeps
its two weight senders. The
high completion still accounts
for 45056 bytes and the remainder
for 69632. Both W panels stay
resident across the turn.

## Host verification

I extracted the map parameters,
block formula, weight issue
expressions and destination masks.
A host model replaced the PTX
calls and compared to byte offsets
computed independently. Every
word in all 1024 panels was checked.
I tested both layers, both visit
parities, every column and all
three cluster sizes in their
respective paths over 34 visits.

This deliberately covers a
superset of ordinary requests,
including the step handled by the
special split. It tests 76480
requests, 214144 destinations
and 7017070592 destination bytes.
I checked the two retained slots
on every reuse. Twelve injected
faults were caught per shape.

I also checked two planes of eight
rows and four planes of four rows
with their respective strides.
The split transfer program matched
PR 1209 byte for byte. It covers
1065280 receiver visits. The
separate split graph ordered 45056
events with 64 early and 80 later
reverse edges per cluster. It
caught all five injected faults.

I regenerated coverage, dirty
buffer, address walk, schedule,
credit, D4, bias and row graph
tests. These match the previously
checked controls after the same
route and path normalization.

## Native inspection

I compiled the original 2D
alternative and the three 3D
forms. On CUDA 13.4.92, compared
with PR 1209, only the three
closing bodies change. I accounted
for the added tensor argument
when matching the three symbols.

| Cluster | PR 1209 slots | New slots | Registers | 3D loads |
|---|---:|---:|---:|---:|
| 4 by 4 | 3776 | 3736 | 168 | 17 |
| 4 by 2 | 2136 | 2112 | 155 | 11 |
| 1 by 2 | 4896 | 5008 | 160 | 46 |

The square worker retains all
twenty 2D activation loads. The
new 3D loads use multicast on
both larger clusters. The 2D
alternative takes 3712 slots in
the square worker but requires
a row coordinate scaled by 16.
The choice here tests the direct
coordinate. Slot counts alone
cannot measure the refill cost.

The build has 1190 plain matrix
instructions and all 1936 counted
mixes at opposite source parity.
There are no frames or spills.
On CUDA 12.8.93 all 63 bodies
match PR 1209 with the original
24 and 56 byte frames.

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
