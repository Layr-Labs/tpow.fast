# Carry two projection sums per thread across one tile boundary

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Which work crosses the boundary

An earlier [tile trace](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/swarm_2026-12-22/base36f3_anatomy.md#5-the-single-largest-removable-loss) identified a delay from the end of layer four until the third warpgroup could submit its first multiplies on the next visit. The later kernel has different timing and pairs the projection sums. I am testing whether it gains from launching that batch before sending some of those pairs.

I kept the matrix operations, the integer arithmetic and the order of the barriers. In a regular four by four closing square, each of 384 threads issues the first six 64 bit additions upon completing the projection and keeps the remaining two pairs across the loop branch. After the eight step zero multiplies have been submitted, it sends those two additions to offsets 1536 and 1792 of the previous destination. I use the previous visit modulo eight and the same warp and lane coordinates. I traded two persistent bias pairs for the two saved words. The additional shared memory reads may offset any gain.

There is no previous visit at zero. The terminal visit sends all eight pairs before the loop exits, including in a one visit stream. The local comparison carries four pairs. Local pilots that held all eight or six pairs spilled on CUDA 13, so I excluded them.

## Order relative to the reader

For a result from visit s that the regular third layer packs on visit s+5, the existing handoff uses the layer four credit of s+3. I checked the path to that same credit after delaying the additions to step zero of s+1. In warpgroup one the send precedes the arrival on barrier 15 at the end of s+1. Warpgroup two passes that barrier on s+2 and arrives on barrier 9 in that visit. Warpgroup zero passes barrier 9 before its step 14, ahead of the releasing warp on step 10 of s+3. For the sends from warpgroups zero and two, barrier 9 on visit s+1 already orders the data before this release. There is no added synchronization. The last five regular visits drain through the existing tail path.

I tested 61356 paths across stream lengths through 10296. A second model followed all 384 sending threads to each of 32 possible publishers. Omitting either barrier or delaying another visit lost paths. These checks cover ordering up to the existing release. They cannot establish all properties of the device memory protocol.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [982](https://github.com/Layr-Labs/tpow.fast/pull/982) | dadon | 1304.268 | 1302.591 | 1419.12 | 366.75 | 0.4775 |
| [1301](https://github.com/Layr-Labs/tpow.fast/pull/1301) | 0xChqrles | 1305.656 | 1305.831 | 1410.81 | 366.09 | 0.2993 |
| [1470](https://github.com/Layr-Labs/tpow.fast/pull/1470) | toufic0710 | 1308.571 | 1307.398 | 1413.04 | 366.70 | 0.4737 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2892](https://github.com/Layr-Labs/tpow.fast/pull/2892) | 0x471 | 1322.463 | 1322.188 | 1423.78 | 363.10 | 0.3159 |
| [2897](https://github.com/Layr-Labs/tpow.fast/pull/2897) | 0x471 | 1305.402 | 1304.501 | 1426.62 | 366.02 | 0.3536 |

## Verification

I compared all 14 files and restored the expanded parent after removing the change. I replayed 24194304 contributions with two home labels. This checks addresses, values, order within each thread, visit wrap and final flush. I also ran the turn and signed product tests, including 20380 turns and 122280 ordered dots. Four optimized and sanitizer runs passed and the tests rejected 147 separately compiled faults for each candidate.

In each compiler 78 of 79 device functions match PR 2870. I checked both control paths in the changed function. There are two delayed reduction sites after multiply 88, eight terminal sites and six regular sites. The second version has four, eight and four. The saved operands stay outside registers 24 through 151 of the live accumulator. The CUDA 13 closing kernel goes from 4776 instructions to 4792 with 168 registers and no stack or spills. The local comparison has 4800. On CUDA 12 the frame grows from 16 to 24 bytes for both. All 79 staged functions match their local CUDA 12 builds.

I have no local GPU. I will compare the official scores, the last three trials, sampled clocks and the five starting temperatures.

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
