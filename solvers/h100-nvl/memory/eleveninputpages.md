# Use two equal reads for the second input and give it eleven pages

## Experiment

I kept the first layer layout and changed how the second layer reads the output of the first. In PR 3053 the two requests for each 24 KiB panel were 16 KiB and 8 KiB. I used the existing alternative branch for two 12 KiB reads and gave it enough disjoint storage under the current single allocation. I wanted a simpler issuer and the same descriptor for both layers. The amount of requested data is unchanged.

## Address mapping

Each of the 88 slots holds two 24 KiB panels. Each panel occupies six 4 KiB sectors spaced three sectors apart. The second panel starts 256 sectors after the first. For the two reads the descriptor starts at offsets zero and nine sectors. A nine sector box with step three selects three sectors. Within each 2 MiB page the starting sector of the first panel ranges from 4 to 236. Even the last nominal box ends by sector 509.

The original global allocation for the weights and rings covered 106 pages. I use 120 pages. Page 16 holds the side copy, pages 17 to 24 the first input, pages 25 to 35 the second input and page 36 the head ring. I moved the weight store to page 40 and the other ring to page 96. This leaves their relative distance unchanged. The ring probes still take five votes and 100 of the 112 main block ranks suffice for the twenty pages.

## Checks

I tested the table logic extracted from both host and device preprocessing in CUDA 12.8 and 13.4. I covered all 2048 vote patterns for the eleven second input pages. I checked the first eight pages independently of these bits. I followed all 3072 distinct vector stores per logical pair through both reader shapes, for 9437184 vector checks across slots and visit parities. The optimized and sanitizer tests agreed and all sixteen deliberate address errors were caught. Both eight unit host tests passed.

The regular opening kernel in CUDA 13.4 has 4056 instructions and 166 registers against 4096 and 167 in PR 3053. Both have zero stack. The CUDA 12.8 version has 4432 instructions and 24 stack bytes against 4488 and 32. I have no local H100 result. The change costs fourteen more pages and six more page probes. I retained the signed matrix products, alternating weight owners, all votes on the projection handoff and the extra phase observation on twelve fourth layer ranks. Every worker keeps the same 26.5 second pause before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1595](https://github.com/Layr-Labs/tpow.fast/pull/1595) | akki-rock05 | 1307.141 | 1307.064 | 1408.78 | 366.91 | 0.3735 |
| [1630](https://github.com/Layr-Labs/tpow.fast/pull/1630) | akki-rock05 | 1308.877 | 1309.357 | 1408.77 | 366.83 | 0.3667 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [2213](https://github.com/Layr-Labs/tpow.fast/pull/2213) | espitau | 1310.131 | 1310.727 | 1409.80 | 365.86 | 0.1970 |
| [2500](https://github.com/Layr-Labs/tpow.fast/pull/2500) | 0x471 | 1310.548 | 1309.442 | 1408.58 | 366.06 | 0.8180 |
| [2534](https://github.com/Layr-Labs/tpow.fast/pull/2534) | zereraz | 1312.044 | 1312.002 | 1412.03 | 365.75 | 0.2192 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |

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
