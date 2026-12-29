# Give each block one role on fourth-layer transfers

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## What I kept from earlier runs

I started from the 14 source files in PR 2874. It has a dedicated counter for the lower half of the transfer at step fifteen as well as a separate projection release. The idea of using separate counters came from akki-rock05 in [PR 2800](https://github.com/Layr-Labs/tpow.fast/pull/2800), which failed in setup. PR 2874 tested three remote readers on each half. The ordinary counters in the fourth layer are now free to use three remote receipts on each step. The previous ordinary plan required three or seven depending on the role of the sender.

I also kept the full fourth-layer input requests from PR 2873. The copy of the input descriptor array given to the main square has a third member for 128 by 192 bytes in that layer. The main third layer uses the first two members. The middle and side launches still get their original array. Their third member remains the complete third-layer input. Each ordinary fourth-layer input is contiguous and the destination has room for 24 KiB.

## One transfer per block when weights are fresh

On the first visit, steps zero through fourteen use the general transfer routine. On the following visits, step one has its own split path to let one slice start before all blocks finish the projection. Every visit also has special upper and lower transfers for step fifteen. I retained those special paths and changed the ordinary transfers. On an even step, a block issues an input if the upper bit of its column differs from the upper bit of its row. Otherwise it issues a weight when fresh. On an odd step the two sets of blocks switch places. The second local arrangement reverses the two assignments.

An input sender takes the low bit of its column as its panel number and a weight sender takes the low bit of its row. The row now receives two input requests in place of four. The column still receives two weight requests on fresh steps. Each block makes one request on a fresh step. In PR 2873 a block could have to issue both an input and a weight while another had no transfer. All blocks arm their local data-ready phase. Each row or column that receives a multicast contains its sender. The issuing warp has to pass the local join before reusing a slot. That leaves three remote readers whose return arrivals are necessary.

## Use the same masks for two jobs

The two sets of return lanes for the ordinary slots match the two directions of the halves on the last transfer. Four seven-bit masks suffice for one direction. The second direction uses the same four masks with the index reversed. I packed them into one 32-bit value and selected the mask by rank and direction. An early generator draft let bit four of the global block number leak into the selection. I caught that before device compilation and verified the corrected expression across 112 block numbers and both directions, including placements outside the first group of sixteen. A test that examines one cluster at index zero misses the issue.

Routed blocks now send 48 ordinary acknowledgments per step over the square, down from 80. The counter phase plan is still the PR 2874 one, with three phases per visit on each of the odd counters. Receipts for step one go to the owners of the generic overwrite at step three, including on visits which used the special step one. They do not have to go to the blocks that supplied the preceding partial inputs. The order model of three consecutive visits found all 1392 paths checked for each orientation.

## Keeping the projection displacement available

A pilot with the whole-panel transfers spilled a 32-bit displacement. In the generated instructions the local load fed the address used with the eight projection slot pointers. The displacement is the same across visits, but keeping it across the whole loop costs a register. In this test I obtain the same X thread ID at the projection and load the warp's displacement from the constant table at that point. The table index remains twelve times the logical row plus the warp number in the block. The projection still uses the low five bits of the thread number to select a lane. I also retain two fourth-layer bias pairs in registers, down from four in PR 2874. The other pairs come from shared memory.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2868](https://github.com/Layr-Labs/tpow.fast/pull/2868) | 0x471 | 1322.210 | 1320.848 | 1423.58 | 363.26 | 0.3401 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2873](https://github.com/Layr-Labs/tpow.fast/pull/2873) | 0x471 | 1321.030 | 1320.439 | 1422.57 | 363.38 | 0.2325 |
| [2874](https://github.com/Layr-Labs/tpow.fast/pull/2874) | 0x471 | 1322.728 | 1322.029 | 1421.96 | 363.52 | 0.2935 |
| [2875](https://github.com/Layr-Labs/tpow.fast/pull/2875) | 0x471 | 1321.949 | 1321.132 | 1421.51 | 365.89 | 0.3395 |

## Verification

I matched the expanded source to PR 2874 after undoing the changes and verified the launch arguments. For both labelings of the large page I checked all 196,608 projection addresses over four rows, twelve warps, 32 lanes, eight slots and eight additions per lane. I checked every half mask against the original tables, including the rank at every cluster placement. The replay covers 680 input sends, 130,560 lines of 128 bytes, 640 weight sends and 672 interior acknowledgments. It checks all 589,824 bias pairs, 86,016 return lane cases, 112 row votes and 122,280 signed dot products. The host tests of the two orientations passed under optimization and sanitizers. Each rejected 189 separately compiled faults.

One of the 79 device functions changed relative to PR 2850 on each compiler. CUDA 13 reports 168 registers, 4896 instructions, no stack and no spills for the submitted closing square. The CUDA 12 build uses 5240 instructions and an eight byte stack frame. Both compilers retain the two handoffs after six and four multiplies. These changes save requests and arrivals but add 112 instructions in the CUDA 13 listing versus PR 2874. I will check all five starts and the final three mean along with the median to see how this trade performed.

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
