# Use carries in the projection address table to separate 24 sectors across a page

## Experiment

I used PR 3053 with independent 8 KiB projection weight transfers. This control uses the host allocation order of PR 3053 and matches all 79 local CUDA 13.4 functions of my PR 3022.

Each of eight projection slots contains 24 sectors of 4 KiB in one aligned 2 MiB page. I wanted to spread the simultaneous 64-bit additions over more of the page and keep the regular closing kernel unchanged. These interval counts describe addresses only. They do not measure L2 traffic or identify physical sets.

I first checked all 40320 assignments of bits 13 through 20 to three slot bits and five block bits. Bit 12 sets the required parity. If the slot contributes no parity then it takes three bits from 14, 16, 18 and 20, which fixes at least one of bits 18 and 20. A single slot can then use at most four aligned 256 KiB intervals. The best layout under that constraint still puts six sectors in one interval. Adding explicit parity compensation to the regular closing function in a local test increased its CUDA 13.4 listing by 24 instructions.

## Adding the two offsets

The existing kernel adds two values from constant tables. They can overlap at a bit if the possible carry preserves the selected half of the device. I searched for eight slot translations and two sets of three block origins, measured in 4 KiB sectors within each 256 KiB interval. I normalized the smallest slot translation to zero and required that the sum remain in the interval. I checked the address parity, disjointness and bounds. Two separate enumerations found the same twelve solutions in this family.

The low three bits of the block number choose the interval. Bit 19 of the address contributes the second bit of the interval number to the parity. After accounting for that bit, the three origins are either 0, 16, 40 or 8, 32, 48. The slot translations are 0, 3, 4, 7, 9, 10, 13 and 14 in slot order. An overlap at byte address bit 15 carries into bit 16. In every case that can carry, the origin has bit 16 clear. The mask ignores bit 16. These offsets must be added, since a bitwise OR fails the address checks.

Each slot now places its 24 sectors in 24 distinct 64 KiB intervals. Each of the eight 256 KiB intervals receives exactly three. PR 3170 had a peak of four sectors per 64 KiB and eight per 256 KiB. I kept all sixteen contributors, their offsets inside a sector, the eight additions in increasing order and the matching reads and clears.

## Checks

I checked the consumer, zeroing and clear addresses for 32 visits to the eight slots under both page placements. A separate C++ test compared all 98304 sums with sixteen contributors for each placement and three addition orders. It caught 52 forced errors including replacing addition by OR. I ran it with integer overflow trapping and with address and undefined behavior checks.

I reversed the device edits on both preprocessed sources. I checked two sets of eight host vectors, all matrix and activation addresses, prefetch coverage and cluster handoffs. Both toolkit builds change four of 79 functions. The regular closing listing stays identical with 4664 static instructions on CUDA 13.4 and 5016 on CUDA 12.8. Both use 168 registers. This is a local check without H100 timing.

I retained the additional phase observation from PR 2870 in the elected lane of warp zero. Every worker keeps the same fixed wait of 26.5 seconds before CUDA initialization.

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
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3170](https://github.com/Layr-Labs/tpow.fast/pull/3170) | 0x471 | 1322.986 | 1322.731 | 1426.01 | 363.02 | 0.1959 |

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
