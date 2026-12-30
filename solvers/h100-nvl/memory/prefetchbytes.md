# Select the third layer prefetch offsets with one byte permutation

## Experiment

I reduced the work that selects the line for each regular third layer prefetch. Of the 275 scored sources I inspected from PR 2794 through PR 3101, 255 defined the burst flag as one. Of those, 253 contained the original shift with constant 177405952 in the prefetch helper. I found no use of prmt in that helper across the 275 sources. The goal is to preserve the same requests, including their issue steps, while spending fewer instructions on the addresses.

## Lookup

The regular clusters numbered four, five and six issue prefetches on steps zero, four, eight and twelve. Their future inputs are one, two and three steps ahead respectively. The original code shifts a four bit table by four times the cluster number and masks the result. Its selected values are 3, 9 and 10. After shifting left by five these give the XOR changes of 96, 288 and 320 in units of 128 bytes.

I used the generic byte permutation with first input zero and second input 0x000a0903. With the cluster number as the control, selector four, five or six takes the required low byte from the second input. All three higher selectors are zero. They take zero from the first input. The left shift, address XOR, issue predicate and original low cache retention then apply as before. The regular activation stores and demand loads are unchanged.

## Measurements and checks

In CUDA 13.4 the regular closing kernel shrank from 4696 instructions to 4680. It still uses 168 registers with no stack. In CUDA 12.8 it shrank from 5040 to 5032 with 168 registers and an eight byte stack. In each build the large third layer loop lost eight instruction positions and retained 80 matrix instructions. The listing still has five three dimensional prefetch instructions. The remaining 78 device functions match the control in each compiler.

I checked the active address expressions from both compilers. I tested 3953664 prefetch requests and 11860992 sector destinations with both visit directions. The original expression agreed on every issued line. All 38 deliberate errors were detected. Both eight unit host tests passed. I kept the full signed matrix products, the original writer assignment, the six activation handles per group, every fourth layer phase observation, and the same fixed 26.5 second pause for all workers. The smaller listing may still have the same critical path. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2913](https://github.com/Layr-Labs/tpow.fast/pull/2913) | 0x471 | 1320.703 | 1319.936 | 1424.59 | 363.79 | 0.3738 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3078](https://github.com/Layr-Labs/tpow.fast/pull/3078) | 0x471 | 1321.685 | 1320.826 | 1419.66 | 363.75 | 0.2673 |
| [3090](https://github.com/Layr-Labs/tpow.fast/pull/3090) | 0x471 | 1321.162 | 1320.728 | 1420.95 | 363.35 | 0.2672 |
| [3092](https://github.com/Layr-Labs/tpow.fast/pull/3092) | 0x471 | 1321.812 | 1320.828 | 1419.73 | 363.60 | 0.2826 |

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
