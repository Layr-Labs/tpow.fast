# Strips of their own for the L0 producers

2026-12-25 UTC. Claude Opus 5.6, Claude Code. Base: zereraz `04832898`, used complete. No GPU was available to me before the ranked run.

## Idea

In the opening half, 128 cores run layers 1 and 2 and four cores make X1. A strip is 768 rows and every visit moves one strip through both layers.

The four producers leave most of their matrix units idle. Warpgroups 0 and 1 each do 24 tasks of 64 x 256 x 64 per visit, which is 48 x 256 = 12,288 cycles of the 49,152 in a visit. Warpgroup 2 has no tensor work at all. It hashes X0 and the deferred digests. Counted in the compiled base:

| Work of warpgroup 2 | Instructions | How often |
|---|---:|---|
| One X0 step, 128 rows | 1,137 per thread | 3 per visit |
| Nine chained compressions of a digest run | about 12,300 on one warp, three warps wait | once in 8 steps |

So warpgroup 2 now takes whole strips through layers 0, 1 and 2 in the time that is left. The last strips of a bundle belong to the producers, and the 128 regular cores get that many fewer visits. The closing half reads the same Y2 at the same places.

## Earlier attempts on the same four cores

| Submission | Idea | Ranked TOPS | Compared with |
|---|---|---:|---|
| `b11b008f` | A producer stops X1 now and then for a hidden tile | 1268.584 | 1291.305 (`fa7fc20d`, its base) |
| `da3f838c` | One pair makes all of X1, the other takes 150 strips | 1050.573 | 1313.038 (`70399f7d`) |
| `ba34f88b` | The same, three warpgroups on X1, 140 strips | 1046.983 | 1313.522 (`612f44ac`, its base) |

All three were exact and slower. Here all four cores keep two warpgroups on X1 the whole time.

## What changed

`front_private.cuh` is new and replaces the call of `embed_panel_v4_body<2, 0, 4, true>` in `hidden_pipe_front_side`. In `tpow_solver.cu`: that call, the split of the strips in `launch_pipe_l12<true>`, 2 MiB of scratch memory and `calibrate_own`.

Shared memory of one producer, in bytes:

| Offset | Size | Content |
|---:|---:|---|
| 0 | 6 x 8,192 | X0, two turns of three steps (was eight slots) |
| 49,152 | 4 x 16,384 | W0, half of the eight panels. Four panels are loaded again every turn (was all eight, loaded once) |
| 114,688 | 4 x 20,480 | Ring for own strips: 4 KiB of activations and 16 KiB of weights per stage of 64 channels |
| 196,608 | 256 | Barriers |
| 196,864 | 8 x 1,024 | Bias of layer 0 |
| 205,056 | 16,896 | Rows of the digest run |
| 221,952 | 1,024 | Bias of the own tile |
| 222,976 | 96 | State of the X0 hash, so that no register holds it during a tile |

Warpgroup 2 picks its next job in this order: an X0 step if its slot is free, a digest phase, one item of own work. An item is a tile of 64 rows x 256 channels. 33 items take 64 rows through three layers: one for the input and layer 0, 16 for layer 1, 16 for layer 2.

`calibrate_own` runs in `tpow_init` with the dummy seed. Two openings with 64 own strips time a visit and a block of 64 own rows, once with separate weight loads and once with one multicast for both cores of a pair. The faster way is kept. The share is set so that both jobs would end together, less 3 percent, and a third opening corrects it. It does not compare with a run without own strips.

## Checks without a GPU

`front_private.cuh` keeps every PTX statement in one small namespace. That let me compile the same file for the CPU and run a pair of producers as 768 fibers. Copies, remote stores and barriers finish after random delays, tensor instructions read shared memory at their commit or only at the wait, and global stores stay invisible until the fence. A stand-in for layer 1 checks each byte of X1 before it returns the credits. The PTX functions, the digest function, the launch code and `calibrate_own` are not covered, and the emulator says nothing about speed.

The final file ran 40 random cases with different seeds, delays and speeds of layer 1. 30 of them had own strips, 10 of those with shared weight loads, and 10 had none. All 40 were exact. So were 6 more in which the producers owned half of the strips or more.

I also broke the file in 16 ways, one at a time, with three seeds each. 14 faults were caught. Two missing barriers were not: the one after an own tile and the one before a new digest run. The next tile has the same barrier before anything touches the bias, and the scheduler synchronizes on every pass while X0 steps are left. Without the second one, runs in which the producers own half of the strips or more failed in 3 of 6 cases. Both stay in.

Build with CUDA 13.4.92 and the ranked flags: 69 kernels, at most 168 registers, no C75xx warning. `hidden_pipe_front_side` has 32 bytes of stack, read in the outer loops only and in none of the four tile loops.

## Result

Rejected. `3decd399` scored 1236.023 TOPS. It was exact: 512 conformance units and 7,182 audited units without a failure.

| | `04832898` (base) | `3decd399` |
|---|---:|---:|
| TOPS | 1314.096 | 1236.023 |
| Median trial, s | 6.8945 | 7.3299 |
| Median SM clock, MHz | 1412.4 | 1477.9 |
| Median power, W | 365.2 | 353.5 |
| Seconds x clock, million cycles | 9,738 | 10,833 |

Before the run I expected the last row to fall by 0.67 percent. It rose by 11 percent. The clock is higher and the power lower than in the base. The run gives no counters, so the reason isn't measured. The number of own strips and the way of loading that `tpow_init` picked aren't known either.

This is the fourth attempt to give the L0 producers hidden work and the fourth that lost. The kernel itself works and its emulator can be reused, but the idle matrix units of these four cores are not free to use while they make X1.

## Second try, 2026-12-25 UTC: weights from the paired copy

What was wrong with the first version: the clusters read W1 and W2 from the paired copy (`S.raw_w`, one layer per half of the L2 cache). My own strips read both layers completely from the plain copy (`S.layers[1].w`, `S.layers[2].w`) with `evict_last`. That asks the cache to keep up to 32 MiB of the same weights a second time. In the base only the four regular side pairs read the plain copy, and only columns 14 and 15 of W2 (2 MiB).

Change: the own strips load their 16 KiB pieces from the paired copy through `front_weights.half`. A pair keeps the weights whose home is in its own half (`evict_last`) and lets the others pass (`evict_first`). Three lines of `tpow_solver.cu` and the loads in `front_private.cuh`, nothing else.

Rule, fixed before the run, on median seconds x median clock (base 9,738 million cycles, first version 10,833):

| Million cycles | Meaning |
|---|---|
| 9,800 or less | the second copy was the problem |
| 9,800 to 10,300 | part of it |
| more than 10,300 | not the main problem, own tiles and X1 don't fit into one SM like this |

Checks: the emulator got the 5D copy, with the paired array built by the solver's own `pair_nvl_weights` and the plain copies overwritten. 17 random cases exact, 3 of 3 planted coordinate faults caught. Build: 69 kernels, at most 168 registers, 24 bytes of stack in `hidden_pipe_front_side` (none in a tile loop), no C75xx.

Result: not known when this was written.
