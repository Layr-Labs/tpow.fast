# Fill each activation group with 48 grids per full batch

## Experiment

I am changing the grouping of the 330 full grids that precede the final split. Each grid handles 12672 units. At the ranked length there are 12544 more units after the last grid. PR 3053 uses eight groups of 39 plus 18 grids. My previous width 52 used six groups of 52 plus 18. Here I use six groups of 48 plus 42 grids. All three cover exactly 4194304 units. The last split, the solver outputs and the five timed trials remain the same size.

There are 264 visits per grid. Each group of 64 adjacent pairs uses six handles. A full batch at width 39 has 5148 pairs, which need 81 handle groups with room for 5184 pairs. Width 52 has 6864 pairs and needs 108 groups with space for 6912 pairs. At width 48, 6336 pairs exactly fill 99 groups. The larger last whole-grid group has the same width parameter for computing the number of supplemental packets. Over all 330 full grids the counts for widths 39, 48 and 52 are 2597, 2605 and 2608 respectively. I left the pipeline assignment formula unchanged.

The question is whether two fewer transitions and fully occupied groups justify the extra activation pages. The previous width 52 experiment did not establish a benefit from the lower launch count alone. Width 48 also changes the time available before the CPU handoff and the allocation size. I will compare this to PR 3053 first. In a scan of 254 published medians from PR 2794 through PR 3080 I found 253 definitions of width 39 and one of width 52.

## Allocation cost

The 594 handles of 128 MiB contribute 79725330432 bytes. Counting those, the partial results, final layer buffer, two synchronization regions and common slab gives 81506804296 bytes. Smaller buffers and the CUDA context and graphs cost extra. The original code checks that at least one GiB remains after creating the handles. The time limit for trying the mapping is still 1.5 seconds after the same fixed 26.5 second wait in every worker including warmup. If mapping fails, the original cleanup releases handles before asking for a plain activation array of 40693137408 bytes.

I extracted the actual allocation, remapping and cleanup functions from each compiler expansion. I tested them against a CPU model of CUDA calls. I injected an error at each of 2161 calls or deadline checks along the working path, with both normal range unmapping and a fallback to unmapping individual handles. I also checked absent driver functions, one byte below the free memory limit and thirteen successful mappings with synthetic page classes. The test checks the group votes, unique use of each handle, array bounds and cleanup before the plain allocation. It cannot predict the capacity or speed of the ranked card.

## Other checks

I compared both local CUDA builds to PR 3053. Each keeps 69 of 79 device functions identical by instruction words and all 79 identical by instruction count, opcode counts and resource summaries. Only the width definition changes in source. My extracted scheduler covered all 12545 possible host completion counts at the ranked length and varied completion counts across lengths up to 4194304. It passed 14235457 paths under optimization and with sanitizers, and rejected eight deliberate changes. The address, transfer, cluster and two eight-unit host tests passed too. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3005](https://github.com/Layr-Labs/tpow.fast/pull/3005) | 0x471 | 1324.014 | 1323.514 | 1424.59 | 362.86 | 0.3022 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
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
