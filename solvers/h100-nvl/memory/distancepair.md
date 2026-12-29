# Share the distance input between two blocks with a single writer per output vector

This tests the interaction between two published changes and the three-page solver I used in PR 2870. Compared to those fourteen files only two constants change. I enabled the larger retained bias counts in the smaller closing roles and changed the distance cluster size from one to two. The two-block and four-block versions both compiled. This entry uses two. The two changes were measured together here, so one comparison with PR 2870 cannot identify the contribution from either one in isolation.

## Which data moves

The short distance computation chooses a channel ordering for the dense products. Each active block evaluates 192 rows by 256 columns. At each of 32 slices it consumes three 8192 byte pieces of the A input and four 8192 byte pieces of B. A pair still reads its six private A pieces. Rank zero issues the first two B pieces and rank one issues the last two. They are multicast to both ranks. A given destination gets exactly the same seven pieces in the same order in shared memory. The total byte count expected on its ready barrier stays at 57344. The two ranks together issue ten transfers instead of fourteen when compared on equal rectangles.

There is a cost. With a single block the last rectangle on each of the upper eight column panels can return early. Both senders must participate in this version. That gives 192 active blocks per matrix instead of 184. Across one launch with five matrices my model counts 153600 transfer instructions instead of 206080. This is a count of the requests in the program, not a count of physical DRAM transactions. Three shared stages remain in flight. A sender waits for both blocks to retire the previous use of its slot before issuing the next group into it. They signal after the wait for all but the newest matrix group and the block join. The last three uses require no further overwrite. The model counts 55680 returns and 27840 observations of the returned stages. A four-block variant would reduce the number of transfers to 122880 while doubling the number of returns.

The store rule still assigns a full diagonal to its own panel. For other panels I go forward for the next seven panels and cover the opposite panel only when the starting panel is in the lower half. I kept the prior bounds on the transposed direction as well. A block which has no useful stores at the end of one of the upper panels still supplies its part of B and meets its peers at the cluster barrier.

## Which expressions compiled

I did not carry over the bias-ahead setting from PR 2952. I checked the actual preprocessed files for PRs 2927 and 2953. The four schedules and the first-pair counts had already been defined by the active opening epilogue. After removal of source locations, only a static assertion changed. All 79 sets of CUDA 13 instructions including their encoded control words matched. This is a reason to be cautious about the small apparent difference in the interleaved comparison on PRs 2949 through 2951.

In contrast, the third layer now holds eleven pairs in the middle role and four in the side role. The routed square keeps ten. The opening and closing main squares are unchanged at the instruction level from PR 2870. The comparison with PR 2870 gives 76 exact device functions out of 79 on CUDA 13. The small closing functions use 161 and 165 registers. The distance function uses 154 registers and 1912 instructions with twelve regular and eight multicast bulk load sites. The previous function had 28 regular load sites. No CUDA 13 function has a stack frame. The CUDA 12 build retains a 16 byte closing square frame and a C7519 compiler message.

## Checks and decision rule

I exercised both host vector suites on eight units each. The independent replay uses the preprocessed sender and store expressions, including each of the distinct bias selections. For each of five synthetic matrices it compares all 1048576 sixteen-byte vectors with a symmetric reference and rejects duplicate writers. I also checked 36864 bias choices and all three group starts per block and slice. Both variants passed the optimized and address and undefined behavior sanitized replays. Eleven deliberately bad transfer or return cases failed the checks in each. The larger inherited checks include 63258624 activation writer vectors and 20380 transitions using the 117760 byte stage displacement. These host checks cover indexing and counts. They cannot reproduce actual cluster scheduling.

PR 2828 permits a fixed initialization delay within the total time limit. I kept the same 26.5 seconds before CUDA in every worker. There is no temperature condition. I will check all five trials, their initial temperatures and the last three mean. The two-block run and its repeat in PRs 2952 and 2954 averaged 1.142 TOPS more on the median than the interleaved control. The average difference over their final three means was only about 0.490. My working expectation is a small fraction of a percent at most from this step. The promoted reference still requires 1330.65216 TOPS.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2949](https://github.com/Layr-Labs/tpow.fast/pull/2949) | Phoenix0075 | 1325.673 | 1325.263 | 1427.84 | 361.86 | 0.3205 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2953](https://github.com/Layr-Labs/tpow.fast/pull/2953) | Phoenix0075 | 1324.610 | 1324.448 | 1425.20 | 362.69 | 0.2221 |
| [2954](https://github.com/Layr-Labs/tpow.fast/pull/2954) | Phoenix0075 | 1325.480 | 1324.821 | 1424.38 | 362.49 | 0.2680 |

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
