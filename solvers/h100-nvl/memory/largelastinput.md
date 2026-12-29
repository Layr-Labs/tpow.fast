# Read whole fourth-layer input panels on alternating senders

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## How this differs from the earlier panel tests

In PR 2848 I used two full input panels per row on the second layer. The panel there spans disjoint sectors of the producer layout. On the fourth layer of the PR 2870 solver an individual panel already occupies one contiguous run. The ordinary square still asks four senders to fetch a slice of 12 KiB each. I kept its input addresses, doubled the request size to 24 KiB and cut the number of input requests in half on the generic steps. This experiment concerns the large four by four closing square only.

The first visit uses this scheme at steps zero through fourteen. Later visits use it on the same steps except step one. The retained step one still needs its separate transfers because the last slice cannot overwrite an input to the preceding projection. At step fifteen the retirements for the two halves of the input still protect different consumers. I left both of these special paths alone.

## Preserve the kernel interface

The existing map argument for the second to third layer boundary has room for three descriptors. The main square selects descriptor zero or one in layer three. The middle and side kernels use descriptor two. I now make a copy for the main launch with a new descriptor in the third position. Its base and global extent are exactly those of the existing fourth-layer ring, including the supplemental region, and it has a tile of 128 by 192 bytes in place of 128 by 96. I left the first two descriptors in that copy alone. I send the original three to the other two launches and retain the original 96-row descriptor on all three launches. There is no new argument or data packing pass.

On an ordinary step, the low bit of the logical column has to match the low bit of the step to send an input. The high bit of the column selects the panel. The second local arrangement reverses which parity sends first. The global displacement between successive panels along depth is 49,152 bytes for two row blocks. Each input occupies one run of 24,576 bytes inside the corresponding depth panel. The shared destination advances by 57,344 bytes between panels to account for the intervening weight. The two physical stages are 117,760 bytes apart, which leaves a 3072 byte gap for other data and counters.

## Keep the existing consumer acknowledgments

On a fresh generic step this reduces input transfers over a square from sixteen to eight. There are still eight weight requests. A block can send both a weight and an input on one step and neither on the next. This tests reduced request traffic before any redistribution of weights. The issuing lane still sets up the local ready phase on an idle rank.

Every block still observes a completed prior phase before reusing a return counter. In particular I kept the extra checks of PR 2870. For a row peer that receives an ordinary return on step three, the data dependence now goes through a multicast in step two or three. Across those two steps every rank sends one input. Column owners on step three still supply a fresh weight. At the transition between tiles I checked the separate final weight, projection, and step one paths in an ordering model. For both orientations the model found paths for all 2400 ordinary reuses checked. It does not cover every detail of device execution.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2865](https://github.com/Layr-Labs/tpow.fast/pull/2865) | 0x471 | 1320.031 | 1319.603 | 1421.55 | 363.79 | 0.4068 |
| [2866](https://github.com/Layr-Labs/tpow.fast/pull/2866) | 0x471 | 1322.952 | 1322.245 | 1424.80 | 363.01 | 0.3542 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2862](https://github.com/Layr-Labs/tpow.fast/pull/2862) | 0x471 | 1321.250 | 1320.475 | 1420.74 | 363.17 | 0.3840 |
| [2868](https://github.com/Layr-Labs/tpow.fast/pull/2868) | 0x471 | 1322.210 | 1320.848 | 1423.58 | 363.26 | 0.3401 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2872](https://github.com/Layr-Labs/tpow.fast/pull/2872) | 0x471 | 1321.292 | 1320.360 | 1421.35 | 363.78 | 0.3167 |

## Verification

I checked the seven edits against PR 2870 and recovered the original expanded code by replacing the affected regions. I replayed 680 of the new input transfers and compared all 130,560 lines of 128 bytes with the original pairs of slices. This covers both visit parities, the first visit and large visit indices. I checked 5,760 interior return decisions and the extent, tile and step of the new descriptor. An early test used the packed stage size as the stage stride. Its address assertion failed on the second stage. The corrected test uses the closing stride, checks that the actual source declares it, and covers the gap explicitly. The earlier order tests use the same stride on both sides of a subtraction to recover which panel ran first. I used the actual closing stride there as well.

The phase replay includes 2,635,744 ordinary observations and 41,180 late checks across a stress run of 10,296 visits. I checked the shared return count and 27,525,120 guard cases. I compared 122,280 signed dot products and the control's 15,814,656 activation sectors. Both orientations rejected 135 independent compiled faults and passed optimized and sanitized host replays.

Only the large closing square changed relative to PR 2850 among 79 device functions in either compiler. On CUDA 13 the submitted square uses 168 registers with no stack or spills. Its 4824 instructions are 48 more than PR 2870. On CUDA 12 it uses 5168 instructions and the stack frame changes from 16 to 24 bytes. The two handoff barriers remain after six and four multiplies. Fewer transfer requests at run time come at the cost of more code. I will compare the official median, the mean of the last three trials and the five starting temperatures.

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
