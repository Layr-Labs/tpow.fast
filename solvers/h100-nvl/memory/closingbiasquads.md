# Load four adjacent bias words in both closing layers

## What changed

I used PR 2962 as the control for the two regular closing layers. They used 64-bit shared loads for bias pairs. Adjacent pairs in one thread came from separate addresses with six other words between them. I now prepare those two pairs together. The main square reads four words at once. The middle and side roles still use the old table and the old pair offsets. I leave the input tiling, weight order, all the matrix instructions, stage ownership and the five distance matrices alone.

The goal is to reduce the number of load instructions around the integer packing work. The extra writes at setup, the longer lives of some registers and the stricter order of some multiplies all count against that saving. There is also no guarantee that the old reads were on the critical path. I compare the same functions on two compilers before timing, then use the official median and the mean of the final three rates to judge the result.

## Data layout

Preparation already allocates two tables of 4096 words for each hidden layer. I populate the second table for the third and fourth layers using the same index transformation as the opening. Within each sixteen-word group, bits one and two move up one place and bit three becomes bit one. It preserves bit zero, so the existing interchange of the two words in a pair still applies. The selected square receives a 256-word tile from the second table. The other roles receive the first. The byte counts at the completion barriers are unchanged.

For pair j and lane modulo four equal to q, the old offset is 8j + 2q. The new offset is 16 floor(j/2) + 4q + 2(j mod 2). Every even j starts at a multiple of four words. The four-word vector contains the two pairs in order. Layer three consumes them in groups of eight pairs and layer four in groups of four. Both starts are multiples of sixteen words. This also works for the final pair where the high two words are the final two entries of the tile for lane three.

I reduced the retained counts for the main square from ten to eight and from five to four respectively. The actual fourth layer setting comes from TPOW_KEEP_L4, despite an older comment by the third layer setting. In layer four I fetch both remaining vectors for a group before its first multiply and use the existing scheduling boundary after every two groups except the last. A first version needed a stack frame in the newer compiler. This version fits without a frame. I kept the third layer scheduling setting at zero.

## Checks

I replayed the writer, both table offsets, initial pair selection and later reads using the device expansions from CUDA 13 and 12. For the third layer, I labeled every original element by its channel and compared 1769472 pairs in the three roles after the word interchange. For the fourth layer, I used 32-bit test words, checked single writers and 16-byte alignment, and compared the packed bytes to a scalar result for every row of each group. This covered 196608 writer checks, 258048 initial pair checks, 1376256 shared reads and 1769472 packed results. I used the actual multiplier, unsigned wraparound and the three byte permutation masks from this source.

The optimized runs agreed with the address and undefined behavior sanitizer runs. I also injected twelve wrong third layer selections and twelve wrong fourth layer layouts, loads or pack choices. Each failed an assertion. The two sets of eight host vectors passed. I repeated the handoff, first and last stage, cluster return and distance address checks. The host checks cover the arguments and selected paths. They cannot establish GPU scheduling or give a GPU time.

## Device code comparison

I compared all 79 device functions with PR 2962. On each compiler 77 had identical instruction encodings and resources. The two differences were hidden weight preparation and the regular closing kernel. Its CUDA 13 code went from 4776 instructions at 168 registers to 4728 at 167. Both have zero stack use. The counted shared loads changed from 64 LDS.64 and two LDS.128 to 34 LDS.128. The warpgroup arrival and dependency wait counts remained 23 and 31. CUDA 12 changed from 5112 to 5072 instructions at 168 registers. Its stack went from 16 bytes to zero. These are counts in the static instruction stream. They do not measure warp stalls.

The fixed 26.5 second delay is identical before CUDA in each worker. The code does not inspect the GPU temperature or select a trial. A difference within the spread of previous identical-code runs will require a repeat.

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
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2964](https://github.com/Layr-Labs/tpow.fast/pull/2964) | 0x471 | 1324.475 | 1323.546 | 1427.03 | 363.12 | 0.2082 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |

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
