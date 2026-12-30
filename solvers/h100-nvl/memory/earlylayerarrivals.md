# Signal gate six directly on the 128-byte activation path

## Experiment

I specialized one call that returns the even input slot in the first three regular square layers. The caller knows the group and the slot. There is no need to evaluate the sender map at this point. My aim is to cut branches and arithmetic that recur during the matrix loop.

I used four blocks per distance cluster, three stages and one writer per output vector. The input mapping uses six handles at a time, 64 pages per handle and 128-byte activation promotion. This follows the run settings of PR 2957. I kept the extra ready observation from PR 2870. I used the original embedding path, individual weight loads in the last layer and the earlier pair of page samplers. A companion build uses a column broadcast. Both share the same first three layer edit.

## Why these arrivals match

There are 384 threads. Each group has 128. Within every warp the lane-zero broadcast of the thread index divided by 128 is constant. The specialization runs only in group two, on the odd stage after the existing wait on pending matrix operations. The returned slot is zero. Its gate number is six. In the original code a thread with index modulo 128 at least 32 skips the gate. A thread in the first warp of each of the last two groups arrives without waiting. The first warp of group zero waits and the original senders return credits to their peers.

For this caller the 32 threads from 256 through 287 must arrive, and threads 288 through 383 must skip. I kept the original 96-thread gate and the same location relative to the preceding wait. The specialized group sends no remote credits. All senders are in group zero. The first two groups, both smaller cluster shapes, odd slot returns and the waits for ready data keep the previous implementation. I kept the 39-grid batch length, the 64-page handles, the fixed 26.5 second wait before CUDA and the 1.5 second mapping cutoff.

## Checks

I compiled the sm_90a production path under CUDA 12.8 and 13.4. Both variants passed each of the eight host vectors in each suite. I checked the conditional expansion in both compilers. A comparison after reversing these sites restored the preprocessed control apart from line numbers in diagnostics. I verified the group broadcast, gate, lane bounds and arrival placement in 26 expansions, then rejected 130 mutations per compiler.

I also checked the schedule model on 122,880 transmissions, 111,360 cluster returns and 27,840 stage votes. I replayed 3,953,664 prefetches on the six-handle path. The schedule and address tests use CPU models with both optimized and sanitizer builds. The host tests do not establish device timing or measured speed.

The direct comparison between PR 2957 and PR 3013 matched 77 of 79 device functions in my CUDA 13.4 build. Only the two page samplers differed. The submitted build retains 74 functions from PR 3013 and 76 from PR 2957. The three changes from PR 2957 are the single-writer distance kernel and the two regular square functions. I also built a local control with the same single-writer rules and extra phase check but without the direct arrival. That comparison leaves 77 functions unchanged. The opening square drops from 4096 to 4056 instructions and the closing square from 4664 to 4640. The closing square of PR 2957 has 4680, but its phase check differs. They retain 167 and 168 registers respectively without a local frame. Both local variants agree in 78 of 79 functions on each compiler. The closing square alone differs. CUDA 12.8 uses 32 and 8 stack bytes in the submitted opening and closing squares.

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
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |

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
