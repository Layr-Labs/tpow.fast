# Place each 64-row group in one continuous band across all activation strips

I kept the same fixed wait of 26.5 seconds before CUDA in every initialization including the warm-ups. PR 2828 permits a fixed delay within the 30 second limit. The limit for arranging the memory remains 1.5 seconds. There was no GPU available for local timing.

## Addressing

The second layer produces an intermediate result spanning most of device memory. In PR 2858, the first 64 strips for a given group of rows are adjacent, then a writer skips the handles for two other row groups to start the next 64. Here I give each group a separate continuous band. The aim is to shorten the chain of arithmetic before a transfer and to keep the same set of pages.

The allocation still has 483 handles. One handle holds 64 pages of two MiB. The 10,296 live strips round to 10,304 and each band contains 161 handles. For a live strip s and row group x the page number is s + 10304*x. I move each triple of handles into three slots with the same within-band index immediately after assigning its three votes. The post-placement check obtains the strip from the page number modulo 10,304. This retains the association of the three page labels for a strip. Page order in a virtual address range does not imply neighboring physical locations.

The band pitch is 21,609,054,208 bytes. I removed two narrow casts in the writers and checked the bounds for both TensorMap bytes and the signed coordinate in units of 128 bytes. A strip now starts at s times 16,384 in those units. Within a page the two sectors of one row group remain 16 KiB apart and the next panel starts a MiB away. The second local build interchanges those spacings. The submitted version keeps their original order.

## What would justify keeping this layout

The only changed source file relative to PR 2858 is tpow_solver.cu. I chose that comparison because it keeps the number of handles and the partial last group constant. PR 2858 lost 1.260 on the median and 0.584 on the last three trials compared with PR 2794 at the same set of starting temperatures. PR 2850 grouped six handles across pairs of strips and measured 1.811 higher on the median than PR 2858. Its first, second, third and fourth trials also started cooler. These measurements do not separate the effect of code from the effect of the slot.

I will compare the median to both PR 2858 and PR 2850 and the mean of the last three trials to their corresponding means. Shorter instruction sequences are useful only if the GPU benefits. For example, PR 2865 made the weight placement more regular and still trailed PR 2850 by 4.552. A decrease here would leave the paired handles of PR 2850 as the reference for scheduling experiments.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2858](https://github.com/Layr-Labs/tpow.fast/pull/2858) | 0x471 | 1322.772 | 1322.314 | 1422.36 | 362.81 | 0.3868 |
| [2665](https://github.com/Layr-Labs/tpow.fast/pull/2665) | 0x471 | 1312.838 | 1312.780 | 1414.05 | 364.98 | 0.3465 |
| [2520](https://github.com/Layr-Labs/tpow.fast/pull/2520) | 0x471 | 1312.399 | 1311.137 | 1413.24 | 366.12 | 0.7636 |
| [2524](https://github.com/Layr-Labs/tpow.fast/pull/2524) | 0x471 | 1312.287 | 1310.256 | 1410.00 | 365.43 | 0.5878 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2865](https://github.com/Layr-Labs/tpow.fast/pull/2865) | 0x471 | 1320.031 | 1319.603 | 1421.55 | 363.79 | 0.4068 |

## Verification

I compared both builds to PR 2858 with CUDA 12 and 13. Only the three writers and three readers changed among 79 device functions. In CUDA 13 the opening square uses 167 registers and 4088 instructions. The closing square still uses 168 registers and drops from 4720 to 4688 instructions. The other two readers shrink from 2208 to 2176 and 5384 to 5320. I found no stack or spill traffic with CUDA 13. The CUDA 12 opening and closing squares keep 32 and 16 bytes of stack respectively.

I checked 12 handle maps including allocation order and the mapping after the vote. The replay covers 15,814,656 sector addresses, 63,258,624 lane vectors, 10,543,104 demand requests and 3,953,664 prefetch calls covering 11,860,992 sectors. It checks the strip visits over both labelings and single ownership of all 1,048,576 vectors in each of three distance tables. Both versions rejected 69 independently compiled mutations including the loss of the high address bits. Optimized and sanitized host tests agreed. These tests cannot measure physical page selection or GPU speed.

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
