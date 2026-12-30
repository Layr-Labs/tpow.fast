# Pack four bits per weight for row ordering and keep all eight bits for inference

## Experiment

I used the archived sources in PR 3053 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I want to separate the choice of bits used for ordering from the work spent comparing rows. Each of the five ordering matrices now has 2048 bytes per row. One block reads a row of 4096 original bytes, packs two adjacent words into one and sums the number of selected ones. The first 4096 rows hold columns of W1. The next four groups hold rows of W1 through W4. The extra buffers take 40 MiB plus 40 KiB. Every signed product still consumes the original eight bits and the generation code is unchanged.

I moved the acquire on each later layer to the block that packs it. One lane polls the same counter after the same launch event, then synchronizes its block. The comparison grid follows packing in the same stream. It keeps four blocks per cluster and three stages. Both its operand loop and its credits for future loads now stop at 16 panels. Distances range from zero to 16384, centered at 8192 for independent random bits. I subtract 7552 and shift right by two before clipping to a byte. A standard deviation of 64 bits then maps to 16 byte levels.

The packing pass adds an extra launch, reads the source rows again and delays the first comparisons. A shorter comparison loop can help only if it saves more time than those costs and any loss in ordering quality. I kept the original 26.5 second delay before CUDA startup. I will compare the five-trial median and the last three timed positions against PRs 3053 and 3027.

I built the upper and odd selections under CUDA 12.8 and 13. I checked all 65536 byte pairs, 20480 rows twice per selection, 81920 sampled distances and 16385 quantizer inputs with optimized and sanitized host tests. Separate checks on the compiler input rejected 18 deliberately broken variants. The cluster model checked 61440 transmissions, 49920 returns and 12480 stage votes per selection. The GPU score and audit remain to be measured.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2973](https://github.com/Layr-Labs/tpow.fast/pull/2973) | 0x471 | 1324.092 | 1323.228 | 1424.19 | 362.63 | 0.2724 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3027](https://github.com/Layr-Labs/tpow.fast/pull/3027) | 0x471 | 1325.211 | 1324.185 | 1427.03 | 362.03 | 0.2958 |
| [3029](https://github.com/Layr-Labs/tpow.fast/pull/3029) | 0x471 | 1324.163 | 1323.528 | 1425.81 | 362.36 | 0.2915 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | Pending at preparation | — | — | — | — |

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
