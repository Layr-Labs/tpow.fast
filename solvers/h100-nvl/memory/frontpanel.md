# Use full first-layer panels on the four opening squares

The fixed 26.5 second wait at the start of every initialization is the same as PR 2794. PR 2828 permits this within the 30 second limit. The post-wait placement allowance is still 1.5 seconds and an allocation handle still covers 64 pages. No local H100 was used.

## Reusing the first input layout

In PR 2848 I kept the original first-layer request split. For each of two panels in a row of four blocks, one sender fetches the first three sectors and a second fetches the next three. Each sector has 4096 bytes. The column of four blocks has two weight senders. The weight senders also send part of an activation. The other two send only an activation. The assignments change with the slot.

I found that the same pitch of three sectors spans both halves of a first-layer panel. The first six offsets are 0, 3, 6, 9, 12 and 15. The other panel starts 256 sectors further along. I use the same input placement and weight reuse as before. I change the box depth of the active three-dimensional map from 9 to 18 with traversal stride three. This produces six sectors, or 24 KiB. No new map, allocation, synchronization point or transformation of the input is needed. The CUDA 13 preprocessed solver contains just one use of this map for the submitted build.

## Assignments on four squares

On a fresh step each of the 16 ranks either requests 32 KiB of weights or requests 24 KiB of activations. Physical rank bit one equal to the slot selects the weight owners. They use the low bit of their logical row to select which of the two weight panels to send down the column. The others use the high bit of the logical column to select which activation panel to send across the row. Each recipient gets the same 48 KiB of activations and 64 KiB of weights. The two retained steps on a later visit only need new activations. The per-block bias transfer is separate.

I use the same return schedule as the second-layer square in PR 2848. After the local retirement of three warpgroups, each rank sends three remote returns. A weight owner receives a signal from the other three consumers of its column. An activation owner receives three from its row. Weight reuse still returns the same signals, keeping the empty barrier phases intact. This is a joint change to scheduling and request width. In the comparison build the same activation owner still issues two separate 12 KiB requests.

## Scale and limits

Counting only a regular first-layer square, a fresh step now has 16 requests instead of 24. A retained step has 8 instead of 16. There are 48 returns instead of 80 per step including eight prior self returns. For four squares, sixteen steps per visit and 87120 visits, the reduction would be 44605440 requests, 178421760 returns in total and 133816320 remote returns, assuming eight groups of 39 grids and one of 18, before the tail. The request size doubles on the activation senders. There is no payload reduction, and the longer request could delay the last receiver. The timing includes all layers, preparation and the tail. This is a test of the combined schedule on top of PR 2848.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [1082](https://github.com/Layr-Labs/tpow.fast/pull/1082) | 0x471 | 1299.831 | 1298.570 | 1403.72 | 368.38 | 0.6398 |
| [2851](https://github.com/Layr-Labs/tpow.fast/pull/2851) | 0x471 | 1322.400 | 1321.401 | 1422.16 | 363.24 | 0.3354 |

## Verification

Both versions compiled with CUDA 13.4 and 12.8. The 13 sibling files match the PR 2848 source manifest byte for byte. Restoring the first-layer guard, map depth and load expressions also restores the complete CUDA source and expanded branches. Only one of the 79 device functions changes in each build against PR 2848. CUDA 13 uses 167 registers and 4040 instructions instead of 168 and 4048 in the four by four opening kernel. There are seven static first-input multicast sites, compared with fourteen in the local two-request version. Neither CUDA 13 build has stack frames or spills. The older compiler retains a 32-byte frame for this kernel in the submitted version, with two more local loads and one more local store. The comparison build has a 40-byte frame and also adds one 64-bit load and store. The separate 16-byte frame is unchanged.

I extracted both active maps and the actual transfer order, physical rank mapping, masks, returns, reused panels, first-layer turn and destination offsets. Across six visits of each of the seven opening squares the host checker verifies 10752 receiving stages, 32256 remote returns, 2240 retained panels and 18432 requested input sectors. It checks every receiver against the actual sender list. The earlier tests still cover 16384 page labelings, 29884416 sector owners, 1572864 intermediate writer vectors, 786432 input writer vectors, the closing maps and three single-writer distance tables.

The first version of the combined test ran the protocol before assigning the lookup tables. Several deliberately wrong first-layer turn expressions therefore passed. I filled both tables and required distinct base addresses before replaying the protocol. Optimized and sanitized host replays agreed and the revised checker rejected 96 compiled faults per variant. I also repeated both PR 2848 and PR 2851 replays with the stronger initialization, including the two comparison versions. All eight optimized and sanitized runs passed. Those tests are for addresses and counts. GPU timing and asynchronous behavior still require the official run.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
