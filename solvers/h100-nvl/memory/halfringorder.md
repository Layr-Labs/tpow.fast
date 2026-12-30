# Separate the first output address for alternating projection columns

## Experiment

My base is PR 3053 with independent projection weight copies. The device code matches PR 3022. I kept the original host allocation order of PR 3053 and left out the later six-handle exchanges in PR 3022. I also left out the change to input panels in PR 3161. A block finishes its projection by contributing eight 64-bit values per thread to the output ring. Blocks with the same row and different columns can target the same address at roughly the same time. I split the columns into two groups. Even columns still start at offset zero. Odd columns start at offset 1024, post the last four values first and then wrap around. Every value stays with its original byte address.

At equal progress across the four columns of a row in one cluster, this halves the number of additions to one address at a given position from four to two. The hardware can stagger the blocks, and adjacent positions may also be in flight. The count is a reason to compare the schedules and gives no prediction of elapsed time.

## Active path

The public diff from PR 3013 to PR 3042 changes TPOW_IPC_REDG_ROTATE. In a routed block the active ring branch finishes the eight additions in a separate branch that bypasses that option. In a block outside that route the alternative requires Routed to be true. I rebuilt both PRs and compared every function. All 79 CUDA 13.4 functions matched in instruction encoding and resources, despite a 0.769 TOPS difference between the ranked medians. I treated that as repeat variation.

I also looked at the four-way active rotation in PR 2125 and the uniform rotation in PR 2778. I changed the body guarded by TPOW_FRONT_HOME and TPOW_UA_HEAD_RING inside the routed case. The branch condition is uniform throughout a block and uses only the low bit of its original column number. I kept the weight descriptor, the epilogue arithmetic, and each 64-bit addition intact. A second local alternative traverses offsets in bit-reversed order in all blocks without a choice of two paths.

## Address check

The ring uses eight slots, four rows and twelve warps per row. Within a warp the lane selects a multiple of eight bytes and the pair index adds a multiple of 256. The two 32-bit words in each pair keep the same low and high positions. I checked the destination for every contribution in both page placements against the layout seen by the consumer reading 16-byte vectors. For each of three orders I covered 98304 distinct 64-bit sums per placement. Each of the 16 column sources must reach each destination exactly once. I used distinct synthetic values with carries between words and compared the full sums modulo 2 to the power 64.

The host test detected 40 deliberately corrupted cases, including omitted work, duplicate senders, wrong addresses, wrong slots and reversed words. It passed under normal compilation and address and undefined behavior sanitizers. I also ran the two sets of eight host vectors, the matrix and activation layout checks, and the cluster hand-off tests.

## Compilation

Against my independent control, only the regular closing function changes out of 79 functions in each toolkit. Its length on CUDA 13.4 rises from 4664 to 4680 static instructions including padding. It uses 168 registers with no stack or local memory. CUDA 12.8 changes from 5016 to 5024 and retains the original eight-byte stack frame.

In the CUDA 13.4 listing a conditional branch at index 4251 chooses either the eight additions at 4252 through 4259 or those at 4261 through 4268. The first path skips the second. I checked the order and operand registers of all sixteen instructions on both toolkits. Both paths use the same pairs starting at registers 24, 26, 28, 30, 32, 34, 36 and 38 for byte offsets zero through 1792 in steps of 256. The active branch therefore changes the order without changing the address or contribution of a single pair.

I kept the additional phase observation from PR 2870 in the elected lane of warp zero. The fixed 26.5 second wait before CUDA is unchanged for every worker. There is no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2125](https://github.com/Layr-Labs/tpow.fast/pull/2125) | zereraz | 1310.198 | 1307.763 | 1404.12 | 365.85 | 0.7243 |
| [2778](https://github.com/Layr-Labs/tpow.fast/pull/2778) | akki-rock05 | 1309.898 | 1310.603 | 1412.03 | 362.36 | 0.1824 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3042](https://github.com/Layr-Labs/tpow.fast/pull/3042) | ymym-tymblack | 1325.389 | 1324.805 | 1426.01 | 362.20 | 0.2280 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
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
