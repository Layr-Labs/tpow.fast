# Use three large pages per strip at the layer two to three boundary

I kept the same fixed 26.5 second sleep before CUDA in every initialization as PR 2794. PR 2828 permits a fixed delay within the existing 30 second limit. The placement allowance is still 1.5 seconds, with 64 pages per handle. The development machine has no GPU.

## Allocation

Each regular strip contains 768 rows and 4096 channels of intermediate bytes. In PR 2794 the 3 MiB output uses six 2 MiB pages. Each strip writes one quarter of each page. The next strip occupies a second quarter. The two strips share the same six page addresses and the same selection of the preferred side of the cache.

I keep the allocation, sampling, grouping and majority decision. The first strip of a pair takes its assigned half of three pages. The second takes its assigned half of the other three. This changes neither the combined amount of data nor the number of large pages per pair. It brings all writes of each warpgroup to a single page. It halves the number of distinct large pages referenced by one strip. Each page still has the same number of sectors on each side.

## Sector order

The granularity of the placement is 4 KiB. Each panel has three groups of 64 rows. In this layout consecutive groups use the same local offsets in consecutive 128 MiB handles. A group uses two sectors 16 KiB apart. The second panel begins one MiB after the first. Both distances correspond to bits absent from the placement mask. I left the parity computation on the other bits unchanged. The number of the strip selects the first or the last triple of handles, independently of the page within each handle. A local comparison branch exchanges the 16 KiB and one MiB distances.

The second layer precomputes the address midway between two sectors of one group. The epilogue uses a signed offset of minus or plus 8192 bytes and advances 512 bytes for the second output vector in each pair. The other panel adds one MiB. The shift of the warpgroup base is now one handle, down from two. I used the same arithmetic for the earlier address path and the ordinary path and kept the deltas signed even for the longer sector distance.

## Transfer shape and risk

In layer three, a four-dimensional byte map takes a 128 by 32 block, a pair of those sectors and a count of groups. A square uses the first sender for two groups and the second sender for the last group of each panel. Their payloads are 16 and 8 KiB, respectively, replacing two transfers of 12 KiB each. Middle and side readers receive all three groups of a panel in one 24 KiB call. The original multicast masks, bias and expected barrier bytes remain in force.

A burst starts on each fourth step of a strip. I use the descriptor of the corresponding load for the prefetch as well. The original three XOR deltas of 0x60, 0x120 and 0x140 in 128-byte units are still valid, since they change neither the low panel bit nor the strip. This must hold even when the sequence runs in the opposite order on odd strips.

I expect a more local set of stores and fewer translations within a strip. This does not reduce bytes or logical TMA requests. Unequal payloads may lengthen the wait for the slowest sender. The larger descriptor set and new pointer calculation also add instructions. The trade requires an end-to-end measurement.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |

## Verification

Both versions built for sm_90a using CUDA 12.8 and 13.4. Compared to the original under CUDA 13, 72 of 79 functions match by instruction encoding. The changed functions are the guarded distance stores, three opening writers and three closing readers. The closing kernels replace 39 three-dimensional multicast sites and five prefetch sites with four-dimensional operations. The large closing kernel uses 168 registers and grows from 4680 to 4784 instructions. No CUDA 13 stack frames or spills appeared. The older compiler retains two small stack frames.

I tested both page labels over all 10296 possible regular strip numbers. The CPU replay checks 15814656 sectors against separate address formulas, all four reader forms, 63258624 writer vectors and 11860992 prefetched sectors. It also checks all visit lengths, the supplemental endpoints, twelve synthetic handle assignments and one writer per vector for three synthetic distance matrices. I corrected a diagnostic that compared the second panel to the origin of the first before rerunning the replay. Optimized execution and the address and undefined behavior sanitizers agreed. I compiled and rejected 61 independent injected faults per version. These checks cannot reproduce hardware cache behavior or asynchronous timing.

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
