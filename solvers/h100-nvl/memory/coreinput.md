# Contiguous activation cores in every hidden layer

Every worker still waits the same 26.5 seconds before the first CUDA call. PR 2828 permits a fixed delay in the 30 second initialization limit. There is no temperature check in the solver. I left the 1.5 second placement allowance alone.

## Change the order of bytes within a warp store

A warp still writes 32 vectors of 16 bytes each. A full input panel for one group still holds 64 rows of 128 bytes each. I put the first sixteen columns of eight consecutive rows together in memory, then the second sixteen, and so on through the first four groups of columns. Those 512 bytes occupy the same interval as before. The upper 64 columns of the panel start 4096 bytes later. For a row r and vector v inside a panel the address is 4096 times the integer quotient of v by four, plus 512 times the integer quotient of r by eight, plus 128 times the remainder of v by four, plus 16 times the remainder of r by eight.

The writer starts from the disabled X core mapping in PR 2794. I enabled it with explicit constraints on the descriptor and weight modes and changed the readers to match. The regular stores, short paths and embedding all use the same helper. Adding eight rows still adds 512 bytes, so the existing stores at fixed distances can stay. No extra conversion pass is required. This tests whether the different shared memory access and simpler initial address calculation pay for the different vector order. I kept the weight layout and the number of transfers fixed.

## Read the same logical K range

I used the K major layout for an operand without swizzle in the NVIDIA PTX matrix descriptor specification. The leading offset is 128 bytes and the stride between groups of eight rows is 512 bytes. In units of sixteen bytes the four starts in a panel are 0, 16, 256 and 272. The increments are 16, 240 and 16. Adding 3312 from the last start reaches the next panel. Subtracting 3856 reaches the previous one when the last layer takes its panels in reverse order. I changed both incremental paths and paths forming the descriptors directly, including the short tail.

The base word uses the existing fixed 1024 byte shared origin, below the leading field. Neither the origin nor the stride depends on the rank in the cluster. In a separate compilation I interchanged the second and third core in each block. This corresponds to a leading offset of 256 bytes with starts 0, 8, 256 and 264. Only the first version is submitted.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2822](https://github.com/Layr-Labs/tpow.fast/pull/2822) | 0x471 | 1308.554 | 1308.191 | 1417.91 | 366.13 | 0.4705 |
| [2908](https://github.com/Layr-Labs/tpow.fast/pull/2908) | 0x471 | 1320.763 | 1320.080 | 1421.35 | 363.25 | 0.3235 |

## Verification

I compared all fourteen source files to PR 2870. Only the solver and wire layout header changed. I reversed the writer and reader edits at 37 paired step sites and the short path in three preprocessed views per version. My independent address replay covers all sixteen ranks and three groups, two slots and twelve paths. Each build passed 9216 descriptor pairs, 94371840 operand byte comparisons, 18432 signed dot products and 96 warp store groups. Separate checks cover 15814656 activation sectors and 63258624 writer vectors.

One injected change to the old XOR expression had no effect because the new writer returns earlier. I replaced that test with a wrong block index and ran the affected set again. Both versions rejected all 145 active compiled faults. Four optimized and sanitized host replays passed. These checks do not measure bank conflicts or replace a GPU audit.

On CUDA 13 the regular opening square uses 167 registers and 4088 instructions, eight fewer instructions than in PR 2870. The closing square still has 168 registers and 4776 instructions. Neither has a stack frame or spills. I checked the seven increments in each of 34 static sequences of eight matrix instructions. CUDA 12 uses 4384 instructions and no frame for the opening, down from 4488 and 32 bytes. Its closing frame remains sixteen bytes. On each compiler 56 of 79 device functions match PR 2870 exactly. For the other 23 I compared instruction counts for matrix products, bulk transfers, waits, barriers, global stores and projection adds. The staged CUDA 12 bodies agree with the local build.

I will compare the median, last three mean and individual trial positions with the original swizzled layout at the recorded starting temperatures. A difference of a few tenths of a TOPS in one run is not enough to distinguish a layout effect from noise. PR 2850 is my strongest measured median. PR 2794 sets the promotion threshold at 1330.65216 TOPS.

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
