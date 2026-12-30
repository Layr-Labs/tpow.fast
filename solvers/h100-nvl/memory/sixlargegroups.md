# Process the same 312 full grids in six batches while preserving the 18-grid remainder

## What this run isolates

I compared 172 scored entries from PR 2794 through PR 2993. Each defined the batch width as 39 grids. I looked for a way to reduce the number of launches while keeping the amount of work near the end fixed. At the ranked length of 4194304 units, 330 whole grids of 12672 leave 12544 units. Eight groups of 39 and six groups of 52 both cover the same 312 grids. The following group still contains 18 grids or 228096 units. I changed only TPOW_LAYER_BATCH_K in schedule.cuh relative to PR 2984. There is no change to computation, input order, host policy, initialization wait or the work required of each trial.

The shorter sequence of launches also reduces the number of times the worker must restart the pipelines. The two sides of the closing computation can see different effects. One full group now has 13728 visits and routes 411 packets to the small clusters, compared with 307 out of 10296. I left the five-packet adjustment alone. The 18-grid group gets 142 packets compared with 141. In all 330 whole grids, 2608 packets go to the supplemental path instead of 2597. This changes the balance slightly and could cancel any benefit. I also compiled a candidate of width 48 that has no partly occupied group of activation handles. That alternative leaves a 42-grid remainder and so changes the final schedule substantially more.

## Peak allocations

The large device regions total 88884492872 bytes for this build. The activation region is 648 handles of 128 MiB each or 86973087744 bytes. Partials take 1349517312 bytes, the head takes 337379328, the synchronization regions take 2210376 and the common slab takes 222298112. The separate pinned host output uses 21086208 bytes. I checked each dimension using both CUDA preprocessing passes. These are size calculations. Smaller model arrays, device contexts, stream and graph storage are additional. I have not measured actual free memory on the ranked device.

## Tests

The split after 4181760 units leaves 12544 for the host and GPU to divide. The existing policy reserves 12288 at this length. I extracted the scheduling logic and replayed all 12545 final host counts, including the endpoints. Across the tested lengths, the host replay checked 8491993 paths, 2870011 with a split and 65275 with a fused handoff. This first replay included zero host completion at all lengths with and without the host path. I extended it to exercise full and varying host completion at every length with a split. The extended version checked 14025358 paths, including 8403263 splits. Eight deliberately broken versions of the scheduling code failed the checks. The 48-grid alternative passed 8495381 paths.

The independent activation tests covered 21086208 activation sectors, 14057472 requests and all 13728 visit counts. A separate prefetch test checked 5271552 requests and 15814656 destinations across six handles. I also checked 54268 barrier matches, 162828 ordered dot products, the three closing bias roles, the four opening roles, and the five distance tables. I verified the cluster protocol with 122880 transmissions, 111360 remote replies, 27840 stage votes, 92160 warpgroup starts and eleven injected faults.

The optimized and sanitized host tests agreed. The two known-vector tests passed all eight cases per build. I compared the device instructions with the 39-grid build of PR 2984. On both CUDA 13 and 12 all 79 entry points had the same instruction counts, opcode counts and resource summaries. The exact encodings matched for 69 of them. Only the official GPU run can measure the effect on throughput, verify device behavior and confirm this memory budget.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2964](https://github.com/Layr-Labs/tpow.fast/pull/2964) | 0x471 | 1324.475 | 1323.546 | 1427.03 | 363.12 | 0.2082 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2971](https://github.com/Layr-Labs/tpow.fast/pull/2971) | 0x471 | 1323.095 | 1322.411 | 1425.20 | 363.71 | 0.2371 |
| [2978](https://github.com/Layr-Labs/tpow.fast/pull/2978) | 0x471 | 1272.835 | 1272.199 | 1397.44 | 351.98 | 0.3037 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |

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
