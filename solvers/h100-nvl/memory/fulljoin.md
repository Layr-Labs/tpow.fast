# Carry the CPU suffix join through the last full GPU batch at 66 grids

## Reason for the change

Two 66-grid runs by 0xChqrles recorded 1.59246 and 1.59217
peak CPU cores. Both were low compared to the nearby
65-grid controls at about 1.98. Their note on PR 1366
identified the short remainder case. The host already has
a join event on the partial prefinal batch. I found that
the scheduling loop can go straight from a full batch to
the join without ever visiting the path that sets the event.

I am testing that missing case. The timing question is
whether the savings from one fewer partially populated
batch can survive once the CPU producer has the same
opportunity to finish its work. I kept the ten-pair
exchange kernel of my PR 1376 and the original ten-pair
opening. PR 1379 gave no evidence for raising the opening
count to thirteen.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [e8b691a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51234423007) | 1304.829 | 1406.96 | 367.60 | 0.2318 |
| [8f330f6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51235099117) | 1306.528 | 1408.58 | 366.87 | 0.3442 |
| [754faccf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236219872) | 1303.401 | 1408.58 | 367.48 | 0.3756 |
| [f04a260a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236888789) | 1304.391 | 1405.34 | 367.32 | 0.5044 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [acf5446e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51242162912) | 1306.177 | 1409.80 | 366.99 | 0.1797 |

All values in this table are previous official measurements.
A difference in CPU time alone does not quantify the loss.
At most the change can recover the work the CPU would
produce during that interval and move some work off the
last GPU grid. Differences in clocks and run order can
be larger than this effect.

## Where the last full batch goes

A grid is 12,672 units. A full batch now contains 836,352.
For example, 4,194,304 units leave 12,544 after five such
batches, before allowing for the CPU suffix. With 65 grids,
five batches leave 75,904. In that case the host usually
sends the safe whole grids as a partial batch and records
the existing pre_tail_l4 event. In the 66-grid case the
old loop could ask the CPU producer to stop soon after
enqueuing the last full batch. It only had to finish
draining the previous output first.

I test the remaining count at run time, after the normal
safe grid calculation. The change needs a running CPU
producer, a full current batch, a strictly positive
remainder no larger than one grid, no outstanding deferred
digest and the active split graphs. This is a general test
on the stream length. There is no change to how many units
the CPU can claim or to its budget, hardware selection,
work granularity, result format or allocation.

The full opening graph consumes no previous partial.
I use the closing graph that leaves the digest to its
caller. After that graph has launched, I record the
existing event on the same stream and launch the ordinary
digest immediately. There is no cross-stream dependency
on the CPU's answer for this digest. The buffer index,
clear width and packed prefix are those of this full
batch. The event precedes the digest. The normal
completion event still follows the digest.

The following iteration has at most a grid left. It
observes the recorded event before joining the existing CPU
workers. The completed suffix is clipped to the remaining
range, so the GPU prefix and CPU suffix meet exactly, even
when a short remainder is all covered. The loop drains
the last pending output before emitting that suffix. The
ordinary partial prefinal graph, failed admission replay,
direct launches and deferred consumption keep their
previous roles. The old condition for deferring the next
digest cannot hold here. It would require over two full
batches plus the host capacity left.

## Checks on the end of the stream

I extracted the scheduling loop and dispatch branches into
a C++ test with modeled graphs, events, slots, CPU progress
and completion. I compared the scheduled ranges against
a contiguous prefix and a clipped suffix. The event model
requires a full opening, a closing without the digest,
one record, the digest with the right padded and packed
counts, then exactly one synchronization before the join.
I checked the all-CPU remainder too. The model ran with
address and undefined behavior sanitizers.

| Grids | Cases | Full joins | Total join events |
|---:|---:|---:|---:|
| 66 | 3317374 | 240984 | 2270289 |
| 65 | 3279358 | 240966 | 2244996 |
| 55 | 2899198 | 241102 | 1990966 |
| 67 | 3355390 | 240914 | 2295692 |

All 16 deliberate errors were detected at each size,
including an early or missing record, the wrong graph
choice, wrong slot, a missed synchronization, a shifted
first unit, incorrect packed length and boundary errors
on either side of one grid. This test checks host decisions
and modeled stream order. Actual graph execution still
requires a GPU.

## Checks on the changed dimensions

Each full opening has 17,424 visits. The closing has
16,901 regular visits and 523 supplemental packets. Five
packets move to the regular path as in PR 1376. My host
dependency test covered 891,133,056 nodes in the opening
and 862,364,992 in the closing for this size. Neither graph
had a cycle or token mismatch. I also ran short and partial
lengths, with 28 deliberate scheduling errors at 264
visits. The projection ring index and value model covered
1,802,936 units and detected 22 deliberate errors under
sanitizers. It checked the ordinary and deferred reads,
the final unconverted strips and the supplemental range.

Against PR 1376, CUDA 13.4.92 changes nine of 64 native
bodies because the dimensions enter device addressing.
The active square opening stays at 164 registers and 4664
slots. The square closing stays at 168 and 3792. I found
1190 plain integer matrix instructions, no stack frames
and 1936 of 1940 checked multiply-adds with opposite input
parity. The exchange, closing bias loads, six early L4
pairs and release before the W5 request retain their
ordering. CUDA 12.8.93 retains 80 aggregate frame bytes.
The new code changes neither the operation count per unit
nor the numerical calculation.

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
