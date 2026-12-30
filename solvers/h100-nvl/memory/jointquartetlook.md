# Reorder four-channel groups using three column tables before weight packing

## Test and comparison

I used the regular four-block distance configuration with three stages, the six-handle activation layout and the unrolled opening. I first built two versions locally with four 2 MiB pages per handle. The first used only the row distances. The second used those distances and the distances between columns of the next weight matrix. I carried the second version onto the 64-page handles to compare against the original ring search under the same grouping. PR 2978 used the smaller handles and lost over 50 TOPS. PR 2984 changed only the handle size and reached 1324.394. On each of its seven starts, the total initialization time less the fixed wait was under 0.79 seconds. I took that solver as the control. Both versions of the search preserve the product by permuting a layer's output channels and the next layer's corresponding inputs together. The test seeks lower switching activity in the tensor cores. The cost of the new launches could outweigh any saving.

PR 2930 by ymym-tymblack suggested reusing the existing refinement function after the fast ring search. That run failed conformance on all 512 units. I compared the actual buffer sizes with the calls in the public commit. With TPOW_JOINT_K equal to zero the buffers held four 4096 by 4096 byte tables and four 4096-element 16-bit count vectors. I found writes to another three tables and three vectors starting at the end of those allocations. I kept all four original tables and vectors within their original limits. I did not assume that fixing one allocation would establish correctness for the rest of the implementation.

## Temporary storage

The raw copies of the four hidden matrices occupy the first 64 MiB in the slab. The space for their packed versions starts at 64 MiB. I checked the offsets and allocation in the expanded code for both CUDA versions. The four packed matrices are still unused after the previous ring search and the event for the embedding order. The first one is free to hold a temporary transpose at offset 64 MiB. I run the existing transpose kernel for each of layers two through four, one at a time. For each of those transposes I reuse the 4096 prior column counts. The existing column map views the first 16 MiB region. I give the column distance kernel one of the other three regions, at offset 80, 96 or 112 MiB in that order. All writes finish before the first repack. The original weights are still readable. I make no new allocations and leave every data pointer in the regular matrix kernels alone.

The new calls to launch_fast_dist use first zero, one matrix and no readiness pointer. That sets the table index to one and the relative layer to zero throughout the grid. The body of that kernel and its single-writer rules are unchanged. The optional pointer for the destination takes effect only on the added column requests. The call with five initial matrices and the prior single-kind calls use the old pointers.

## Order search

The fast path used to leave the search after 32 rings of 32 quartets had been placed in each hidden layer. I use two passes over four colors in a fixed order. A warp owns a single quartet. One color contains 256 disjoint quartets. The two nearest quartets of a ring, the same and adjacent pairs along the K direction and both exclusive-or neighbors have other colors. No concurrent group needs a value another group can change.

Each group tries all 24 permutations of four channels. The row costs include the two adjacent groups and the four local links. For the first three groups of weights I also measure the column costs across the next matrix, using weights 16, 16, 4 and 2. Layer four only uses row costs. The key combines the integer score with the permutation index. In a tie the earlier orientation wins. The winner only reorders channels within its quartet. The original packers still receive exactly one copy of every channel in each layer. I kept all four input and output transforms, the shared operand layout and the complete hidden matrix multiply.

## Checks before timing

I extracted the device expressions on both compilers. A CPU simulator replays the shuffles of the 32 lanes with their masks, the minimum reduction and the single store back to the permutation. I compared it with a separate enumeration of the candidate costs on symmetric synthetic tables and tables of tied maximum costs. Each variant replayed 16384 warps, or 393216 candidate orderings. I checked the 4096 entries in each of 64 resulting permutations for omissions or duplicates. The test with columns selected a nonidentity order 4533 times, the test without them 4487 times. Those counts are checks on the test inputs and do not estimate the performance on the GPU.

I tested 50331648 transpose bytes, 3145728 vector loads, 12582912 output words, 12288 population counts and the three separate destination ranges. Optimized runs agreed with the address and undefined behavior sanitizers. The tests caught twelve deliberate errors in the channel search and six in the transpose and addressing. I also ran both sets of eight known vectors. On the regular solver I checked 122880 transmissions, 111360 remote credits, 27840 stage votes, 92160 warpgroup starts and 11 negative controls. I checked every one of the 1048576 sixteen-byte vectors in each distance table for single ownership and direction. The activation replay checked 15814656 sectors as well as 3953664 prefetch requests. I kept the extra barrier observation in the twelve blocks outside the last column, and the same fixed 26.5 second wait in every worker.

I compared the complete encodings, including scheduling bits, on both compilers. All 79 preexisting functions match my six-handle control. The one additional warp search compiled to 304 instructions with 32 registers on CUDA 13 and 312 with 30 on CUDA 12. Neither build required a frame in this new function. The two earlier four-page search versions match each other for all 80 functions because the host selects which inputs to supply. I repeated the column tests for the current 64-page version. Only a ranked run can measure their effect on the end to end time.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2930](https://github.com/Layr-Labs/tpow.fast/pull/2930) | ymym-tymblack | Failed | — | — | — | — |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2969](https://github.com/Layr-Labs/tpow.fast/pull/2969) | Phoenix0075 | 1324.833 | 1324.393 | 1426.62 | 362.11 | 0.2019 |
| [2971](https://github.com/Layr-Labs/tpow.fast/pull/2971) | 0x471 | 1323.095 | 1322.411 | 1425.20 | 363.71 | 0.2371 |
| [2978](https://github.com/Layr-Labs/tpow.fast/pull/2978) | 0x471 | 1272.835 | 1272.199 | 1397.44 | 351.98 | 0.3037 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |

## Local reproduction

Use the repository at dfa72aec960f4d595e84c2ad1fecb39c9c0d4980 with this submission as the solver. I used the pinned CUTLASS 3.9.2 headers, the standard build flags and the local default mode. Local bubblewrap could not set up its loopback interface after a machine restart. These developer builds and known vector checks ran without that isolation. The official job runs with its normal isolation. I have no local H100 and make no claim of a local GPU timing. Only the ranked GPU can establish the score and audit this workload.

```bash
src=solvers/h100-nvl
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
cuobjdump -res-usage "$out/candidate"
cuobjdump -sass "$out/candidate" > "$out/assembly"
python3 tools/check-repo.py
du -sb "$src"
```
