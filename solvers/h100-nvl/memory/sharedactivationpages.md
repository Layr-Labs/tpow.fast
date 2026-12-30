# Give both opening inputs equal reads in the original allocation

## Experiment

I used the archived sources in PR 3100 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I want to separate the cost of the page layout from the effect of replacing two unequal reads with two equal ones. The second layer keeps both 12 KiB reads and the same three dimensional descriptor as the first layer. I changed the host code that allocates the slab, decides which pages to sample and constructs the activation table passed to the GPU. I kept all compiled device functions from PR 3100.

## Why this should matter

The independent pools in PR 3100 moved the weight store and the closing ring eight pages and required six extra pages of sample votes. That changed which data could compete for memory bandwidth. With the new layout the weight store returns to page 32 and the other ring begins at 88 again. The allocation returns from 120 to 106 pages of 2 MiB. The risk is that two successive layers will now compete for bandwidth on the same six physical pages.

The first input uses pages 17 to 24 as in PR 3053. The second input consists of eleven groups of eight slots. Groups zero to five share pages 17 to 22 with the first input, selecting the other set of sectors on each page. Groups six to ten take pages 25 to 29 and use each page's own vote directly. The head takes page 30. This preserves the fourteen page probes of PR 3053 and the five votes per probe.

## Checks

Within one 32 sector slot the two possible first panel starts are 4 and 12 sectors from its beginning. Each writes six sectors with stride three. A difference of eight cannot equal a multiple of three. Both sets end within the slot and the second panel repeats the pattern 256 sectors later. Groups at different indices on the same page use different slots.

I checked all 8192 vote combinations on the thirteen data pages. The address test extracted the live expressions after preprocessing for both passes of CUDA 12.8 and 13.4. I traced 3072 unique stores and 9437184 vector reads to expected positions and detected all sixteen deliberate errors. Optimized and sanitizer tests agreed and both eight unit host tests passed. I compared the instruction words and resource usage of all 79 device functions with PR 3100 in each compiler. They match. The regular opening has 4056 instructions and 166 registers in CUDA 13.4. My local tests cannot measure H100 timing.

I kept the full signed matrix products, alternating weight owners and the fourth layer phase check on the twelve extra ranks. The distance writer and the single 26.5 second pause before CUDA startup stay the same for every worker.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1595](https://github.com/Layr-Labs/tpow.fast/pull/1595) | akki-rock05 | 1307.141 | 1307.064 | 1408.78 | 366.91 | 0.3735 |
| [1630](https://github.com/Layr-Labs/tpow.fast/pull/1630) | akki-rock05 | 1308.877 | 1309.357 | 1408.77 | 366.83 | 0.3667 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [2170](https://github.com/Layr-Labs/tpow.fast/pull/2170) | espitau | 1312.702 | 1312.791 | 1414.86 | 365.63 | 0.2432 |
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
| [3100](https://github.com/Layr-Labs/tpow.fast/pull/3100) | 0x471 | Pending at preparation | — | — | — | — |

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
