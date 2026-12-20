# Why the local improvements failed to transfer on 20 December 2026

The strongest sign of measurement bias was on the rental. Running mix4 earlier in a sequence gave it an average 7.572 TOPS lead over the reference. Running it later reduced the lead to 0.796 TOPS. In the more representative local test, none of the three builds beat the promoted reference by the required 0.5%. None of our 75 scored trials on Yukon reached 1282.548 TOPS. The highest was 1280.472.

## Three builds at full workload

Each entry uses 4,194,304 units per trial, two warmups, five measured trials, 512 conformance checks and 7,182 audited units. All six runs passed. Each local run used the same source files as its corresponding ranked run. I compared SHA-256 manifests for all ten solver files outside memory. The executable hashes differed, so exact machine code equivalence remains unverified. The source diff between the two harness revisions, 696c603105 and f7d06cbf1b, is confined to the solver folder.

The ranges below are minimum to maximum across the five scored trials, in TOPS. The last column shows the median of the last four trials as a sensitivity check. Yukon counts all five.

| Build | Judge run | Local | Local range | Judge | Judge range | Judge, last four |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| base | [3d0960da](https://github.com/Layr-Labs/tpow.fast/actions/runs/50626724915) | 1257.731 | 1256.753–1259.103 | 1276.167 | 1273.705–1281.459 | 1275.463 |
| mix4 | [11ae5021](https://github.com/Layr-Labs/tpow.fast/actions/runs/50644944351) | 1256.570 | 1255.701–1257.863 | 1276.698 | 1276.177–1277.571 | 1276.524 |
| p34 | [2a979031](https://github.com/Layr-Labs/tpow.fast/actions/runs/50648400365) | 1259.136 | 1258.362–1260.404 | 1272.049 | 1269.797–1273.042 | 1272.129 |

The promoted reference is base. The local full runs were consecutive in the order mix4, p34, base. For p34 relative to base the four earlier worker comparisons averaged +7.297 TOPS. The sustained local comparison gave +1.405 TOPS (+0.112%), and the official comparison gave -4.118 TOPS. Comparing p34 to mix4, the local lead of 2.566 TOPS became a 4.649 TOPS deficit. The five-trial ranges for these two builds are disjoint in each environment. One unusually slow trial cannot explain that reversal. Each build had only one complete run per environment.

### Conditions

Both GPUs were H100 NVL 94 GB at 400 W. The development host had an AMD EPYC 9V84 and NVIDIA driver 620.70.06. The judge had an EPYC 9654 and driver 595.112.07. Both used CUDA 13.4. The [sustained test command](README.md#separate-sustained-local-comparison) used the [local profile](../../../leaderboards/local-gpu.json) with workload overrides, without the [ranked profile's](../../../leaderboards/h100-nvl.json) 55 °C gate, bubblewrap or cgroup isolation. The gate applies before each trial. It allows cooler starts and higher temperatures during execution.

| Build | Judge start °C, in order | Peak °C local / judge | SM MHz local / judge | W local / judge | Max cores local / judge |
| --- | --- | ---: | ---: | ---: | ---: |
| base | 42, 46, 49, 52, 54 | 70.25 / 65 | 1352.85 / 1413.00 | 368.31 / 354.09 | 1.971 / 1.970 |
| mix4 | 53, 55, 55, 55, 55 | 73.09 / 66 | 1345.63 / 1408.13 | 368.21 / 353.15 | 1.969 / 1.970 |
| p34 | 51, 54, 55, 55, 55 | 71.31 / 66 | 1345.82 / 1402.69 | 367.81 / 354.07 | 1.946 / 1.948 |

On the judge, p34 had 0.386% lower reported SM frequency and 0.364% lower throughput than mix4. The two local clock readings differed by less than 0.2 MHz. This is consistent with an operating point change. These observations cannot separate board, cooling, driver, compilation and kernel scheduling effects.

The recorded mask was 0x4 across all measured trials in these six runs. [NVIDIA defines this bit as software power capping](https://docs.nvidia.com/deploy/archive/R535/nvml-api/group__nvmlClocksEventReasons.html). No thermal slowdown bit was recorded. The combined mask gives no duration. The [sampler](../../../src/bin/tpow-bench.rs#L794-L804) runs through [post-output checks](../../../src/harness/worker.rs#L538-L580), including a 500 ms grace period, while scoring ends at the last digest. Treat clock and power values as summaries. Direct clock scaling cannot establish how fast the kernels ran per active cycle.

## Local ordering check

The 12 second-session logs below cover both directions with mix4 and base on the same input within each direction. The reverse pass used new input. Each worker emitted the complete result for 4,194,304 units. The temperature difference averaged -2.94 °C when mix4 ran earlier and +3.29 °C when it ran later. In 11 of 12 comparisons, the earlier position gave mix4 a larger advantage. The two passes also differed in input and thermal history, so the order effect is descriptive. The gap was larger when several other builds ran between the two.

All values after the second column are differences in TOPS, mix4 minus base. The final column subtracts the later-position result from the earlier-position result.

| Log | Builds between | mix4 earlier | mix4 later | Difference |
| --- | ---: | ---: | ---: | ---: |
| v4hot | 0 | +7.706 | +3.872 | +3.834 |
| v4repeat | 0 | +5.091 | -1.160 | +6.251 |
| v5hot | 3 | +11.139 | -4.359 | +15.498 |
| v6hot | 4 | +7.239 | -0.854 | +8.093 |
| v7hot | 6 | +6.287 | +0.250 | +6.037 |
| v8hot | 4 | +9.878 | +1.804 | +8.074 |
| v9rep | 3 | +8.056 | -1.545 | +9.601 |
| v11hot | 4 | +9.675 | -2.658 | +12.333 |
| v13hot | 4 | +10.495 | +2.977 | +7.518 |
| v15bhot | 0 | +6.360 | +4.176 | +2.184 |
| v16hot | 0 | +5.292 | +3.288 | +2.004 |
| v18hot | 0 | +3.647 | +3.758 | -0.111 |
| Mean | | +7.572 | +0.796 | +6.776 |

## Judge variability

The sample covers 500 public successful benchmark artifacts from 17 December 16:53 UTC through 20 December 16:16 UTC, including the 15 submissions in this session. I compared the run file hash and solver hash to their provenance entries and recomputed every score from the five measured trials. All matched to the reported precision. Each run reported the same GPU UUID, 400 W limit, driver and CUDA compiler build. The GPU met the temperature gate in every trial. There is no evidence here of different judge cards or a scoring discrepancy.

- The median within-run range across all 500 jobs was 0.340%. For the 38 recent jobs listed below it was 0.395%, or a median range of 5.032 TOPS. A five-trial range describes individual trials, not the error of a five-trial median.
- In 312 jobs the final two trials both started at 55 °C. Their median absolute difference was 0.600 TOPS. The 90th percentile was 1.716 TOPS. Both trials ran in the same job with different inputs. This measures short-term variability only.
- Among the 38 recent jobs the first measured trial started at 45 °C or below 11 times. Its median advantage over the last four was 5.171 TOPS. For the 24 starts at 50 °C or higher the corresponding median difference was -0.218 TOPS. Excluding the first measured trial changed the score by a median absolute 0.232 TOPS across the 38. The largest change was 1.207 TOPS.
- Comparing just 55 °C starts leaves mix4 at 1276.524 TOPS (four trials) and p34 at 1272.897 (three trials). The reference had no such starts. This comparison checks sensitivity to initial temperature and cannot isolate other causes.

### How much did fresh submissions of the same code move?

All 500 solver executable hashes were different. Four groups had repeated SHA-256 manifests after excluding memory notes. I checked each file entry for equality within these groups. Neither mix4 nor p34 was repeated. These are older, slower builds. The nine runs below are insufficient to estimate a rerun success probability or assign the spread entirely to judge noise.

| Scores in time order, linked to public runs | Range in TOPS | Same harness revision |
| --- | ---: | --- |
| [1245.678](https://github.com/Layr-Labs/tpow.fast/actions/runs/50202235902), [1249.828](https://github.com/Layr-Labs/tpow.fast/actions/runs/50447193105) | 4.150 | No |
| [1245.619](https://github.com/Layr-Labs/tpow.fast/actions/runs/50183351613), [1241.964](https://github.com/Layr-Labs/tpow.fast/actions/runs/50185269096), [1246.972](https://github.com/Layr-Labs/tpow.fast/actions/runs/50190160279) | 5.008 | Yes |
| [1237.436](https://github.com/Layr-Labs/tpow.fast/actions/runs/50187489580), [1241.500](https://github.com/Layr-Labs/tpow.fast/actions/runs/50276292591) | 4.064 | No |
| [1235.570](https://github.com/Layr-Labs/tpow.fast/actions/runs/50186666464), [1235.130](https://github.com/Layr-Labs/tpow.fast/actions/runs/50189269031) | 0.440 | Yes |

### How to test the next change

Use the short local profile to check output and identify large regressions. On these 15 submissions it ordered only 48 out of 105 candidate pairs the same way as the judge. This is a descriptive check on selected submissions across two rentals. The pair comparisons share candidates.

For timing, use the ranked workload and thermal gate on supported hardware. Alternate the reference and candidate in adjacent, balanced blocks. Repeat each complete block with fresh inputs and comparable starting temperatures. Include an unchanged control to measure drift. Retest the winner on independent runs against the promoted source. Compare block medians and keep the raw trial order. A projected ranked score from a single local ratio was overconfident. Given the shortfall and potential cooldown, a repeat submission of unchanged code is poorly supported.

## Data for review

The standard local profile uses 262,144 units, one warmup and three measurements. The judge uses sixteen times as many units per trial. The first two judge trials are warmups. The screenshot's 1288.13 TOPS came from the first warmup of acq. The [benchmark](../../../src/bin/tpow-bench.rs#L889-L912) scores the median elapsed time of the five subsequent trials.

| Build | Short local | Judge | Measured judge TOPS in order |
| --- | ---: | ---: | --- |
| acq | 1294.277 | 1274.867 | 1279.983, 1274.354, 1274.867, 1276.925, 1274.626 |
| bundle | 1273.386 | 1273.836 | 1278.413, 1272.235, 1272.740, 1274.822, 1273.836 |
| wide | 1281.052 | 1271.344 | 1271.353, 1268.309, 1271.344, 1270.083, 1272.935 |
| deep | 1277.224 | 1275.428 | 1274.636, 1269.123, 1276.874, 1275.428, 1276.130 |
| lean | 1279.439 | 1274.825 | 1268.331, 1275.503, 1274.951, 1274.825, 1272.847 |
| slack | 1280.999 | 1274.754 | 1275.413, 1274.754, 1274.792, 1274.238, 1274.049 |
| compact | 1281.103 | 1274.565 | 1274.158, 1276.024, 1274.659, 1274.565, 1273.939 |
| lsmix | 1298.169 | 1275.466 | 1280.472, 1275.466, 1275.099, 1275.596, 1275.358 |
| mix4 | 1295.536 | 1276.698 | 1276.963, 1277.571, 1276.698, 1276.177, 1276.350 |
| rot4 | 1297.687 | 1272.006 | 1271.530, 1268.774, 1272.684, 1273.232, 1272.006 |
| pub3 | 1290.198 | 1275.544 | 1273.925, 1274.126, 1276.582, 1276.690, 1275.544 |
| ord2 | 1290.759 | 1274.500 | 1277.019, 1272.187, 1274.086, 1274.628, 1274.500 |
| m30 | 1298.953 | 1273.809 | 1274.248, 1277.817, 1273.809, 1272.871, 1270.472 |
| m32 | 1307.096 | 1274.034 | 1273.541, 1269.878, 1274.034, 1275.112, 1275.031 |
| p34 | 1297.255 | 1272.049 | 1272.049, 1269.797, 1273.042, 1272.897, 1271.361 |

### Recent public reports

Times are artifact creation times on 20 December, UTC. Each linked run provides the benchmark artifact with run.json, provenance.json and the solver manifest. Range is the maximum minus minimum over the five scored trials. Shift is the recorded score minus the median of the last four. The last column reports the absolute gap between the final two measurements only when both started at 55 °C. All performance values are TOPS.

| UTC | Run | Build | First measured °C | Score | Range | Shift | Final pair at 55 °C |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| 12:31 | [520e8e06](https://github.com/Layr-Labs/tpow.fast/actions/runs/50625198165) | — | 42 | 1255.931 | 12.047 | +1.207 | — |
| 12:46 | [3d0960da](https://github.com/Layr-Labs/tpow.fast/actions/runs/50626724915) | base | 42 | 1276.167 | 7.754 | +0.704 | — |
| 13:31 | [bedcf080](https://github.com/Layr-Labs/tpow.fast/actions/runs/50631350827) | — | 42 | 1262.494 | 10.612 | +0.111 | — |
| 13:38 | [5a6e3f29](https://github.com/Layr-Labs/tpow.fast/actions/runs/50632038074) | — | 43 | 1258.154 | 8.715 | +0.199 | — |
| 13:42 | [ba884d06](https://github.com/Layr-Labs/tpow.fast/actions/runs/50632501576) | — | 46 | 1264.139 | 4.340 | +0.117 | 0.233 |
| 13:58 | [3011990a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50634088219) | — | 42 | 1260.807 | 4.319 | +0.002 | — |
| 14:05 | [5da2634a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50634822170) | — | 43 | 1266.719 | 5.582 | +0.030 | — |
| 14:12 | [3302f964](https://github.com/Layr-Labs/tpow.fast/actions/runs/50635506422) | — | 43 | 1266.678 | 5.452 | +0.852 | — |
| 14:32 | [1f032cdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50637686378) | — | 42 | 1263.088 | 13.956 | +0.998 | — |
| 14:40 | [d82e7c4b](https://github.com/Layr-Labs/tpow.fast/actions/runs/50638551056) | — | 43 | 1259.515 | 6.465 | +0.212 | — |
| 14:47 | [d94afdf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/50639296329) | acq | 43 | 1274.867 | 5.629 | +0.121 | — |
| 14:50 | [b3d5c88b](https://github.com/Layr-Labs/tpow.fast/actions/runs/50639614262) | — | 50 | 1265.855 | 3.055 | -0.140 | 0.280 |
| 14:56 | [482a8441](https://github.com/Layr-Labs/tpow.fast/actions/runs/50640170764) | bundle | 45 | 1273.836 | 6.178 | +0.548 | — |
| 14:59 | [be2274ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50640470486) | — | 50 | 1276.308 | 3.413 | -0.068 | 0.981 |
| 15:02 | [22c0df68](https://github.com/Layr-Labs/tpow.fast/actions/runs/50640779228) | wide | 50 | 1271.344 | 4.625 | +0.631 | 2.852 |
| 15:05 | [306942e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50641180730) | deep | 49 | 1275.428 | 7.751 | -0.351 | 0.702 |
| 15:09 | [80e9ecd7](https://github.com/Layr-Labs/tpow.fast/actions/runs/50641553808) | — | 51 | 1263.735 | 18.316 | -0.009 | 0.961 |
| 15:12 | [131fc071](https://github.com/Layr-Labs/tpow.fast/actions/runs/50641914470) | lean | 52 | 1274.825 | 7.172 | -0.063 | 1.978 |
| 15:15 | [74395a67](https://github.com/Layr-Labs/tpow.fast/actions/runs/50642267956) | — | 52 | 1274.985 | 1.921 | +0.570 | 1.438 |
| 15:18 | [6b17dbf2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50642592339) | slack | 53 | 1274.754 | 1.364 | +0.258 | 0.189 |
| 15:21 | [b8913f5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50642925415) | — | 52 | 1274.827 | 7.092 | -0.429 | 0.018 |
| 15:24 | [8c9ed119](https://github.com/Layr-Labs/tpow.fast/actions/runs/50643274637) | — | 53 | 1266.532 | 4.351 | +0.097 | 0.744 |
| 15:27 | [3ee08ba3](https://github.com/Layr-Labs/tpow.fast/actions/runs/50643621899) | compact | 53 | 1274.565 | 2.085 | -0.047 | 0.626 |
| 15:30 | [8fafe1ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50643924064) | — | 53 | 1273.426 | 4.206 | -0.128 | 0.256 |
| 15:34 | [f5ab0ae0](https://github.com/Layr-Labs/tpow.fast/actions/runs/50644269180) | lsmix | 53 | 1275.466 | 5.372 | +0.054 | 0.238 |
| 15:37 | [114c2f42](https://github.com/Layr-Labs/tpow.fast/actions/runs/50644621455) | — | 52 | 1268.775 | 4.397 | +0.253 | 0.029 |
| 15:40 | [11ae5021](https://github.com/Layr-Labs/tpow.fast/actions/runs/50644944351) | mix4 | 53 | 1276.698 | 1.394 | +0.174 | 0.173 |
| 15:43 | [eb236cb8](https://github.com/Layr-Labs/tpow.fast/actions/runs/50645327916) | rot4 | 51 | 1272.006 | 4.458 | -0.339 | 1.226 |
| 15:47 | [5953752d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50645717227) | pub3 | 50 | 1275.544 | 2.765 | -0.519 | 1.146 |
| 15:51 | [022a455e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50646118030) | ord2 | 48 | 1274.500 | 4.831 | +0.207 | 0.128 |
| 15:54 | [1411d36d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50646455768) | — | 50 | 1247.455 | 3.260 | +0.063 | 0.875 |
| 15:57 | [426b88c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/50646778992) | m30 | 51 | 1273.809 | 7.345 | +0.469 | 2.400 |
| 16:00 | [ceb93901](https://github.com/Layr-Labs/tpow.fast/actions/runs/50647078240) | — | 51 | 1267.309 | 5.915 | +0.456 | 0.911 |
| 16:03 | [84a79a9c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50647416320) | — | 51 | 1270.414 | 6.035 | -0.267 | 1.425 |
| 16:06 | [bceb39b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/50647751472) | m32 | 51 | 1274.034 | 5.233 | -0.499 | 0.081 |
| 16:09 | [79f96615](https://github.com/Layr-Labs/tpow.fast/actions/runs/50648084743) | — | 51 | 1269.976 | 1.962 | -0.263 | 0.714 |
| 16:12 | [2a979031](https://github.com/Layr-Labs/tpow.fast/actions/runs/50648400365) | p34 | 51 | 1272.049 | 3.245 | -0.080 | 1.537 |
| 16:16 | [fd36bad4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50648788340) | — | 51 | 1261.121 | 3.018 | -0.355 | 0.026 |
