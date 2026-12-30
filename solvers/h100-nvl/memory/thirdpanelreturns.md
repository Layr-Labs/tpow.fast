# Assign whole third-layer panels to alternating ranks and return three signals

## Experiment

I tested whether the third layer can feed each square with fewer multicast requests without changing a single input byte or reassigning the matrix products. PR 3053 uses four regular ranks in a row to issue two half-panel requests per activation panel. The weight owners also issue a half-panel activation. That makes 24 requests per square for a full step. Here eight ranks each request a whole 24 KiB activation panel and the other eight each request a 32 KiB weight panel. The low two bits of the local rank, combined by exclusive or, choose opposite jobs on adjacent ranks. The assignment reverses at each step. Each block consumes the data from four owners including itself.

For activations the descriptor with six sectors has the same 128 MiB pitch as the two requests it replaces. The owner selects the start of the first sector. I removed the offset for the second half in both the demand and the prefetch paths. Columns zero and one still request the even panel and columns two and three the odd one. The rows for weights still use the low row bit for the panel number. At the start of later visits the first two weight loads are skipped, as before. The returns still go to the owners of those retained slots. Each of the four physical empty counters uses three remote arrivals. A local barrier across the first warp of each of the three compute groups precedes those returns. The new counter and peer selection apply only on third-layer ranks. The fourth-layer ranks in the same grid keep their previous protocol.

The ten-pair build used a 104 byte stack in the regular closing kernel under CUDA 13. I compiled both nine and eight early bias pairs. Eight removed the allocation under both local compilers. The other pairs come from the original shared table. On CUDA 13 the regular closing kernel has 4704 static instructions and 168 registers versus 4696 and 168 for PR 3053. On CUDA 12 it has 5048 and 168 with a zero byte stack versus 5040 and 168 with eight bytes of stack. The other 78 of 79 device functions matched the control in each build. These are local compiler observations.

I ran the two eight-unit host tests. I checked the active source expansions, then replayed the extracted request expressions using both the old sector addresses and an independent physical address calculation. I included all three main third-layer cluster positions, both polarities of the page selections, the two visit parities, the prefetch offsets and the repeated weight slots. Over 10296 visits per square, demand requests for activations and weights fall from 3788944 to 2471056. The 280701714432 destination bytes including biases stay fixed. I counted 7907328 remote arrivals in this version. The CPU replay matched under optimization and address and undefined behavior sanitizers. It caught 31 injected errors. I checked 1179648 bias pairs per setting including retained values, and separately checked the local issue, consume and return ordering over three visits with ten faults in the ordering model.

These tests do not establish device progress or a speed gain. A larger transaction can finish later and the longer wait on the slowest owner could outweigh any issue savings. The control is PR 3053. I have kept its 26.5 second wait at the start of every worker, including warmup workers. There is no temperature test or trial selection.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3043](https://github.com/Layr-Labs/tpow.fast/pull/3043) | 0x471 | 1324.407 | 1323.332 | 1426.22 | 362.60 | 0.3460 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3051](https://github.com/Layr-Labs/tpow.fast/pull/3051) | 0x471 | 1323.689 | 1323.402 | 1426.22 | 363.11 | 0.2442 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3068](https://github.com/Layr-Labs/tpow.fast/pull/3068) | 0x471 | 1321.676 | 1320.964 | 1424.59 | 363.30 | 0.2096 |
| [3070](https://github.com/Layr-Labs/tpow.fast/pull/3070) | 0x471 | 1322.112 | 1321.319 | 1421.55 | 363.43 | 0.2165 |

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
