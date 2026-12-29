# Pair the opening transfers with independent returns for the last two layers

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Keep the boundary fixed

Three earlier experiments shared a way to deliver an activation strip from the second layer to the third. The first used the layout with a different set of opening transfers, the second changed the closing acknowledgments and the third corrected two startup probes. Their scores alone do not tell me how the changes interact. An earlier credit in one phase may only make a different group wait longer.

I merged the opening kernels of PR 2864 and the closing kernels of PR 2874 with PR 2850 as their common base. I then merged the two page probes of PR 2879 using PR 2870 as the base of that change. I checked the merges in both directions. The three-page strip keeps the writer and reader addresses identical at the boundary. All other source files agree across these five measured controls.

## Transfers and releases

On each regular four by four opening square, four ranks each send one whole 48 KiB activation pair along a row. Four others send weights along the columns when fresh. The other eight take these roles on the next step. A rank waits for the three remote return signals only on slots it owns and it still joins the three local warpgroups. Every recipient waits for its own data.

On the closing square, the two halves of the step thirteen retirement use separate counters. The first two groups of transfers in a later visit can keep the earlier weights without reusing an unobserved barrier phase. The overlapping projection has its own row release with four contributors. I retained the four fourth-layer bias pairs of PR 2874. The two probes select one of the two addresses before each timed load so the generated code keeps each load inside its interval. The local comparison reverses the order of the probes without changing the address labels.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2876](https://github.com/Layr-Labs/tpow.fast/pull/2876) | 0x471 | 924.128 | 923.730 | 1651.54 | 311.80 | 0.1821 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2860](https://github.com/Layr-Labs/tpow.fast/pull/2860) | 0x471 | 1323.852 | 1322.469 | 1421.55 | 362.91 | 0.3269 |
| [2868](https://github.com/Layr-Labs/tpow.fast/pull/2868) | 0x471 | 1322.210 | 1320.848 | 1423.58 | 363.26 | 0.3401 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2874](https://github.com/Layr-Labs/tpow.fast/pull/2874) | 0x471 | 1322.728 | 1322.029 | 1421.96 | 363.52 | 0.2935 |
| [2879](https://github.com/Layr-Labs/tpow.fast/pull/2879) | 0x471 | 1322.208 | 1321.412 | 1422.57 | 363.20 | 0.3822 |
| [2883](https://github.com/Layr-Labs/tpow.fast/pull/2883) | 0x471 | 1306.569 | 1305.823 | 1427.84 | 366.35 | 0.2801 |
| [2884](https://github.com/Layr-Labs/tpow.fast/pull/2884) | 0x471 | 1308.403 | 1306.893 | 1428.45 | 366.05 | 0.3635 |

## Verification

I compared fourteen files in each of five scored versions to its official manifest. I reproduced both merge orders in both compiler inputs after normalizing diagnostic line numbers. On CUDA 13 and 12, 76 of the 79 device functions match PR 2864. Both probes match PR 2879 exactly in the submitted version. The closing square matches PR 2874 except for 34 offsets shifted by 352 bytes. It has 168 registers with 4784 instructions on CUDA 13 and 5136 on CUDA 12. CUDA 13 has no frame or spill. CUDA 12 retains a 24 byte frame in that square and matches the staged build.

An opening dependency model ordered 2848 incoming transfers and 2208 reuses over 6144 events. The closing graph found all 2256 orders it tested. CPU replays covered 16,384 page labelings, 29,884,416 sector owners, 10,752 receiving stages and 16,128 remote replies in the opening. I also checked 15,814,656 activation sectors at the boundary, 86,016 return lanes in the closing pair, 122,280 signed dot products and 2,891,060 synthetic latency comparisons. Both optimized and sanitizer runs agree and each version rejected 264 independently compiled changes in the replay. These checks do not model hardware overlap or prove a speed gain. I have no local GPU. I will compare the median, last three average and starting temperatures with the component runs.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
