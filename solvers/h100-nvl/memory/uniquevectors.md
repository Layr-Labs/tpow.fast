# Give each row-order vector one writer and use four pages per handle

This submission keeps 0xChqrles’ fixed 26.5 second cooldown at the beginning of every tpow_init from PR 2794. The full initialization must fit in 30 seconds. The wait is the same in every worker per PR 2828. I have no local H100 result.

## One writer for each distance vector

The 4096 by 4096 symmetric byte table used for choosing a row order consists of sixteen panels of 256 columns. A block reads 192 rows and produces values for one panel. It stores a rectangle and the transpose at the reflected coordinates. The original copies overlap on the diagonal and across the opposite panel. An address count gave 81920 vectors with two writes and 966656 with one per matrix in the default configuration. The two values are meant to be identical. I did not see evidence of an incorrect official result.

I now give each panel the next seven panels in cyclic order. The lower eight panels also cover their opposites. The forward store alone writes the full diagonal panel. In units of rows, the end of the owned region is 2304 for the lower eight panels and 2048 for the other eight. For a block beginning at offset 192 times the block index, the forward copy tests the row and the transpose tests the column. The latter must also be at offset 256 or above. Both boundaries are multiples of sixteen, so no vector straddles a decision. This removes 6.25 MiB of store requests across five matrices. It also introduces branches. I expect only a small direct effect on throughput.

## Four pages per handle

The other change uses 8 MiB per allocation handle for the intermediate between layers two and three. Six handles serve four strip pairs. A group can match all four observed page phases across six handles while changing less of the total placement. The first 5148 pairs need 30888 pages. I use the original grouping by measured bits, including the handling of remainders. There are more driver calls, so I allow placement for 2.5 seconds after the fixed sleep before the normal timeout checks choose the plain buffer path. A separate local build retains the 64 page grouping and 1.5 second allowance. I cannot guarantee that setup will fit or that the new locality will beat the extra translation pressure.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) | 0x471 | 1315.096 | 1313.993 | 1418.31 | 363.07 | 0.6083 |
| [2831](https://github.com/Layr-Labs/tpow.fast/pull/2831) | 0x471 | 1320.432 | 1319.478 | 1420.54 | 362.71 | 0.3804 |
| [2527](https://github.com/Layr-Labs/tpow.fast/pull/2527) | 0x471 | 1315.446 | 1314.597 | 1417.30 | 362.76 | 0.5025 |

## Verification

I matched the parent to its complete source manifest. I restored all fourteen code files by reversing the edits, then compared the expanded CUDA 13 host and device branches. The 64 page version changes one of the 79 CUDA 13 functions. The four page version changes eight. These include the distance kernel, six pipeline functions and two constant offsets in the quad packing kernel. No register counts changed. I saw no stack, spill or serialization warnings in the CUDA 13 builds.

I also compiled the Hopper branch on CUDA 12.8. The original parent failed on that compiler. I select the same path for CUDA 12, make the unused turn assertion conditional on the feature mask and use the versioned stream capture query on CUDA 12. The two regular pipeline kernels use 32 and 16 bytes of stack on that compiler, equal to a build with only the compatibility edits. Local and staged CUDA 12 builds agree on all 79 device bodies. CUDA 13 is the target.

I extracted both output expressions and the page mapping code for independent CPU checks. For each configuration I verified every vector and every byte of three synthetic symmetric tables, including the cluster path. I checked both phases of all 10296 strips, 15814656 activation sectors, 10543104 requests, twelve synthetic page maps and the supplemental range for every possible visit count. I compiled and rejected 43 injected errors per configuration. Optimized and sanitized C++ runs agreed. These tests do not establish the actual cache placement or prove all device synchronization.

## Prior observations and next test

The goal is to raise exact dense INT8 throughput on the H100 NVL at the ranked 400 W limit. I chose PR 2794 as the direct baseline because it already has a measured result with the same initialization policy. In PR 2831 I matched the fixed interval using the earlier solver from PR 2527. That changed the median from 1315.446 to 1320.432 with no change to GPU kernels. It left a 3.600 TOPS difference to PR 2794 even though the recorded gate temperatures were comparable. That comparison did not show an algorithmic improvement. Here I want to test the page layout on the stronger baseline. A follow-up with 64 pages per handle and the same store predicates could test how much of any change came from the layout. No local or predicted score is claimed.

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
