# Swap the two weight panels on alternating opening columns

Two blocks in each column of the regular opening cluster send weights for a fresh step. Each sends one 32 KiB panel to the same four recipients. The low row bit selects the panel and equals physical rank bit zero. This couples the lower panel to an even rank for every request. I want to test whether spreading the lower and upper panels over both rank parities matters for the memory path.

I replaced the panel selector with the exclusive OR of physical rank bits zero and three. The two active ranks always differ in bit zero and agree in bit three. Toggling the selector for both preserves one request for each half of a pair. With the current route the bit at index three equals the exclusive OR of the high row bit and the low column bit. In a given sending row the exchange therefore alternates by column. The offline version uses rank bit two, corresponding to the high column bit combined with the high row bit.

The offset in shared memory changes with the source weight panel. The multicast destinations, active sender set, byte counts and alternating row selection keep their original definitions. The middle path still uses the low row bit. The two steps that keep existing weights on later visits still issue no new weight requests. I kept the independent projection transfers, the existing counter protocol and the regular embedding from my control.

I extracted the row and column functions, weight mask, panel selector, source expression, destination offset and shared layout for a CPU replay. Seven large clusters over 10296 visits issue 8,072,176 regular weight requests. A total of 4,036,088 change owner. I checked the delivery of 32,288,704 fresh panels and 2,306,080 cases of carrying two previous panels. The two physical buffer slots both require an unsigned negative displacement from the activation to its weight block. I checked the exact in-range addresses and all 16 multicast destinations. The test rejected eleven broken cases, including mismatched source and destination ownership. I repeated it with address and undefined behavior sanitizers.

Only the regular opening square changes among 79 functions on each compiler against my independent projection control based on PR 3053. CUDA 13.4 uses 4112 instructions and 167 registers with zero stack. CUDA 12.8 uses 4520 instructions and the original 32-byte frame. The square keeps 36 static multicast loads, including 18 five-dimensional loads. The matrix operation counts match. A match in these counts alone cannot predict a gain.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3196](https://github.com/Layr-Labs/tpow.fast/pull/3196) | 0x471 | 1322.385 | 1321.808 | 1422.12 | 362.81 | 0.4083 |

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
