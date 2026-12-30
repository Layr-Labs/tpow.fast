# Test a slower rotation of the two regular side weight panels

## Experiment

I changed two calls to the existing cyclic side reader. Each starts at a position in a 64 KiB stream of weights. The two panels contain 32 KiB each. A later reader should catch up with an earlier one on the same line if they are close enough and use the same hardware path. The stream advance has been 112 bytes per clock since PR 1322. I tried 104 on the second and third layer side paths. My other local build uses 120.

The published calibration in PR 1352 used a different card near 1335 MHz. Recent ranked runs like PR 3022 show roughly 1427 MHz. If the limiting transfer rate is roughly constant in bytes per second, the earlier setting scales to about 104.8 bytes per clock. If it scales with the SM clock there need be no gain from this adjustment.

## Scope of the timing model

I modeled two readers of the same stream with a common clock, one copy of each 128-byte line and uniformly distributed start delays of 1 through 512 clocks. For a transfer rate of 104.76 bytes per cycle and a 20-cycle tolerance, the fraction of line pairs that align is 59.30 percent at 104 and 42.37 percent at 112. With 112 bytes per cycle of actual service, those fractions become 42.52 and 56.16 percent. I cross-checked the formula with a direct simulation of every line in 3780 cases. There is no measurement of the actual tolerance, relative starts or in-flight line merging here.

## Data path

For either starting panel I copy the suffix, the other whole panel and the original prefix. The two partial lengths are nonzero multiples of 128 and add to 32768. The gap between source panels and the gap between shared memory destinations are unchanged. The clock only selects the order of the copies. All reads and writes take place on every call, with the original barrier credit and waits.

I used the 39-grid version with six handles per group, 64 pages per handle, 128-byte activation promotion, the earlier page samplers and four-block distance clusters with three stages. The single distance writers and the extra counter observation from PR 2870 are both present. I kept the fixed 26.5 second wait before CUDA and the 1.5 second mapping cutoff.

## Checks

I compiled both alternatives with CUDA 12.8 and 13.4. In the disassembly each alternative differs from the control in the same two functions out of 79. I checked all 18 differing instruction lines in the opening side path and all 22 in the closing side path. The only changes are the immediate factors. Both alternatives passed the host tests, cluster checks, placement tests and distance checks.

I extracted all three transfers from the active device text and replayed the low 16 clock bits, both at zero and in the last 65536 ticks before wraparound. With the control and the proposed rate this covers 262144 triples. Each panel was covered exactly once. The 256 possible starting lines occurred with equal frequency. The optimized and sanitizer builds also rejected 1310720 altered triples with gaps, overlaps, misalignment, wrong sources or shifted destinations.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1322](https://github.com/Layr-Labs/tpow.fast/pull/1322) | 0xChqrles | 1306.056 | 1305.989 | 1409.19 | 367.28 | 0.3379 |
| [1352](https://github.com/Layr-Labs/tpow.fast/pull/1352) | 0xChqrles | 1306.716 | 1306.113 | 1410.41 | 366.40 | 0.3652 |
| [2146](https://github.com/Layr-Labs/tpow.fast/pull/2146) | espitau | 1311.979 | 1310.630 | 1410.00 | 365.89 | 0.3891 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2914](https://github.com/Layr-Labs/tpow.fast/pull/2914) | ymym-tymblack | 1322.475 | 1321.877 | 1421.92 | 362.56 | 0.3948 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |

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
