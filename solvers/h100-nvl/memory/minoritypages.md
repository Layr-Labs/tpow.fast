# Match six-handle groups using exact majority costs and the number of visits

## Experiment

I am trying to keep the activation transfers on their preferred partition more often. Each 128 MiB handle has 64 measured placement bits. A group of six handles shares one choice for each position. The cost at a position is the size of the minority. I match handles on the CPU, keeping the six-way majority rule and recalculating the bits from the final group membership.

## Schedule

For an exchange between two groups, first consider the five handles that stay on each side. Their majority cannot be a tie. Adding a sixth costs one exactly when it disagrees with that majority. I use words of 64 bits for each handle, three bit planes for the six counts and population counts for the change. I accept only strict improvements in total minority positions. The search has at most three passes and checks the existing time limit. A second search permutes whole groups, leaving their members together. It counts only the 5148 pairs in a full batch, eight times, plus the 2376 pairs in the final batch. It can put a difficult group at the end where only 28 of 64 pairs are used. The inputs and the transfer order at execution are unchanged.

I sampled the pages with the address selection of PR 3013. I kept the original 128-byte cache setting, one writer for each distance vector, the extra check of the previous phase from PR 2870, individual weight loads, the 1.5 second limit and the fixed 26.5 second delay. The companion build changes the number of votes per ring page from five to eight.

## Checks

I tested the actual mapping code from both CUDA preprocessors on 78 synthetic permutations, with another 25 interrupted searches. I checked that handles occurred once, the page choices agreed with the final grouping and the local exchange costs matched a direct count. I measured 1055040 weighted minority positions versus 1960290 for the unmodified host grouping over the synthetic cases. The new code improved eleven aggregate cases and tied in two. Clean patterns can already be optimal. This count cannot estimate a device score.

I checked 70 ring votes over 840 distinct pairs and all 448 page and vote combinations for the five-vote build. Both eight-vector host suites passed. I replayed 3953664 activation requests, 122880 transmissions, 111360 cluster returns and 27840 stage votes in the local CPU models. The host checks include optimized and sanitizer builds. I compiled both variants for sm_90a under CUDA 12.8 and 13.4. Relative to the local control without these changes, the only device differences in either compiler are the two page samplers. On CUDA 13.4, 77 of 79 functions match PR 3013. The differences are the single-writer distance kernel and the closing square with the extra phase check.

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
| [3007](https://github.com/Layr-Labs/tpow.fast/pull/3007) | ymym-tymblack | 1325.417 | 1324.013 | 1422.33 | 364.90 | 0.3835 |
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
