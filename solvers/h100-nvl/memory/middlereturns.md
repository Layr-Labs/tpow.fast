# Move five alternating transfer launches and their return messages to the middle warpgroup

## What this tests

I used the archived sources in PR 2984 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

The measured timings in the public closing studies identify a wait for a free stage on the warpgroup that issues the next transfer. Other measurements in the same family show the interior of a closing tile very close to its arithmetic limit. I would expect a benefit from changing this assignment only if it reduces the skew carried across the tile boundary, hides a wait that is still exposed, or reduces the work of the first warpgroup. Extra synchronization and the cost of the new branch could also outweigh any gain.

In PR 2105 and PR 2457 I deferred the transfer on a missed readiness test until after the commit. The loss exceeded 33 TOPS in both cases against their respective controls. For this test I kept each launch before the next stage wait on its new issuing group. I kept the original wait for the full set of returns and made the change at compile time. No path tests readiness to decide which group to use.

I kept the 192-block distance grid with guarded stores and four-block clusters, the unrolled opening, the larger bias counts in the smaller roles, and the six-handle page placement with 64 pages per handle. The first step observer on all twelve blocks outside the last column remains in place. The same 26.5 second wait before CUDA and the same 1.5 second placement limit apply in every worker.

## Stage ownership

On the routed square of layer four, the first warp normally takes the next input and weight transfer. I assign the launch of steps 4, 6, 8, 10 and 12 to the first warp of warpgroup one, on the preceding odd step. The three warpgroups still issue their own full products. I kept all other launch sites on the original issuer. In particular the first two panels, the step at the end of the interior loop, the split last panel and the stage at the next tile start keep their previous owners.

I used row-dependent ownership in PR 2862. That version moved only launches for which I could rely on a local credit from the previous readers. I kept its choice of warp four for the alternate issuer. The local join in this version lets all sixteen blocks use the same issuer on the selected steps.

The arrival count on the ready barrier is still set once by the elected thread before it issues a transfer. The leader of the new issuing warp is elected in the same way. The row, column and multicast information come from the same block-level tables. I included an async proxy fence on the new issuer after its step zero ready observation. That observation follows the local arrival by the original issuer, which already went through the input epoch wait.

## Reuse of the even slot

A transfer cannot start just because the other blocks have returned their credits. The block may be one of its own consumers and may have no credit from itself. The first warp of the new issuing group therefore waits at named barrier six on the corresponding even step. It joins the first warps of the two other groups. There are exactly 96 participants. The third group contributes its arrival on the following odd step after its wait on the even products. An issuer from that group would have an ordering cycle.

I built two versions locally. One changes the issuer while the first warpgroup continues to send the remote credits. In the submitted version the middle warpgroup both waits and sends the five credits, and the first warpgroup uses a nonblocking arrival on those five steps. This leaves only one waiting warp and keeps the original lane-to-peer map. The two versions have identical sender and receiver sets by block. They differ in which warp inside each block sends these credits.

## Replays and builds

I read the expanded loop, rank table, row and column masks, leader predicate, stage selection, return address and wait depth from both device preprocessor outputs. The order model covers the ten interior releases on sixteen blocks, three first warps per block and 32 lanes per warp. It checked 15360 lane arrivals and 800 remote credits. Of the latter 400 now come from the middle warpgroup. The five reassigned launches in each block give 80 new issuer choices. For all 2640 combinations of sender, receiving block and consumer group in this test, retirement of the previous data precedes the next write. I checked 384 named barrier reuses and 480 observations of earlier empty phases. The model rejected eight faults, including omission of the local join, reassignment to the deferred group, early release, wrong stage or phase and three damaged return maps.

For the other stages I ran the host checks on opening and closing loads, regular and retained steps, first panel releases, projection operations, activation requests and prefetches. I checked every sixteen-byte vector in five distance matrices for one writer and the proper source and direction. The cluster replay checked 122880 transmissions, 111360 remote credits, 27840 stage votes and 92160 warpgroup starts and rejected eleven damaged schedules. I ran both sets of eight known vectors. The optimized and sanitized host replays agreed.

Across these two local versions and the control, 78 of 79 device functions have identical encodings and resources on each compiler. Only the routed closing square changes. On CUDA 13 the control has 4664 instructions, the two-waiter version has 4712 and the submitted version has 4704. Each uses 168 registers with a zero-byte stack. On CUDA 12 the counts are 5016, 5056 and 5056 with 168 registers and an eight-byte stack. These tests cover the specified dependencies and local build properties. Only the GPU can establish progress, correctness in the complete run and throughput.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2105](https://github.com/Layr-Labs/tpow.fast/pull/2105) | 0x471 | 1281.107 | 1281.493 | 1448.35 | 354.74 | 0.4509 |
| [2457](https://github.com/Layr-Labs/tpow.fast/pull/2457) | 0x471 | 1280.535 | 1281.062 | 1452.19 | 352.88 | 0.4149 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2862](https://github.com/Layr-Labs/tpow.fast/pull/2862) | 0x471 | 1321.250 | 1320.475 | 1420.74 | 363.17 | 0.3840 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2964](https://github.com/Layr-Labs/tpow.fast/pull/2964) | 0x471 | 1324.475 | 1323.546 | 1427.03 | 363.12 | 0.2082 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2971](https://github.com/Layr-Labs/tpow.fast/pull/2971) | 0x471 | 1323.095 | 1322.411 | 1425.20 | 363.71 | 0.2371 |
| [2978](https://github.com/Layr-Labs/tpow.fast/pull/2978) | 0x471 | 1272.835 | 1272.199 | 1397.44 | 351.98 | 0.3037 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | Pending at preparation | — | — | — | — |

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
