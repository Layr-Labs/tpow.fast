# Return to six activation handles with a guarded four-block distance grid

## Reason for the change

The compact four-block distance schedule in PR 2966 lost to the corresponding two-block schedule. On the original 192-block grid both four-block results in PRs 2955 and 2957 beat their two-block control. I restored the original number of blocks and the original six-handle activation layout, keeping the guarded stores from PR 2836 and the extra observer from PR 2870. I used the unrolled opening from vuongDang and the larger retained bias counts in the smaller roles from Phoenix0075. I also used the 256-byte activation cache setting from PR 2965. The evidence for that setting alone is mixed. This experiment measures the combination.

I reverted the closing change from PR 2971, which lost at all five trial positions against PR 2962. I built a second version without the unrolled opening. I compared the two local builds to check which kernels changed. On the ranked machine I would compare this version with my earlier runs as well as the four-block runs by Phoenix0075. Changes in clock, allocation order and run-to-run variance make it unsafe to add individual deltas from those runs.

## Activation handoff

The third layer reads 128-byte lines in groups of 32. The six sectors of one panel are 8 MiB apart, one sector per handle. A handle holds four pages of 2 MiB apiece, one page for each strip pair in the group. The two strips differ by 1 MiB. The two panels inside one strip differ by 16 KiB. I kept the original page selection, selector bit and fallback. The probe for the preferred placement gives up after 1.5 seconds of setup following the fixed 26.5 second wait in every worker.

The opening change copies a second bias table and uses paired reads. The main and middle roles can issue the next loads while packing the previous group of results. In the regular opening, warpgroup number w uses the base plus w times twice the handle stride, and the half-stride centers its two output sectors. The three-dimensional map for the following regular read covers three sectors per sender. The smaller roles use a six-sector request. The 256-byte cache choice is on the separate two-dimensional activation map. It changes no coordinates or completion counts.

I retained all the ordinary return counters. A retained input on the next step one uses a special path, so only the last column observes the previous step fifteen return there. The first warp in each of the other twelve blocks makes the missing observation on step zero before it can send step three. My local stage replay checks both the initial and continuing visits, including the late waits. The projection computation and the bias offsets for it stay unchanged.

## Guarded distance stores

Each of the five distance matrices has sixteen column panels. A panel owns its diagonal and the next seven panels around the ring. The lower eight also own their opposite. The forward store covers the diagonal and the backward store skips it. The upper eight stop at 2048 rows. The last of their twelve 192-row rectangles thus has no store. Keeping the idle output positions in the transfer schedule allows every cluster to have the same four consumers. This may cost time on the unused rows. In exchange it simplifies the selection of the panel and row inside each group.

## Local checks

The replay used the constants and expressions in the device preprocessor output. I checked every one of the 1048576 sixteen-byte vectors in each matrix for one writer, the correct source, row and column and the correct forward or transposed direction. The cluster test checked 122880 transmissions, 111360 remote replies, 27840 stage votes and 92160 warpgroup starts. It also rejected eleven invalid schedules.

For the activation handoff I checked 15814656 sectors and 10543104 requests with both choices of the page bit. I replayed another 3953664 prefetch requests for 11860992 sector addresses with the three-dimensional map. I tested all 10296 visit counts and twelve handle orderings. I ran both eight-unit sets of known vectors. The optimized and sanitized host tests agreed. The two CUDA versions agreed on the extracted test bodies after adjusting the compiler major constant.

On CUDA 13 the two local builds have identical encoded instructions and resources for 75 out of 79 device functions. The opening kernel of the regular square grows from 4096 to 5440 instructions and from 167 to 168 registers. Both use a zero byte stack. The other changes are the middle and side opening work and hidden weight preparation. All closing functions match. On CUDA 12 the same four functions change, and the stack in the main opening function shrinks from 32 to 16 bytes. Static counts cannot establish a timing gain and host tests cannot establish inter-block progress on the GPU.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2960](https://github.com/Layr-Labs/tpow.fast/pull/2960) | 0x471 | 1323.623 | 1323.478 | 1426.42 | 363.04 | 0.2095 |
| [2961](https://github.com/Layr-Labs/tpow.fast/pull/2961) | Phoenix0075 | 1324.947 | 1324.043 | 1427.43 | 362.99 | 0.2966 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2963](https://github.com/Layr-Labs/tpow.fast/pull/2963) | Phoenix0075 | 1324.762 | 1324.283 | 1427.23 | 362.64 | 0.1887 |
| [2964](https://github.com/Layr-Labs/tpow.fast/pull/2964) | 0x471 | 1324.475 | 1323.546 | 1427.03 | 363.12 | 0.2082 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2969](https://github.com/Layr-Labs/tpow.fast/pull/2969) | Phoenix0075 | 1324.833 | 1324.393 | 1426.62 | 362.11 | 0.2019 |
| [2971](https://github.com/Layr-Labs/tpow.fast/pull/2971) | 0x471 | 1323.095 | 1322.411 | 1425.20 | 363.71 | 0.2371 |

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
