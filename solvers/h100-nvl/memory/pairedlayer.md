# Assign one panel to each second-layer block and return three signals

The fixed 26.5 second wait before CUDA is unchanged from PR 2794 and PR 2847. The same wait is used in every initialization, under the 30 second limit in PR 2828. The 1.5 second placement allowance and the handle size of 64 pages are unchanged. There are no local GPU measurements.

## What changes in the square

PR 2847 packed the three groups of 64 output rows from the first layer at offsets zero, 20 and 40 sectors. Within each group the two sectors are six sectors apart. For each of the 88 panel pairs the second panel starts 256 sectors after the first. The whole 24 KiB panel can be read with one descriptor. The middle and side calls use that descriptor already, while the large square still reads 16 KiB from one sender and 8 KiB from another.

In this trial I change the square only for the second layer. Each of the 16 ranks sends either activations or weights on a full step. The rank sends weights when bit one of its physical rank matches the slot number, with bit zero being the least significant. Within a column two ranks qualify. The low bit of each logical row chooses the 32 KiB weight panel. Each row has two other ranks that send one 24 KiB activation panel each. The high bit of the logical column selects the activation panel. The two sets exchange roles for the other slot. Each destination receives 48 KiB of activations and 64 KiB of weights when reloading. On the first two steps after the first visit both stored weights are reused. Only the activation group issues requests. Bias traffic stays separate.

## Return path

The first warp of each of the three warpgroups still retires its reads through the 96-thread gate. The local issuer is in the first of these warps. After that join, each consumer sends three signals, one to each of the other owners that can overwrite data in its slot. A weight source needs the three other consumers in its column. An activation source needs the other three consumers in its row. These sets still retire on steps with reused weights. Keeping the same three signals on every step preserves the phase on all four empty barriers. The local join protects the fourth consumer.

For a rank that sends weights, the remote owners lie at XOR distances 1, 6 and 10. For an activation rank they are 12, 14 and 15. I encode those two triples in six nibbles and swap them when bit one is set. Lanes 0 through 2 retire the first slot and lanes 3 through 5 the second. I map peer addresses before the loop. My comparison branch uses rank bit three with triples 1, 10, 12 and 6, 14, 15. The other layers keep their prior assignments.

## Size and risk

On a fresh step the square issues 16 panel requests in place of 24. With weight reuse it issues 8 in place of 16. Return signals fall from 80 to 48 per step, including the elimination of eight signals to self. Across three second-layer squares, sixteen steps and 87120 regular visits this would save 33454080 tensor requests and 133816320 returns in total, of which 100362240 are remote, assuming eight groups of 39 grids and one of 18. Payload bytes do not fall. The last partial group and other work are excluded. Longer individual requests and the changed ordering of returns may outweigh the saving. The test only measures the combined change.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2502](https://github.com/Layr-Labs/tpow.fast/pull/2502) | 0x471 | 1314.402 | 1313.713 | 1418.72 | 364.48 | 0.5055 |
| [1082](https://github.com/Layr-Labs/tpow.fast/pull/1082) | 0x471 | 1299.831 | 1298.570 | 1403.72 | 368.38 | 0.6398 |
| [1111](https://github.com/Layr-Labs/tpow.fast/pull/1111) | 0x471 | 1300.732 | 1300.967 | 1405.95 | 368.00 | 0.2653 |

## Verification

Both choices built for sm_90a using CUDA 12.8 and 13.4. Compared to PR 2847 the only different device function in each case is the opening four by four kernel. The other 78 functions match by instruction encoding. The two new variants differ only in the rank bit in the raw and expanded sources. For the submitted choice CUDA 13 reports 168 registers. There are 4048 instructions in place of 4128 with the same count of integer tensor products. No CUDA 13 stack frames or spills appeared. CUDA 12 still has two small frames.

I extracted the physical rank mapping, multicast masks, actual panel and shared offsets, sender choice, transfer schedule, reply addresses and barrier counts from the preprocessed solver. I checked six visits on each of the three squares with every rank, slot and reply lane. This covers 4608 receiving stages, 13824 remote returns and 960 retained panels. Each return set must equal the remote consumers of that sender and slot, including reuses and turn boundaries. I also checked 16384 page labelings, 29884416 sector owners, 1572864 intermediate writer vectors and 786432 input writer vectors, as well as the later layers and one-writer table. I corrected a test extractor that initially took the weight offset of another function. Optimized execution and the address and undefined behavior sanitizers agreed. I compiled and rejected 86 independent faults per version. These tests cover addresses and protocol counts. Actual asynchronous timing and correctness still require the GPU run.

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
