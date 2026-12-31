# Separate the reader returns from the embedding publications

## Counter placement

I adapted the cumulative input handoff from jrusakie in PR 3191. I kept the original synchronization allocation and clearing interval, including the admission counters and the Y1 rows. I changed the arrangement and use of the front input counters in that allocation. I want to learn whether the updates from 32 readers interfere with polling the two writer words when they occupy the same sector.

I use one 128-byte row per input pair. Two independent 32-bit publication words start the row. The next 32-byte sector holds two cumulative release counts. Each has one increment per first-layer reader that retires the corresponding half. The earlier PR 3191 placed all eight words in the same sector. I also made a local comparison with one sector per pair. The two versions have identical control flow in the source.

## Ownership and ordering

The original four embedding blocks produce all 10296 strips of a full batch. No hidden matrix operations move between blocks. The first input request needs only physical column zero of the first sweep. I publish one from that writer and then both writers publish their own completed sweep counts after sweeps 1 and 3 of each visit, numbered from zero. The minimum becomes two at the first half, four at the second, six at the next first half and so on. The physical writers stay fixed when the channel order changes on odd turns.

Each later poll waits until the smaller of the two independently acquired words reaches the requested half. Both counts are monotone. An older value can delay a poll, and no writer can reuse the half being read until the reader contributes its return. Reusing the first or second half on visit i requires 32 times i releases in the associated counter. Neither writer can pass a half to those readers without its partner. The final cumulative count is 329472 per half. I kept both the proxy fence after the acquire and the release of reader credits at the existing steps six and fourteen.

## Checks

I replayed both layouts with expressions extracted from their CUDA sources. For each layout I checked 988448 pairs of poll values, the first load, every possible last visit up to 10296 and the transfer order from schedule.cuh. Across 44 schedules with uneven progress there were 245820 publications, 15729664 checks of stored column groups and 3932416 reader returns. I allowed the writer to advance between reads of the two words. I rejected six deliberately incorrect cases per layout. Both replays passed the address and undefined behavior sanitizers.

I ran the supplied known vectors, common matrix, activation, prefetch and cluster checks. The first implementation kept the output pointer across the loop using an eight-byte stack slot. I kept it offline. In this version the owner index passes through a register constraint before forming the pointer at publication.

Compared with my independent projection control derived from PR 3053, the regular opening and embedding functions are the only two that change among 79 per toolkit. On CUDA 13.4 they have 4112 and 8760 instructions respectively. The reader uses 167 registers and the producer uses 168. Neither uses the stack. On CUDA 12.8 the counts are 4496 and 9328 with the existing 32-byte reader stack and zero producer stack. I checked the three static 64-bit acquire loads, the unsigned minima, comparison branches, proxy fences and the publication after the writer barrier.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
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
| [3190](https://github.com/Layr-Labs/tpow.fast/pull/3190) | 0x471 | 1088.188 | 1088.034 | 1630.88 | 347.39 | 0.5184 |
| [3191](https://github.com/Layr-Labs/tpow.fast/pull/3191) | jrusakie | 1325.053 | 1324.199 | 1422.97 | 362.79 | 0.2647 |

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
