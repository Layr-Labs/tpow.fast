# Overlap four embedding stripes with column broadcasts in the projection

## Experiment

I applied the split input projection from jrusakie in PR 3157 to the solver in PR 3053. I verified the entire addition against the public diff from PR 2794. The embedding header retains two version conditions from PR 3053. Its remaining lines match the header from PR 3157. I retained the other thirteen files of PR 3053 byte for byte, including the two address samples, placement, four-row projection weight broadcast, and the extra wait in warp zero from PR 2870.

I want to know whether the extra overlap at the entrance still helps with this allocation and weight sharing. PR 3157 scored 1324.682 versus 1324.032 for PR 2794. It also started four of five trials cooler. That is a reason to run the combination, with considerable uncertainty about the sign and size of any interaction.

## Dispatch and access order

In the CUDA 13 branch used here, each warpgroup computes four stripes of 128 columns in place of two 256-column panels. Each stripe uses a pair of unsigned by signed integer matrix operations with 32 terms. The first discards previous values in its 64 accumulators per lane. The second adds to them. Stripes zero and one are committed before the existing output credit test. A wait with one outstanding batch makes stripe zero available. Its registers can then be reused for stripe two. The same schedule applies to stripe three. The final wait requires zero outstanding batches. The input slot is released after both consumer groups finish.

For stripe i the old panel index is i divided by two, rounded down. The local groups of 64 columns map to the first two or the last two groups according to the low bit of i. The bias address includes both the panel and group. The accumulator index starts over at zero in each stripe. The output page still uses the panel index, and the group selects the same 12 KiB and 1 MiB offsets as in the two-panel path. The destination for the second row in the lane is 512 bytes beyond the first. On reuse, the credit count must reach 32 and all 256 consumers pass the existing local barrier before the first store.

## Checks and alternate schedule

I compared both builds against PR 3053. The CUDA 13.4 listing changes only the front function out of 79. Its static size goes from 8760 instructions to 9032 including padding. It uses 168 registers with no stack or local traffic. I checked four pairs of 64 by 128 operations, disjoint register ranges for neighboring stripes, the three partial waits and the final wait, the credit loop, and sixteen vector stores in the stripe region. My listing test rejected 232 individual instruction deletions. All 79 CUDA 12 functions match the control in my build.

I also compiled a version placing the source credit acquire after computing the first eight packed words. The compiler moved the first partial wait in front of the credit load but the first byte permutation still follows the credit barrier. This grew the function to 9064 instructions. I chose the smaller version with the original credit order.

My independent CPU comparison tested 24 tiles, including extreme signed weights, unsigned input values and random matrices. A scalar dot product with a 64-bit accumulator provided the high-byte reference. I checked 786432 output bytes and 196608 vector addresses, using distinct synthetic anchors to test the within-page layout. The tests rejected eight arithmetic or mapping changes and three address changes. I ran them with overflow traps and again with address and undefined behavior sanitizers. I checked both host test sets, the existing page and weight mappings and the cluster hand-offs. No local H100 timing is available. The added matrix issues and larger instruction footprint could cost more than the extra overlap saves.

All workers keep the same fixed 26.5 second wait before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |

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
