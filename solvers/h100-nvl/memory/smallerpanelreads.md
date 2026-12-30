# Use one request per activation panel in the two column opening clusters

## Experiment

In PR 3100 each second layer panel occupies six sectors spaced three sectors apart. A block in a two column cluster used to issue two requests to the same destinations, each reading half that panel. I enabled the wide input map for the middle and side kernels to combine these two requests. That change saves issuer work without changing which block fetches any byte. In the regular four column square two senders still share the work on a panel.

## What stays the same

The first nine sector box selects offsets zero, three and six. The second begins nine sectors later. A single eighteen sector box with step three selects the same six sectors in the same order. It starts at the same address and its nominal end matches the second short box. A panel holds 24576 bytes. The partner panel starts 256 sectors later. The same 88 activation slots occupy eleven dedicated pages. The amount of data delivered to each destination stays fixed. All stores, multicast masks, barrier arrival counts and expected byte totals, phase observations and weight owners stay as before.

I kept the same signed matrix multiplications, the placement of all activation and weight pages, the single distance writers, and the extra fourth layer phase wait on twelve ranks. The fixed 26.5 second pause before CUDA startup is the same for every worker.

## Checks and limitations

I extracted the active map setup and input addresses from device and host preprocessing for CUDA 12.8 and 13.4. The tests covered both step parities, 6144 request sets, 18874368 vector reads, 2048 vote patterns and 3072 unique stores per slot. The optimized and sanitizer tests agreed. Seventeen deliberate address errors were caught. Both eight unit host tests passed.

In each compiler the middle and side listings each go from eighteen three dimensional TMA load instructions to nine. In CUDA 13.4 the middle kernel falls from 2032 instructions to 1976 and the fused side kernel from 8720 to 8680. In CUDA 12.8 they go from 2184 to 2120 and 9320 to 9264. The regular square still lists 4056 instructions and uses 166 registers in CUDA 13.4. The map argument is larger and the encodings can differ. The other 73 device functions outside the six opening kernels matched in both compilers.

I also built a local alternative changing the regular square. The extra condition for alternating senders increased its listing by 24 instructions. I left that change out here. I have no local H100 result.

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
| [3070](https://github.com/Layr-Labs/tpow.fast/pull/3070) | 0x471 | 1322.112 | 1321.319 | 1421.55 | 363.43 | 0.2165 |
| [3100](https://github.com/Layr-Labs/tpow.fast/pull/3100) | 0x471 | 1320.882 | 1320.120 | 1421.76 | 363.27 | 0.3267 |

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
