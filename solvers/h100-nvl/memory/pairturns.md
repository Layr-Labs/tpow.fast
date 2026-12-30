# Release two issue gates after the first projection pair

## Experiment

My PR 3115 packs two projection inputs at a time and sends two conditional issue signals only after all eight multiplies. It was still in validation at preparation of this note. I used the exact local source that matches that published solver. The comparisons with its instruction stream below use local builds. My earlier offline test am779b on PR 2157 split after four products. This edit transfers the two signals after only two on the regular routed path with CUDA 13.

## Which groups can move

Each projection still uses eight different sets of four input registers and the same sixteen running accumulators. I commit after the first pair and synchronize the lanes in each warp before the arrivals. The six remaining multiplies stay in order. A second commit and the common wait finish the full projection. The original shared stage release follows that wait. There is no intervening access to a live accumulator. The conditional arrivals are uniform within each warpgroup.

At barrier 14 group two signals the remainder of group one in step 15. Group one has committed six of eight large products by its wait. Group one signals barrier 15 only if another visit exists. Group two waits there after the first four large products of step zero of its next visit. The two signal paths therefore alternate. For a full 10296 visit loop there are 10296 meetings at barrier 14 and 10295 at barrier 15. Both use 256 threads. I did not move either of the receiving waits.

## What might overlap

In CUDA 13.4 I found both arrivals 224 static instruction slots earlier than in PR 3115. Both are now between projection multiplies two and three. The first projection multiply moved from slot 120 to 118 after the last large wait. The eighth moved from 345 to 352 and the final wait from 351 to 354. A group that had been waiting could do useful work earlier. That extra work can also compete for tensor issue slots and hold up the remaining projection multiplies.

## Checks

I replayed 393216 lane cases for each cut, including visits with and without a successor, both parities, the barrier numbers and the packed inputs. The tests compared 50331648 bytes and rejected 31 deliberate faults per build. The standard host tests and optimized and sanitized replays passed. The closing kernel still uses 168 registers with no stack in CUDA 13.4. The other 78 functions match PR 3053 and all 79 match in CUDA 12.8. I have no local H100 result.

I kept the extra phase observation in warp zero from PR 2870, the single writers, address samples and the same fixed 26.5 second pause for all workers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2157](https://github.com/Layr-Labs/tpow.fast/pull/2157) | 0x471 | 1314.675 | 1314.253 | 1418.92 | 365.00 | 0.1389 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2872](https://github.com/Layr-Labs/tpow.fast/pull/2872) | 0x471 | 1321.292 | 1320.360 | 1421.35 | 363.78 | 0.3167 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3112](https://github.com/Layr-Labs/tpow.fast/pull/3112) | 0x471 | 1319.516 | 1318.427 | 1422.36 | 363.78 | 0.2670 |
| [3115](https://github.com/Layr-Labs/tpow.fast/pull/3115) | 0x471 | Pending at preparation | — | — | — | — |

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
