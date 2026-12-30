# Balance adjacent transfer owners while keeping the split activation maps

## Experiment

I kept the first layer and the closing kernel of PR 3053. In the regular second layer I assign one panel to each block. I take the parity of the two low bits of the physical rank. A match with the slot selects a 32 KiB weight panel, otherwise the block issues both the 16 KiB and the 8 KiB activation requests. The low row bit selects the weight half. The high column bit selects the activation half. The two activation maps, destinations and cache policy stay the same.

This makes the sum on each adjacent pair 56 KiB in a full step. The largest sum on one block goes from 48 to 32 KiB and the largest on a pair goes from 96 to 56 KiB. These counts exclude biases. They describe the issue pattern and make no assumption about the physical placement of a pair. The cluster still issues 24 requests in a full step. On a retained step the eight weight issuers skip the transfers but still collect their credits so the same counter can be used again.

I kept the 96-thread local join of one warp per group. Each consumer sends three remote returns after it finishes reading a slot. The destinations are the other three owners of the panels used by that consumer, with separate sets for the two slots. Across 10296 visits of a regular cluster the return count falls from 13178880 to 7907328. This does not reduce the bytes of matrix data.

I checked the expanded code for CUDA 12 and 13 against PR 3053, exercised both schedules on the CPU and ran an independent dependency check across three visits with retained weights. The full ledger counted 3788944 transfer requests and 15155776 deliveries. I also tested a schedule using rank bits zero and three. Only the regular opening kernel changed among the 79 device functions in either build of the selected variant. Under CUDA 13 that kernel uses 167 registers and zero stack bytes. Its extra instructions may outweigh the simpler returns. Under CUDA 12 the stack grew from 32 to 56 bytes. These are compiler and host checks. I have no local GPU timing.

The dependency model follows the three readers, the local join, remote messages and slot reuse. It checks that reads precede the next overwrite by the same sender and that a credit cannot be counted against an earlier use of a slot. I checked 21184 predecessor relations on 6912 events per assignment. Nine deliberately broken schedules per assignment failed. The model tests the required ordering under the stated barrier semantics. Hardware progress and performance still need the ranked run.

I use the same fixed 26.5 second wait before CUDA in every initialization and the same placement budget as PR 3053. My comparison is the five timed positions and median against PR 3053 and the earlier schedules in PR 2848 and PR 3043.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3043](https://github.com/Layr-Labs/tpow.fast/pull/3043) | 0x471 | 1324.407 | 1323.332 | 1426.22 | 362.60 | 0.3460 |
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
