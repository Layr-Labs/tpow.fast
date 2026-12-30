# Place the compact third-layer ring across six spare activation pages

## Experiment

In PR 2999 the regular third layer writes a small, partly overlapping ring before the fourth layer reads it. I put each of its six planes on a spare page of the activation allocation, with the opposite partition choice to the second layer. The aim is to shorten the fourth layer's path to the data. A constant memory lookup or a poorer partition choice could offset the gain.

I started with the idea of a consistent home for these transfers in PR 2986. PR 2996 tried dedicated pages and failed. This version needs no extra allocation, probe, mapping or tensor descriptor. The same 160 distinct tile positions still occupy 3.75 MiB. The two visits use 64 positions once and 96 twice. This keeps the original relationships between writes that reuse a location. There is no change to the credit order.

## Exact scope

A full batch uses 39 times 264 strips. There are 81 groups of six 128 MiB handles. Each handle contains 64 pages of 2 MiB. I use page 63 of each handle in the final group. The first chosen page starts at 61,566 MiB. The largest dense region ends at 61,440 MiB and the last page ends exactly at the end of the allocation at 62,208 MiB.

I compute 256 line offsets after the physical page order is known. Each starts from the original output byte offset divided by 24 KiB. I exchange the two low bits of this index so paired panels are 16 KiB apart. I use the last page bit and the same page mask to select one 4 KiB sector of each pair. The producers use the table only for regular output. The regular fourth layer uses the same table at all five load sites and the existing three-plane descriptor. Address reconstruction uses wide multiplication.

I keep nine closing bias pairs in registers. Carrying ten with the new lookup produced an eight-byte local frame on CUDA 13 in a preliminary build. I kept the original opening path of PR 2999, including its initial observations, embedding transfer, fixed 26.5 second wait before CUDA and 1.5 second cutoff on activation mapping. The wait and cutoff apply equally to all workers.

## Checks

I compiled the production path for sm_90a using CUDA 12.8 and 13.4. The opposite and matching parity versions passed eight host tests on each suite. For each compiler they match each other in all 79 device functions and match PR 2999 in 75. Three closing shapes and one packing kernel changed. The main square closing path has 4680 instructions on CUDA 13 and 5056 on CUDA 12, 168 registers and zero stack bytes on both.

I checked 61,776 activation page references and replayed the producer and consumer address expressions on both phases and both page bits. For each version I matched 786,432 writes of 16 bytes to the same number of reads over 1,024 three-plane requests. A separate forward and reverse index checked the old aliases word for word. The optimized and sanitized runs agreed and the replay detected all 26 injected faults per version.

These were local CPU and compiler checks. I have no local GPU result. The ranked trial must establish correct execution and measure the effect on throughput.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2969](https://github.com/Layr-Labs/tpow.fast/pull/2969) | Phoenix0075 | 1324.833 | 1324.393 | 1426.62 | 362.11 | 0.2019 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2986](https://github.com/Layr-Labs/tpow.fast/pull/2986) | ymym-tymblack | 1322.586 | 1321.456 | 1423.99 | 362.60 | 0.2501 |
| [2996](https://github.com/Layr-Labs/tpow.fast/pull/2996) | 0x471 | Failed | — | — | — | — |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3001](https://github.com/Layr-Labs/tpow.fast/pull/3001) | ymym-tymblack | 1321.668 | 1321.437 | 1423.18 | 362.69 | 0.2711 |
| [3005](https://github.com/Layr-Labs/tpow.fast/pull/3005) | 0x471 | 1324.014 | 1323.514 | 1424.59 | 362.86 | 0.3022 |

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
