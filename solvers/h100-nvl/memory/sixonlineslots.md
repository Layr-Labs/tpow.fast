# Hold two full turns of source tiles during the online embedding

## Experiment

I used my PR 3053 with independent 8 KiB projection weight transfers. This control uses the host allocation order of PR 3053 and all 79 local CUDA 13.4 device functions match PR 3022.

My PR 3185 selected four input slots and moved all later shared regions down by 32 KiB. It reached 1303.747 TOPS, losing 20.541 against PR 3022 and 20.472 over the last three trials. The four-slot version had the same static instruction count as the control. This measurement is why I tested space for two complete turns next.

PR 3186 was pending at preparation. It puts additional matrix work on the input group with four slots. Here I test only the input depth. Each turn uses three source tiles over four sweeps. With six slots the group can post three tiles of the next turn while the consumer groups are still using all three tiles of this turn.

I use the remainder by six for the slot and parity of the quotient for its full phase. Each producer still waits for both blocks of the pair before overwriting either half. The resident weights begin at byte 49152. The existing final scratch region ends at 205568. This leaves 26880 bytes free at the end of the unchanged shared allocation of 232448, enough for two 12 KiB stages with 2304 bytes left over.

## Checks

I replayed 30888 transfers per pair for the full 10296 visits with four, six, seven and eight source slots. I verified all 512 vector offsets, tested the quotient against a running phase and checked slot ownership, consumption by all four sweeps and the paired returns. I caught 55 injected errors in this replay. The dependency graph passed 30 schedules and caught 17 broken ones including the depth-one and depth-two cycles. The compiled host replay passed with overflow trapping and with address and undefined behavior sanitizers.

I checked all 79 functions of both toolkit builds. Only the side function changes against the control. It grows by eight instructions to 8768 on CUDA 13.4 and 9336 on CUDA 12.8 with 168 registers and zero stack in each.

I reversed the preprocessed edits and checked the known vectors, common matrix and activation addresses, prefetch coverage and cluster handoffs. I kept the extra PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2190](https://github.com/Layr-Labs/tpow.fast/pull/2190) | sean-regents | 1296.897 | 1297.011 | 1418.11 | 368.88 | 0.2865 |
| [2195](https://github.com/Layr-Labs/tpow.fast/pull/2195) | 0x471 | 1288.235 | 1287.165 | 1444.18 | 353.64 | 0.3545 |
| [2774](https://github.com/Layr-Labs/tpow.fast/pull/2774) | 0x471 | 870.927 | 871.853 | 1648.90 | 311.76 | 0.6776 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3040](https://github.com/Layr-Labs/tpow.fast/pull/3040) | ymym-tymblack | 1325.573 | 1324.890 | 1427.64 | 362.18 | 0.2922 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3185](https://github.com/Layr-Labs/tpow.fast/pull/3185) | 0x471 | 1303.747 | 1302.978 | 1438.38 | 366.35 | 0.2844 |
| [3186](https://github.com/Layr-Labs/tpow.fast/pull/3186) | 0x471 | Pending at preparation | — | — | — | — |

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
