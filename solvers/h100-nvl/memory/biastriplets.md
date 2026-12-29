# Read two opening bias pairs at a time on the three-page activation handoff

This experiment asks whether the opening loop from PR 2907 helps when the next handoff uses three large pages per output strip. Only the opening and its bias preparation change from the direct comparison. The later stages still use the phase observation from PR 2870 and the smaller-role bias counts from PR 2927. The distance rectangle assignment and multicast group size remain fixed for this comparison.

## Reason to test the opening

The square has three warpgroups. One group issues the next transfer before all groups can start a new round of multiplication. At the end of each visit the same threads also have to pack and store their last results. I want fewer instructions on the path from the last product of one tile to the first product of the next. The external development timings in PR 2907 put the sum of two separate effects near 0.09 percent. At 1324 TOPS that would be around 1.2 TOPS or six milliseconds. That estimate is a reason to run a comparison. It is smaller than the variation between some repeats of the same configuration. It would only cover part of the gap to promotion.

I expanded sixteen steps for the two routed roles. The other path retains a loop. The known warp tests are computed outside the loop. Each of the first warps of the three groups still joins the 96-thread gate. Group two can finish the even slot during the odd step. Its delayed signal is still for the even slot, using the same two-step epoch as the odd one. The dense row and column mapping uses lanes zero through four for a just-retired even slot, two through six for an odd slot. The two signals that happen on one odd step have different gate numbers and different destinations.

## Paired bias reads

The first two layers get a second table of 4096 words each in the allocated bias storage. Each sixteen-word group in this table keeps the two low bits of the lane selection in the middle of the address. It puts the adjacent two-word pairs for one lane side by side. The two words within a pair preserve the order which incorporates the selected bank swap. I still fill the original table for the other users. Only the front selects the new half of the allocation.

The first square keeps eight pairs for the first layer, the second keeps ten for the second layer. The other opening roles keep eight each. The wider reads only start at an even pair beyond the retained prefix. This is separate from changing the schedule switch on the older epilogue, which did not change the active code in my tests of the PR 2949 family.

## Why the address required a separate check

In the version that supplies the loop, the second output used two home strides per group and half a stride as a fixed term. In PR 2850 the three groups start one home stride apart and that fixed term is half a 16 KiB sector. A clean merge of the two sources would have preserved the original expression in a new per-thread variable. I changed the expression to use the one-stride pitch and an 8192 byte fixed offset. The part that varies by tile is added with a low word add and its carry into the high word. The lane offset still comes from the same vector permutation. The test deliberately restores the previous expression and checks that the resulting mismatch is detected.

I checked all 7907328 initial per-thread positions over the two placement patterns and 63258624 output vectors in the larger address replay. For the new loads I replayed every one of the four roles over three visits, 16 column panels and 384 threads. I compared 2359296 two-word selections with the original per-lane ordering. I also checked 6144 gate decisions including the deferred even returns and counted 80 sender votes for a block over all sixteen steps. Both versions rejected nine injected opening faults apiece. Both known-vector host suites passed on eight units. Address and undefined behavior sanitizers gave the same result as the optimized host replay.

## Compiled results

Only four of 79 device functions changed on CUDA 13.4. The routed opening grows from 4096 to 5440 instructions. The static count of dense 64 by 256 by 32 instruction sites grows from 128 to 256 because the two roles have their own expanded paths. The number of actual products is unchanged. The 64 two-word shared read sites become 32 four-word sites in that function. The register count increases from 167 to 168. No CUDA 13 function has a local frame. On CUDA 12.8 the same opening uses 6104 instructions, with a frame of 16 bytes instead of 32. I checked the closing bodies and the distance body against the control under both compilers. None changed.

I kept the fixed 26.5 second wait in every initialization and will consider all five rates, the starting temperatures, and the final three mean. The official audit and score are the decision criteria for correctness and promotion.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2949](https://github.com/Layr-Labs/tpow.fast/pull/2949) | Phoenix0075 | 1325.673 | 1325.263 | 1427.84 | 361.86 | 0.3205 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2953](https://github.com/Layr-Labs/tpow.fast/pull/2953) | Phoenix0075 | 1324.610 | 1324.448 | 1425.20 | 362.69 | 0.2221 |
| [2954](https://github.com/Layr-Labs/tpow.fast/pull/2954) | Phoenix0075 | 1325.480 | 1324.821 | 1424.38 | 362.49 | 0.2680 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2958](https://github.com/Layr-Labs/tpow.fast/pull/2958) | 0x471 | 1323.202 | 1322.859 | 1426.22 | 363.00 | 0.2143 |
| [2960](https://github.com/Layr-Labs/tpow.fast/pull/2960) | 0x471 | 1323.623 | 1323.478 | 1426.42 | 363.04 | 0.2095 |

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
