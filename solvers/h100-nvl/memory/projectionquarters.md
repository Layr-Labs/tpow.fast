# Spread each slot of the projection ring through four quarters of its page

## Experiment

I used my PR 3053 with independent 8 KiB projection weight transfers. This control matches all 79 local CUDA 13.4 functions of my PR 3022. I kept the original page selection pass without the refinements of PR 3022.

The projection puts eight slots in one aligned 2 MiB page. Each slot contains four row groups with twelve warp regions of 2048 bytes each. A pair of warp regions fills a 4 KiB sector. Thus a slot occupies 24 sectors. I wanted to see whether spreading a single slot more widely within that page reduces the cost of the additions and the subsequent reads.

The original slot bits are 16, 18 and 20 in order from low to high. Bit 14 belongs to the sector number within a slot. jrusakie exchanged 14 and 18 in PR 3165 and gained 1.970 TOPS over PR 3157. Four workers began one degree colder. I used that layout in PR 3168. PR 3168 was still validating at preparation. I compared the compiled functions of both layouts and checked the public source.

## Counting addresses

I compared the original map and each of the three possible exchanges of block bit 14 with one slot bit. For each page polarity I checked all eight slots and every consecutive pair including the wrap. I grouped the start addresses of the 4 KiB sectors into aligned intervals of sizes from 16 KiB through 1024 KiB. I checked the occupancy for one, two, three, four and eight slots.

The original map can put eight sectors of one slot in a 64 KiB interval. All three exchanges reduce that maximum to four. At 256 KiB the original and the exchange with 16 put as many as sixteen sectors in one interval. The exchanges with 18 and 20 reduce that to eight. At 512 KiB the exchange with 20 is the only one that retains a maximum of eight. For two adjacent slots its maximum at 512 KiB also falls from 32 to 16. The actual mapping to cache sets and the amount of overlap are unknown.

I exchanged bits 14 and 20. The slot now uses bits 16, 18 and 14. The block number uses 13, 20, 15, 17 and 19. The two exchanged bits do not enter the home parity mask 0x0ab000. Both the device code and the host code that fills the constant tables use the new addresses. The logical destination and the increasing order of the eight 64-bit additions stay the same.

## Checks

I calculated the complete original byte address from the logical vector read by the consumer and swapped just the two bits there. I independently checked the producer using the new slot and block formulas. All 98304 sums per page polarity received exactly sixteen contributions. The 64-bit sums included carries between the two words. I checked the original order and a second order of the same additions, with 52 deliberate changes caught by both the normal and the sanitized host test.

The CUDA 13.4 and 12.8 builds each differ from the original in four of 79 functions. Relative to the exchange with bit 18 in PR 3168, the same four change but keep the same static lengths and resource counts. The regular closing function retains all its instruction words and uses the updated constant tables. It has 4664 static instructions on CUDA 13.4 and 5016 on CUDA 12.8 with 168 registers. All 79 CUDA 13.4 functions use zero stack frames and zero local allocation.

I checked two sets of eight host vectors, the 1048576 vector destinations of each of the five matrices, the activation addresses, prefetch coverage and cluster handoffs. I reversed the address edits on both preprocessed device sources and compared them to my control. These are local tests without H100 timing.

The elected lane of warp zero retains the additional phase observation from PR 2870. Every worker keeps the same fixed wait of 26.5 seconds before CUDA initialization.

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
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | Pending at preparation | — | — | — | — |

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
