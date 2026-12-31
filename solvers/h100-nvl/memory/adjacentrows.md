# Place the four row counters of each pass in adjacent sectors

This tests the spacing between four global progress words. Each of the regular opening and closing passes uses one counter for each row. The original addresses are 128 bytes apart. Here they are 32 bytes apart. Each word keeps a separate sector. The four words now lie in the same aligned 128 byte region. This could improve locality, or updates to different sectors of the same line could interfere with one another.

I kept the original allocation and the starts of all supplemental arrays. A separate constant gives the row pitch in words. The thirteen source expressions include the first reader check, the repeated checks, the producer retry, the publication and the last use of the ring. All regular accesses select the new pitch. The fallback per-visit path keeps its existing offsets. No release, acquire, proxy fence, contribution size or wait threshold changes. For a zero-based visit i the regular reader still needs 64 times i plus 48 credits. Reuse requires 64 times i plus 64.

I compared the old pitch of 32 words with eight and sixteen words. The latter two touch one and two aligned regions respectively. I chose the more compact arrangement to test the largest difference. My counter model compared both sets of addresses after each contribution with shuffled row order, individual credits and groups of eight. Each test covered 2635776 credits in each pass across the 10296 visit upper bound. I checked the ranges against the original reservations and verified that all four sectors remain distinct. The replay rejected eighteen damaged sources per version, including every individual access reverting to the old pitch.

On CUDA 13.4 only six functions changed against my independent projection control. Their instruction counts and resources stayed the same. In the disassembly I found eleven shifts by the new logarithm of the word pitch, two shifts before masks, and four masks. Every other line matched. CUDA 12.8 showed these constant changes and an additional register rename on two lines only in the intermediate sixteen word version. All 73 remaining functions matched their controls. My replay also rejected 94 altered listings overall. I ran both host fixtures and rechecked the transfer, activation and synchronization models. I have no local H100 timing.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [848](https://github.com/Layr-Labs/tpow.fast/pull/848) | dadon | 1292.159 | 1292.890 | 1410.20 | 369.68 | 0.2002 |
| [850](https://github.com/Layr-Labs/tpow.fast/pull/850) | dadon | 1298.799 | 1298.201 | 1403.72 | 368.18 | 0.5662 |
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
