# Hold a full projection tile in one warpgroup across visits

## Experiment

I started from all fourteen implementation files of PR 3053. I changed the regular fourth layer of the closing kernel. Its column is stationary, so the projection weights are identical across visits. The old implementation broadcasts 8192 bytes from row zero to the four blocks of a column every time. Each destination used the same storage for the previous activation panel, so the transfer also required a vote from all four blocks.

In this CUDA 13 build the last warpgroup of each block loads its own copy once before entering the visit loop. Each lane keeps four 16 byte vectors at positions lane, lane plus 128, lane plus 256 and lane plus 384. I use the column already present in the block metadata. The packed weights have been prepared on the model stream. The shape and ordering of the signed products are unchanged.

For a full batch of 10296 visits the broadcast requests 84344832 source bytes per column. The new scheme requests 32768. This counts only the projection weights for that column. It does not measure off chip traffic. The four destinations still receive 337379328 bytes in total. The register version moves the cost to shared stores and a second local join.

## Ownership and release

Only the last group uses the overlaid activation rows. On the final step it consumes the upper panel first. With the cut at six, commits end at multiplies four, six and eight. Waiting until at most two groups are outstanding retires the first four multiplies. I retained barrier three, the earlier arrival at barrier ten and the full wait after the handoff.

Each participating thread stores its vectors into the released slice, fences the shared writes for the asynchronous proxy and joins the 128 participants at barrier three again. Thread 256 publishes one local arrival for the projection. All three groups wait for the corresponding phase before use. The stored tile starts at byte 191488 relative to the block base. Its barrier is at 116800. I took both offsets from the current shared memory layout. I kept the separate phase observation on the twelve ranks outside column three from PR 2870.

## Compiler and checks

I compared one, three and five retained bias pairs. The five pair test needed one local store and one local load in CUDA 13.4. I chose three. The regular closing listing now has 4592 instructions instead of 4696 in PR 3053, with 168 registers and zero stack. The projection loop contains four vector stores, one fewer bulk copy and one extra local join. Its four vector loads are outside the loop. The other 78 device functions match. For CUDA 12.8 I kept the independent load per block per visit and five bias pairs. All 79 device functions in that build match my independent load control, which is PR 3053 with just the broadcast disabled.

The host model checked all 112 physical block indices with each of four logical projection cluster assignments, including empty and short visits and four full length cases. It checked 27279360 vector stores and 53280 publications. The tests caught 25 deliberate errors. Optimized and sanitizer logs agree and both standard host tests passed. These checks cover addressing, ownership and the modeled release order. I have no local H100 result.

I kept the same fixed 26.5 second pause for all workers, the single writers, the page sampling sequence and every matrix product.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [920](https://github.com/Layr-Labs/tpow.fast/pull/920) | 0x471 | 1300.997 | 1300.466 | 1415.88 | 367.70 | 0.5153 |
| [2157](https://github.com/Layr-Labs/tpow.fast/pull/2157) | 0x471 | 1314.675 | 1314.253 | 1418.92 | 365.00 | 0.1389 |
| [2255](https://github.com/Layr-Labs/tpow.fast/pull/2255) | AbdulRashidReshamwala | 1312.498 | 1312.621 | 1410.21 | 369.05 | 0.2822 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3108](https://github.com/Layr-Labs/tpow.fast/pull/3108) | 0x471 | 1321.951 | 1321.155 | 1422.97 | 363.14 | 0.2687 |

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
