# Use the 256-thread step 15 gate to join the upper reads before loading W5

## Question

My PR 1198 brought the gate for
the first warpgroup forward to
just after the last group finishes
reading the upper half of the
last activation. That group had
a private rendezvous followed by
a one-way signal to the first group.
This uses a single rendezvous to
do both jobs. It saves one barrier
but can delay W5 if group zero is
late in issuing the next request.

## Comparisons

These are my recomputations from
the five timed trials in each
linked run on the 400 W H100 NVL,
driver 595.112.07, CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |

I used the seven early pairs from
PR 1365 as the control because the
exchange and the bias conversion
affect the end of the same visit.
Its last three rates averaged
1307.304 and the corresponding
average in PR 1348 was 1307.511.
The spread on either is large
compared with the difference.

## Ordering

Only the routed square closing
path on CUDA 13 changes. The two
128-thread groups use the same
barrier identifier and count. The
middle group uses gate four. It
does not participate in ten.

The last group commits both parts
of step 15 and signals gate nine.
After waiting for step 14 it
participates in the return of
that stage. It then waits for
the upper read of step 15 to
complete. All four of its warps
must reach gate ten before thread
256 can reuse those eight KiB.

Group zero needs the step 14
return before requesting step
zero of the next visit. That
return precedes the new join.
On the final visit there is no
next request. Group zero signals
gate four to the middle group
after committing step 14. It
begins step 15 after gate ten.
The last group still waits
for the lower part to complete
before the projection and
acquires the W5 transaction
before using those weights.

The end-of-visit credit and the
barrier five handoff for partial
sums are unchanged. Neither the
address calculation nor any
arithmetic depends on elapsed time.

## Checks

I compared all ten files against
PR 1365, checking the replacement
block exactly. I extended the
closing schedule model with nodes
for the upper read, joint gate,
and W5 post. I checked the new
order at each square position,
including the next request except
on the final visit. The model
covers the ordering constraints.
It cannot measure hardware stalls.

At 34, 264, 265, 521, 1056 and
17160 inputs the positive models
had zero cycles or mismatches.
At 17160 the model has 16645
regular visits per square worker,
1065280 joined gates, 849302720
nodes and 1500745178 edges. I
checked 1864032 ownership edges.
All 28 negative cases at 264
were detected, including nine
reversals of the new dependencies.

On CUDA 13.4.92 the other 63 of
64 kernel bodies match PR 1365.
The square closing worker is
still 3792 slots with 168 registers
and no frame or spills. I counted
1190 plain INT8 matrix instructions
in the image and opposite register
parity on 1936 of 1940 mixes.

In that worker the two gate ten
waits appear at slots 2920 and
2988. The W5 arm and copy are at
2994 and 3005. The final matrix
wait for layer four is at 3019,
the W5 acquisition at 3191, the
projection drain at 3323 and the
release at 3328. I checked all
eight reductions before the last
barrier five arrival, the exchange
before the packed store and the
join before the credit. My checks
caught 13 assembly mutations.

On CUDA 12.8.93 all 63 bodies
are unchanged from PR 1365.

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
