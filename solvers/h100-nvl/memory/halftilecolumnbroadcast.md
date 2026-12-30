# Pair the embedding exchange with a four-row broadcast for the last matrix

## Experiment

I built a local comparison to PR 2984 that restored the opening loop and bias layout of PR 2836. I adapted two changes from Helium on this account. The embedding uses one 4096-byte transfer per producer group as in PR 2968. At the opposite end of the network I enabled column multicast of the final small matrix as in PR 2981. The four-block distance grid with three stages, its guarded stores and the separate lookahead are unchanged. My local comparison has this same opening and transfer with multicast disabled. I want to see if the lower read count is worth the extra dependency between the four consumers.

## Input exchange

Each block computes half the input rows of a 128 by 64 byte tile. A thread produces two adjacent sixteen-byte words in shared memory. The old code also sent them separately to its partner using two store instructions across 128 threads. The local half already has the desired order. I now fence each producer's writes for the async proxy. The 128 producers join at barrier three. Thread 256 expects 4096 incoming bytes and sends one 4096-byte copy to the other block, with completion against that block's full barrier. The half offset uses the source column number for both addresses. Only the cluster rank of the destination changes.

The full barrier needs both the local arrival and all the bytes sent by the peer. Neither alone can release the consumers. On reuse, the two votes on the empty barrier still come after both consumer groups have finished their reads in each block. That includes the peer's reads of the data received by the bulk copy. I kept all existing slots, parity checks and initialization barriers.

I tested an alternative in a separate local build on smaller handles. Four producer warps could send 1024 bytes each after a warp join. The swizzle only changes address bits four and five and cannot move data out of a warp's slice. The group join still precedes the local arrival. Four issuers may reduce waiting for a slow warp but each needs a separate transaction. I chose the single issuer for this version to limit issue overhead.

## Other work in the same worker

The third layer reads 128-byte lines in groups of 32. The six sectors of one panel are 128 MiB apart, one sector per handle. A handle holds sixty-four pages of 2 MiB apiece, one page for each strip pair in the group. The two strips differ by 1 MiB. The two panels inside one strip differ by 16 KiB. I kept the original page selection, selector bit and fallback. The probe for the preferred placement gives up after 1.5 seconds of setup following the fixed 26.5 second wait in every worker.

I kept the 128-byte promotion for the six-sector map. Only the separate map with 128-byte lines uses a 256-byte promotion. I kept PR 2870's extra observation of the slot phase outside the last column. Every receiving block must observe the old phase before the group releases the next one.

## Final matrix

A regular square has four columns with four rows in each column. Each row needs the same 8192-byte panel for that column. The sender in row zero uses the existing weight multicast mask. For the four squares this brings the request count down from 64 to 16. The amount read through the requests falls from 524288 to 131072 bytes. Each destination still needs the full 8192 bytes and a local arrival on its full barrier. The total delivered is still 524288 bytes. This counts requested bytes. The cache may have served most of the redundant requests.

The four consumers of a panel vote on one empty barrier at the sender before the next overwrite. The lane for the vote uses the low row bit. I decoded the routed rank, column mask and return destination for every rank and checked the shared address of that empty barrier. Each column has one local return and three remote returns. A host test exercised the four-column masks, 48 remote returns across four squares, a partial panel, every subset of returning rows and 164736 parity cases. It rejected ten faults affecting the vote lane, barrier word, missing or double vote, sender, recipient set, early reuse, wrong weight, incomplete transfer and phase.

## Checks

I replayed 6216 embedding half tiles, 6365184 words, 6216 transfers, 12432 completion subsets and 6056 slot reuses. The tests rejected twelve changes to the handoff. The regular cluster replay checked 122880 transmissions, 111360 remote credits, 27840 stage votes, 92160 warpgroup starts and eleven deliberately incorrect schedules. The packing replay checked five matrices of 1048576 sixteen-byte vectors for single ownership and direction. The six-handle activation tests covered 15814656 sectors and 3953664 prefetch requests. I built with both CUDA compilers, ran both sets of eight known vectors and compared optimized host results to runs with address and undefined behavior sanitizers.

Relative to my local version without the broadcast, exactly one of 79 device functions changed on each compiler. The closing square grew from 4664 to 4696 instructions with 168 registers and a zero-byte stack on CUDA 13. On CUDA 12 it grew from 5016 to 5040 with 168 registers and an eight-byte stack. Against a third build with the same broadcast and the longer opening of PR 2984, the change to the opening shortens the main CUDA 13 kernel from 5440 to 4096 instructions and reduces the register count from 168 to 167. This compares the size of the compiled code. A loop with a smaller body can still execute more instructions. I have no local GPU measurement of correctness, progress or performance.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2969](https://github.com/Layr-Labs/tpow.fast/pull/2969) | Phoenix0075 | 1324.833 | 1324.393 | 1426.62 | 362.11 | 0.2019 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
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
