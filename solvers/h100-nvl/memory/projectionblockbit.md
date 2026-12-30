# Move the projection slot bit on the independent four-block solver

## Experiment

I used the projection buffer addresses of jrusakie in PR 3165 on a different configuration. I began from my PR 3053 with independent 8 KiB projection weight requests. This control matches all 79 local CUDA 13.4 functions of my PR 3022. It retains the page order of PR 3053 without the extra grouping in PR 3022. Compared with PR 3165 I use four-block distance clusters, my original embedding panels and the extra wait from PR 2870, among other differences.

PR 3165 gained 1.970 TOPS over PR 3157. Each of the five trial positions improved. The differences were 2.01, 2.07, 1.97, 1.12 and 0.53 TOPS. Four of those workers began one degree colder and one began at the same temperature. Against PR 2957 the five gate temperatures matched, the median gained 0.085 and the last three averaged 0.477 lower. This left some uncertainty about the size of the benefit on another configuration.

## Address mapping

I compared PR 3157 and PR 3165 and applied their complete difference in tpow_solver.cu to my independent control. Three lines change code and three update the comments. The second bit of the slot moves from address bit 18 to 14. The second bit of the block moves in the opposite direction. One change is in the host loop that builds the per-warp offsets. The device function for individual blocks has to agree with the table. Both the host and the device use the same slot calculation.

This preserves the choices for the page and the home half because neither bit is in mask 0x0ab000. All addresses remain within one aligned 2 MiB page. Each of eight slots holds four rows with twelve warp regions of 2048 bytes per row. The total live data are 768 KiB. I kept all eight additions in the original order at byte offsets zero through 1792 in steps of 256. In a separate build I also tried reversing the three pair index bits.

## Independent check

I modeled each producer using the new block and slot expressions. On the reader side I reconstructed the original byte offset of the 16-byte vector from its logical coordinates. I then exchanged bits 14 and 18 on that complete address and checked both halves of the vector. All 98304 destination sums had sixteen distinct sources under each of two page polarities. The comparison used full 64-bit addition with carry across the two words. Both orders passed. The two comparisons across both placements caught 52 deliberate changes. Those included leaving out either half of the address exchange and restoring both old bits. I ran this test normally and with address and undefined behavior sanitizers.

## Local builds

In each toolkit four of 79 device functions change. The regular closing function uses the tables and retains all its instruction words. It has 4664 static instructions on CUDA 13.4 and 5016 on CUDA 12.8 with 168 registers. The combined side function, the clear kernel and two consumers that compute individual addresses use a few more instructions. On CUDA 13.4 the respective increases including padding are eight, 24, eight and 32. All 79 functions there have zero stack frames and zero local allocation. In the separate build with reversed pair index bits another four instruction texts change in the regular closing function. My checker rejected 24 instruction corruptions for each order and each toolkit.

I checked the two sets of eight host vectors, the 1048576 vector destinations of each of the five matrices, the activation addresses, prefetch coverage and cluster handoffs. I also reversed my edits on both preprocessed device sources and compared them to my control. These are local checks. There is no local H100 timing.

The elected lane of warp zero still performs the additional observation from PR 2870. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3163](https://github.com/Layr-Labs/tpow.fast/pull/3163) | 0x471 | 1323.622 | 1323.287 | 1423.99 | 363.18 | 0.2170 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |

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
