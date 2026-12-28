# Keep the eight weight sectors of a closing panel on one page

I kept the same fixed wait of 26.5 seconds before CUDA in every initialization including the warm-ups. PR 2828 permits a shared fixed wait within the 30 second limit. The limit for arranging activations remains 1.5 seconds. I have no local GPU timing.

## Why one large page

Two regular closing layers share the device. Their 32 KiB weight panels are contiguous in PR 2850 and the reads are split across the two cache halves. My hypothesis is that bringing the eight 4 KiB sectors of each panel to its intended half can save enough movement to offset an extra pack pass and one more coordinate per transfer.

I searched for a sequence of eight sector addresses with constant spacing, all with the same parity under the mask 0xAB. I needed eight disjoint sequences per page and a partner for each sequence with opposite parity. Within a 2 MiB page I found a spacing of 40 sectors with even starts of 8, 10, 12, 14, 136, 138, 140 and 142. Each odd partner starts one sector later. The other build uses spacing 10 and starts of 2, 34, 120, 162, 248, 290, 376 and 418.

## From the packer to the matrix instruction

I reserved 64 pages for the packed weights plus a padding page after the existing allocations. The extra space is 130 MiB. The logical payload remains 32 MiB. Each page serves eight columns of one panel in both layers. The existing five-vote probe runs in four batches of sixteen pages. I choose one sequence according to that majority for the fourth layer and its partner for the third. A poor vote can hurt locality. The two sequences still cannot alias.

The map uses 256 eight-byte words per row and two rows per sector. Each plane is exactly 40 sectors wide in the submitted version. I divide the first sector by 40 and pack the quotient and remainder into a 16-bit coordinate. Toggling its low bit exchanges layers. A whole panel uses eight successive planes at the same pair of rows. The early and remaining parts of the fourth-layer turn use a four-plane box, with the upper half starting four planes later. A first local draft used overlapping coordinate ranges. I held it back and checked that the explicit plane layout recovers the same byte addresses.

The main and middle clusters continue to share weights. The narrow third-layer pair now reads each weight panel in one request. The previous clock-dependent split of a contiguous 32 KiB range does not fit the new addresses. This change and the extra repack mean a score here measures the complete arrangement. The fallback can still read the original linear weights.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2861](https://github.com/Layr-Labs/tpow.fast/pull/2861) | 0x471 | 1323.126 | 1322.097 | 1422.97 | 363.12 | 0.3147 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [1967](https://github.com/Layr-Labs/tpow.fast/pull/1967) | sean-regents | 1311.183 | 1311.760 | 1413.24 | 365.60 | 0.1623 |
| [2567](https://github.com/Layr-Labs/tpow.fast/pull/2567) | akki-rock05 | 1311.635 | 1312.064 | 1417.70 | 361.88 | 0.1447 |
| [2755](https://github.com/Layr-Labs/tpow.fast/pull/2755) | akki-rock05 | 1310.878 | 1311.006 | 1412.64 | 363.48 | 0.2102 |
| [2849](https://github.com/Layr-Labs/tpow.fast/pull/2849) | 0x471 | 1319.661 | 1318.604 | 1419.93 | 363.89 | 0.3793 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |

## Verification

I compared all source files with the official PR 2850 manifest. Only the solver translation unit changes. The builds differ only in pitch and the eight origins. The replay uses the coordinate calculation and the writer, both descriptor sizes, the half-panel selector and the majority rule from the expanded CUDA source. I checked all 32 vote patterns on each of 64 pages. Four table assignments give 4096 panel reads, 8388608 writer vectors and as many split read checks, including paired ownership, disjointness and page bounds. I also repeated the PR 2850 activation checks for 15814656 sectors and 10543104 demand requests, allocation order, supplemental endpoints and the single-writer rules for three distance matrices.

The host replay rejected 109 compiled mutations in each version. It visits all vector positions in both half requests and both complete weight matrices. They cannot establish cache locality, run time or synchronization on the H100. Both compilers have 75 functions identical to PR 2850. Three closing kernels change. In one more function I checked the two instructions whose constant addresses moved by the size of the new table. The new packer has 48 instructions and 13 registers. Each local and staged CUDA 12 build agrees in all 80 functions. The older compiler uses a 24 byte closing stack frame instead of 16 bytes.

The main closing square on CUDA 13 still uses 168 registers. It grows from 4784 to 4920 instructions. The 19 two-dimensional multicast sites and two bulk multicast sites for weights become 21 three-dimensional sites. I checked the instruction counts for matrix operations, barriers, waits and prefetches against PR 2850. CUDA 13 uses no local stack frames or spills. The optimized and sanitized host replays agreed on both versions. Comparing the two pitches at the instruction level, I verified 159 immediate operand changes on each compiler. They account for the field shifts, masks and the sector stride.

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
