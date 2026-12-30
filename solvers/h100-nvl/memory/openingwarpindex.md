# Use one warp index for both decisions in the regular opening

## Experiment

In the regular opening of PR 3053, a warp broadcasts its group number to decide which part of the multiplication to compute. The return code needs to know which warps participate in the credit barrier and which one sends the arrivals. Each group consists of four warps. I broadcast the warp number instead, once, at the site of the existing group shuffle. I shift it right by two bits for the group and keep the two low bits for the first warp test.

The lane-zero value of unsigned(tid) shifted right by five is constant over a full warp. All twelve warps are full at this point. Shifting that value right twice more gives the previous tid divided by 128. Its bottom two bits are zero for warps zero, four and eight. Warp zero still waits with 32 threads and warps four and eight still arrive with 64. Only the waiting warp sends. The thread number stays local to the lane for the unsigned comparison with the slot offset. The five senders are lanes zero through four on slot zero and two through six on slot one. In particular slot one excludes zero and one by unsigned wraparound. All barrier numbers, destinations and phase checks are unchanged.

## Boundaries and checks

I limited the new path to the routed regular square with dense returns and the original first weight path. I compared both device expansions with the control, including both calls for the known and variable slot. The closing kernel and all special returns still use their original selection logic. The four weight owners in the column include the sender itself when it supplies that slot. Each rank receives seven arrivals when its row supplies the weights, and three otherwise.

I exercised both slot values across all 384 threads and sixteen ranks for seven possible cluster positions, both visit parities and sixteen steps. My CPU check covers 1376256 thread cases including 17920 sends, and I ran it with sanitizers too. I tested rejection of twenty changes to the helper, warp conditions and call sites. I also ran the two eight-unit host tests, the transfer and address checks, and the distance cluster tests.

## Compilation and uncertainty

In each local compiler, 78 of 79 device functions have exactly the same instruction words as PR 3053. In the regular opening I counted 28 BSSY and 28 BSYNC instructions instead of 54 each. The number of BRA instructions remained 280. CUDA 13 reduced the static count from 4096 to 4056 at 167 registers with zero stack. CUDA 12 reduced it from 4488 to 4344 and lowered the register count from 168 to 167 and stack from 32 bytes to zero. A separate attempt to extend this to the third layer introduced an eight byte stack in the closing kernel on CUDA 13. I left that change out.

The compiler might spend less work reconverging warps at the returns. The low bits now feed a decision on the path from the same shuffle as the compute work. Either dependency can dominate and a smaller static count alone gives no speed measurement. I kept the same fixed 26.5 second delay for every worker including warmup. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |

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
