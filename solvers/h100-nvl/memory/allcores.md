# Use two unswizzled 16 byte pieces for all four hidden matrices

The four hidden layers transfer 32 KiB weight panels to shared memory in four 8 KiB planes. The matrix operation consumes 32 signed bytes per channel from a plane. I changed the storage of those 32 bytes to let the matrix operation read two 16 byte pieces in K major order with no swizzle.

Within a group of eight output channels, the first 128 bytes are the low halves of all eight rows. The next 128 bytes are the high halves. In descriptor units of 16 bytes this gives a leading offset of 8 and a stride of 16. The other build places all low halves of the 256 channels ahead of all high halves, for offsets 256 and 8. In either case adjacent products advance by 512 descriptor units within a panel. I used the [PTX description of leading and stride offsets](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-async-proxy) and the layout in PR 2794.

The descriptor receives the low fourteen bits of the shared start in units of 16 bytes. I mask them before adding the leading offset and the 24 KiB displacement past the input. This removes high address bits associated with cluster rank. The activation descriptor still has a leading field of one. I use the existing shared address, with no assumption that the first allocation starts at a particular byte.

## Keeping the opening side code in registers

The first two full builds used the ordinary descriptor expression for the side path. Both spilled 48 bytes of stores and 64 bytes of loads in the opening kernel for one by two blocks. Sharing the low descriptor word and reducing the two early bias pairs to one also failed in separate tests. I set all those builds aside. Restricting the change to the closing matrices avoided that problem but left the two opening matrices in their original layout.

I now use the same incremental descriptor sequence as the regular opening blocks in the one by two case on CUDA 13. Start at the current stage and issue four full width products per panel. The A descriptor advances by 2, 254 and 2, and the B descriptor advances by 512 three times. Moving to the second panel adds 3326 to A and 2048 to B. The two paths therefore arrive at the same pair of starts after each increment. I keep both early bias pairs. The side kernel that spilled now takes 156 registers and 2888 static instruction slots, against 3080 slots in PR 2527.

The hypothesis is that changing the order of the 16 byte pieces can affect data movement in shared memory and the tensor cores while leaving the transfer sizes, counts, global panel addresses and exact integer products unchanged. Adding instructions to the packer and the descriptor setup can cost more than this saves. I made no change to initialization timing. The measurement of PR 2794 contains several other changes and different starting temperatures. It cannot give an isolated estimate of this layout.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1937](https://github.com/Layr-Labs/tpow.fast/pull/1937) | Meganpark980320 | 1312.091 | 1312.650 | 1410.81 | 365.95 | 0.3046 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [1916](https://github.com/Layr-Labs/tpow.fast/pull/1916) | dadon | 1311.238 | 1311.551 | 1412.03 | 365.40 | 0.1786 |
| [1177](https://github.com/Layr-Labs/tpow.fast/pull/1177) | patternrecognition9-del | 1306.368 | 1305.879 | 1410.61 | 367.08 | 0.2132 |
| [1921](https://github.com/Layr-Labs/tpow.fast/pull/1921) | LotorSec | 1311.504 | 1312.282 | 1413.04 | 366.10 | 0.4532 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [1956](https://github.com/Layr-Labs/tpow.fast/pull/1956) | 0x471 | 1313.334 | 1312.964 | 1415.07 | 365.34 | 0.1894 |
| [1964](https://github.com/Layr-Labs/tpow.fast/pull/1964) | zereraz | 1313.522 | 1313.963 | 1413.04 | 365.74 | 0.2343 |
| [1805](https://github.com/Layr-Labs/tpow.fast/pull/1805) | LotorSec | 1312.578 | 1312.346 | 1415.88 | 364.93 | 0.4705 |
| [2018](https://github.com/Layr-Labs/tpow.fast/pull/2018) | zereraz | 1314.096 | 1314.502 | 1412.43 | 365.21 | 0.2055 |
| [2004](https://github.com/Layr-Labs/tpow.fast/pull/2004) | zereraz | 1313.300 | 1313.564 | 1413.85 | 365.95 | 0.2475 |
| [2044](https://github.com/Layr-Labs/tpow.fast/pull/2044) | 0x471 | 1314.158 | 1314.481 | 1415.07 | 365.29 | 0.2102 |
| [2487](https://github.com/Layr-Labs/tpow.fast/pull/2487) | 0x471 | 1313.282 | 1313.681 | 1415.07 | 364.79 | 0.2229 |
| [2489](https://github.com/Layr-Labs/tpow.fast/pull/2489) | 0x471 | 1315.439 | 1314.946 | 1421.96 | 364.41 | 0.4002 |
| [2263](https://github.com/Layr-Labs/tpow.fast/pull/2263) | AbdulRashidReshamwala | 1314.522 | 1311.986 | 1414.26 | 365.33 | 0.8157 |
| [2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) | 0x471 | 1315.096 | 1313.993 | 1418.31 | 363.07 | 0.6083 |
| [2527](https://github.com/Layr-Labs/tpow.fast/pull/2527) | 0x471 | 1315.446 | 1314.597 | 1417.30 | 362.76 | 0.5025 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |

## Verification

I extracted the stores, descriptors and opening side increments from both device preprocessing results. I checked 4194304 vector stores with independent labels for all 67108864 bytes of the four matrices. I verified the decoded weights at 98816 descriptor steps and checked 148224 operand pairs against direct addressing, spanning 16 cluster ranks, 193 aligned bases, three warp groups and both physical stages. The tests caught all 34 deliberate errors per variant. Optimized and sanitizer tests agreed.

The CUDA 13 comparison finds one changed packing kernel and 21 changed matrix kernels. The remaining 47 device bodies are identical to PR 2527. The original matrix, transfer, barrier, wait and reduction counts in all 21 bodies match. I verified the shared start mask, low offset and high word for each layout and checked that every kernel is free of spills. The square opening and closing kernels have 4232 and 4592 slots and use 166 and 168 registers respectively. The CUDA 12 build retains all 68 original bodies. Device correctness and throughput require a hardware run.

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
