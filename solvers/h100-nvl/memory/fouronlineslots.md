# Compact the online embedding source ring to four slots

## Experiment

I used my PR 3053 with independent 8 KiB projection weight transfers. This control uses the host allocation order of PR 3053 and all 79 local CUDA 13.4 device functions match PR 3022.

The online embedding allocates eight 8 KiB source slots. The four-slot default describes the other path. I changed the online selection to four and moved everything after the slots down by 32 KiB. I kept the size of the shared allocation, all resident weights, the existing work of the third group and the number of visits. This test measures the cost of making space for a second use of the embedding blocks.

Each source tile has two halves. Both blocks produce one half into their own slot and into the corresponding slot in the other block. The two compute groups consume three successive tiles over four sweeps. Both blocks must signal that a slot is empty before it can be reused. With two slots the producer could wait on the first input before sending the third input that the consumer needs. Four slots allow these three tiles and one more while retaining a mask and shift for the slot and phase.

I also compiled a comparison that retains the original weight address. That version leaves a gap ahead of the weights. Here I use one continuous free region at the end. The first weight now starts at 32768 bytes. The last occupied region ends at 189184 inside the allocation of 232448, leaving 43264 bytes. This is room for three 12 KiB transfer stages and 6400 additional bytes. No new operations use it yet.

## Checks

I replayed 30888 transfers per pair for the full 10296 visits. I checked the 512 vector offsets, slot phases and both releases, including reuse after wraparound. The replay caught 26 changes to the input or storage model. I separately checked the dependency graph on 18 valid schedules and 11 broken ones, including cycles at depths one and two. The extracted replay passed with overflow trapping and with address and undefined behavior sanitizers.

Only the function shared by the embedding and the narrow second layer blocks changed in each toolkit. I counted 8760 instructions on CUDA 13.4 and 9328 on CUDA 12.8 in both control and candidate. Each uses 168 registers with no stack and 66 static integer matrix instructions. Recompilation changes branch targets and register placement even at the same length.

I reversed the preprocessed edits and checked the known vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I kept the extra PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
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
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3040](https://github.com/Layr-Labs/tpow.fast/pull/3040) | ymym-tymblack | 1325.573 | 1324.890 | 1427.64 | 362.18 | 0.2922 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |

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
