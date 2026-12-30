# Select a repeated sign by balancing signed product changes and weight changes

## Experiment

I am testing a different way to choose the order of weight rows. For each comparison byte I replace bit three with a second copy of the sign. Every other bit stays in its original position. The label is used only for the comparison of rows. Generation, all signed inference products and the fixed 26.5 second delay before CUDA stay unchanged.

I defined a cost for a pair of weights by multiplying both by the same signed input and counting the differing bits in the two 16-bit products. I averaged over every signed input. I then scored each label by the correlation of its Hamming distance with this cost and with the ordinary weight Hamming distance. I put equal weight on the two correlations and searched 6435 ways of selecting eight original bits with repetition. The winning choice uses bits zero, one, two, four, five, six and the sign twice. It scored 0.8090 and 0.8944 on the respective correlations.

I checked the labels using two initial synthetic pools, then eight new pools of 4096 rows of 4096 bytes each. Each pool had 128 additional query rows. I filled the pool before the queries using the high byte of mt19937 with seeds 214457, 357859, 832241, 447401, 732229, 265897, 589179 and 771411. In those 1024 nearest neighbor searches the new label lowered the mean product changes per byte from 7.41768 to 7.39903. It raised raw changes from 3.91987 to 3.92833. The upper-four choice from my PR 3056 gave 7.42155 and 3.94301. These are software costs on synthetic data. They cannot establish how the chip uses power.

Compared with PR 3056 this needs 80 MiB of labels in place of 40 MiB, and 32 panels in place of 16. The threshold uses a mean distance of 16384 and a variance of 10240 under independent fair bits. I checked the thresholds on 8192 inputs, every possible pair of bytes, 20480 full rows twice, 81920 sampled distances and all 32769 inputs to the quantizer. I built a second version with three copies of the sign. Both changed three device functions out of 80 when built under CUDA 12.8 and 13.4. I will compare the median and last three trials with PRs 3056, 3053 and 2957.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1484](https://github.com/Layr-Labs/tpow.fast/pull/1484) | akki-rock05 | 1306.810 | 1307.244 | 1409.39 | 367.03 | 0.4687 |
| [2429](https://github.com/Layr-Labs/tpow.fast/pull/2429) | akki-rock05 | 1312.493 | 1308.504 | 1406.55 | 366.34 | 0.6732 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2973](https://github.com/Layr-Labs/tpow.fast/pull/2973) | 0x471 | 1324.092 | 1323.228 | 1424.19 | 362.63 | 0.2724 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3027](https://github.com/Layr-Labs/tpow.fast/pull/3027) | 0x471 | 1325.211 | 1324.185 | 1427.03 | 362.03 | 0.2958 |
| [3029](https://github.com/Layr-Labs/tpow.fast/pull/3029) | 0x471 | 1324.163 | 1323.528 | 1425.81 | 362.36 | 0.2915 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3056](https://github.com/Layr-Labs/tpow.fast/pull/3056) | 0x471 | 1321.604 | 1320.342 | 1421.35 | 363.86 | 0.2916 |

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
