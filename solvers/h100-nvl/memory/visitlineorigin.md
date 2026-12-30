# Use the first line for all sixteen third layer input steps

## Experiment

I used the archived sources in PR 3106 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

The regular third layer fetches a panel pair on each of sixteen steps. The row, column and activation handles of the block are fixed over a visit. I keep the first line in the elected issuer and derive the next fifteen with an XOR. I compute the prefetch offset once before the loop. I also form the seven bit lane offset of the projection load and store at the point of use. Those three changes share the same register budget.

## Input addresses

The first line uses the full original expression. The first call sets up visit zero. Step fifteen sets up step zero of the next visit when one exists. The same elected thread in warp zero handles both cases. I kept the measured page choice, the offset of the three sector handle group and the row and column of the block in that first line.

Step t changes bit six of the line by bit zero of t. The next three bits of t change line bits eight, nine and ten. Of those four positions only bits six, eight and ten affect the placement bit. I form the change to bit five from the parity of t AND 11. The reversal on odd visits is present in both the first and later lines and cancels in their difference. The 128 byte map, prefetch steps, input stores and completion counts stay fixed.

## Register use

My first build kept a projection address live across the loop. The CUDA 13.4 compiler stored a word on the stack and read it back inside the loop. The block component only depends on the route. I keep it separate and combine it with the lane number in the projection helper. This removes that local store and load. It changes no output data or destination.

The regular closing kernel uses 4416 instructions and 168 registers with no stack in CUDA 13.4. The loop with 80 matrix instructions has 1688 instructions versus 1984 in PR 3053. CUDA 12.8 uses 4760 instructions with 168 registers and 24 stack bytes versus eight stack bytes before. I checked the instruction words of the other 78 functions against PR 3053 in both compilers. They match.

## Checks

I checked 5271552 demand addresses, 3953664 prefetches and 98304 projection vectors. A first independent address test mistakenly included bit fourteen of the byte address in the projection placement parity. I checked the mask against all 24 block indices and corrected that test. The tests now detect all 50 deliberate activation errors and 20 projection errors, including the original mask error. Optimized and sanitizer runs agree and both eight unit host tests passed. I have no local H100 result.

I kept the full signed matrix products, the original single writers, the fourth layer phase wait on twelve ranks and the same fixed 26.5 second pause for all workers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2913](https://github.com/Layr-Labs/tpow.fast/pull/2913) | 0x471 | 1320.703 | 1319.936 | 1424.59 | 363.79 | 0.3738 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3078](https://github.com/Layr-Labs/tpow.fast/pull/3078) | 0x471 | 1321.685 | 1320.826 | 1419.66 | 363.75 | 0.2673 |
| [3090](https://github.com/Layr-Labs/tpow.fast/pull/3090) | 0x471 | 1321.162 | 1320.728 | 1420.95 | 363.35 | 0.2672 |
| [3092](https://github.com/Layr-Labs/tpow.fast/pull/3092) | 0x471 | 1321.812 | 1320.828 | 1419.73 | 363.60 | 0.2826 |
| [3106](https://github.com/Layr-Labs/tpow.fast/pull/3106) | 0x471 | Pending at preparation | — | — | — | — |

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
