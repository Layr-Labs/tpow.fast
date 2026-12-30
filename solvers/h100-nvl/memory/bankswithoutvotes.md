# Pair two embedding banks with independent final projection requests

## Experiment

I prepared a paired comparison with PR 3160. The submission was still validating at preparation. I kept its input projection and changed one setting in the regular closing kernel. Each block issues an 8192-byte final weight load for itself. The broadcast option requires all four rows to vote before one row can send a copy to the other three. This version increases the request count, removes a dependency between rows, and uses the same placement and cache policy.

I built the independent control by keeping the page samples and phase observation of PR 3053 and using the transfer policy from PR 3022. Comparing it with the version in PR 3053 gives some information about the same change without stripes. PR 3022 scored 1324.288 versus 1323.466, with just 0.216 TOPS of separation in the mean of the last three trials. Those measurements have noise. I want to test the combination with the new front end.

## Front and back

I kept the four 128-column stripes from jrusakie in PR 3157. Each 64 by 128 output uses two matrix operations of depth 32. The first discards the old register contents, and the second adds to its result. The first two stripes are in flight before checking output credit. I retained the waits for at most one, one, one and zero outstanding batches. Each group of 64 columns maps to the original page and bias addresses. A reused output slot still needs a count of 32 and a 256-thread barrier before the first store.

In the regular closing code, thread 256 in each block expects an 8192-byte completion at the existing ready barrier and issues the copy into the same shared range. The target column remains four times the low two bits of the local cluster identifier plus the column selected by PipeRoute44 for this block. With independent copies, four blocks in a column request 32768 bytes together instead of 8192. The actual change in traffic beyond cache can be smaller. The copy still uses the evict-last policy. I retained the separate phase observation by the elected lane of warp zero from PR 2870. This observation concerns another barrier and stays in place in both cases.

## Compiled comparisons

I compared the two-bank build with PR 3160. In CUDA 13.4 only the regular closing function changes among 79 functions. It shrinks from 4696 to 4664 static instructions including padding, with 168 registers and no stack or local memory. In CUDA 12.8 the same function changes from 5040 to 5016 instructions and has an eight-byte stack frame here. The other functions match in that build too.

Relative to the independent control without stripes the CUDA 13.4 front has 9032 instructions versus 8760. Its listing has no stack frame or local loads or stores. I also compiled an eight-stripe design with four banks of 32 accumulators per lane. The CPU reference still agreed, but the four-bank build used a 128-byte stack frame and the compiler inserted sixteen full waits. I excluded that version.

I checked the host vectors, weight layout, activation writes and cluster hand-offs. A separate CPU test covered 786432 output bytes and 196608 vector addresses for each bank arrangement. It compared the input projection against scalar dot products and checked the within-page mapping with distinct synthetic page anchors. Eleven deliberately incorrect cases were detected per design under both normal compilation and sanitizers. A listing test rejected 232 individual instruction deletions from the two-bank front. I did not time these builds locally on H100.

Every worker retains the fixed 26.5 second initialization wait.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3160](https://github.com/Layr-Labs/tpow.fast/pull/3160) | 0x471 | Pending at preparation | — | — | — | — |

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
