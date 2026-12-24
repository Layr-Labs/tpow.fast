# Review of final5 (c526d140 + L1||L2 atomics move)

2026-12-22. Read-only check from raw logs and source. Verdict: **real gain, small**. No rule violation found.

## Timing (job 14385, recomputed from the log)
- final - c526d140: +0.41 +0.63 +1.25 +0.35 +0.73 +0.94 +1.30 +0.57 +0.67 +0.11. Mean **+0.695**, se 0.120, 10/10.
- final - f2: +1.62 +1.05 +1.37 +0.56 +1.07 +1.31 +2.12 +0.54 +0.87 +1.28. Mean **+1.179**, se 0.152, 10/10.
- f2 - c526d140: mean -0.484, se 0.137, f2 ahead in 1/10.
- One job, one card, 7 soak runs left out, 67-68 C, every round palindromic, one output hash per round across all three trees.
- Earlier jobs for the same binary: +0.649 (6 pairs, 14244), +0.348 (5, 14265), +0.137 (3, 14331). All 24: +0.54. Fair range +0.5 to +0.7.
- Harness 14386: symmetric order A F f2 f2 F A; means of medians 1306.88 / 1305.70 / 1304.31, so +1.2 and +2.6. Two runs per build, weak alone, same sign.

## Exactness
- The timed vnni, pure and bwrap binaries have the same md5 as port_duty f101 (a393fa19, 825fd685, 5159d14e). Job 14238 ran those: verify_exact_ext 12/12, full 2^22 with 0 mismatches twice per build, 58/58 tpow-kat slices.
- That log keeps only the last 4 lines per build of verify_exact_ext, so the 2^40 case is covered by the "ALL PASS (12 cases)" line, not shown.
- NVL: hashes equal to c526d140 and f2 in all 10 rounds; harness audits 0 failures in 7 runs.
- **Open:** the 42 bundle-boundary sizes were not run on this tree (job 14387 still pending at 10:56 UTC).

## Builds and limits
- f101 and rebuild logs, vnni and pure: max 166 registers, 0 spills, 0 stack, 0 C75x.
- The two sandboxed build logs are cut at 64 KiB, so "0 C75x" there proves nothing alone. The disassembly of final_bwrap, final_vnni and both rebuilds is identical (md5 9c2fae9d), which closes this.
- CPU max: 1.961 final, 1.968 f2 (vnni); 1.598 final (ranked build). Init max 0.572 s for the final build in the harness; 0.74-0.80 s for a debug build of c526d140.

## Source
- final_src: 10 regular source/header files, md5 equal to the remote source. final.patch reproduces it from c526d140. Only tpow_solver.cu differs.
- The change: warp 1 of WG0 (not the leader warp) returns the input credits; warp 1 (not warp 8) publishes Y1. Same counts, addresses and barrier. No allocation, host-code, environment or runner read.
- Side effect: the leader lane no longer waits for the t=15 transfer itself. The other 31 lanes of its warp do, and the warp issues its multiply together, so data is not read early. I found no new deadlock path (reasoning, plus the runs above).

## Rules (whole tree)
| Finding | Class |
|---|---|
| L2 placement: pointer-chase latency per SM finds the two chip halves; timed load pairs on 16 pages of its own weight buffer give a 16-bit vote (NVL: 0x34cb or its complement). It only decides where weight blocks are stored, and writer and reader use the same value. The hash mask 0x0ab000 is hard-coded for NVL. | hardware calibration; docs/HARNESS.md line 44 allows autotuning in tpow_init |
| Zero dummy seed on 792 units, graph capture, CPU check on that seed | warm-up, allowed |
| No sleep or padding in tpow_init. Probe kernels spin at most 50M cycles waiting for each other. CPU threads are joined before tpow_run returns, and every trial is a fresh process, so nothing runs between trials. | allowed |
| nanosleep in kernels (64/256/512 ns) and CPU worker (up to 0.4/0.8 ms) | waits for data, or keeps CPU under budget |
| Wall and process-CPU clocks set CPU helper pace (target 198 % vnni, 177 % AMX) and last claim sizes | budget control, allowed; margin to 2.0 is thin on vnni |
| Reads /sys/devices/system/cpu topology and L3, CPUID, affinity, current CPU, to pick two cores | hardware discovery. The harness deliberately binds /sys read-only (docs/HARNESS.md line 108). The one item an organiser might question; also in our HEAD tree |
| CPU helper only from 202,752 units; deferred pipeline only above two bundles | general size thresholds, not run detection. The 512-unit conformance run does not cover the timed path; the audits do |
| CPU computes a suffix of the units on a GPU-only track | inside the stated 2.0-core budget; inherited |
| Seeds, first_unit | no branch except the range check; weights and permutation rebuilt every run; no reuse across seeds |
| getenv, /proc, host name, NVML, GPU name/temperature/power | none |

## Not established
- The ranked score. c526d140 reads 1305-1306 here against about 1303 ranked (their figure), so the harness medians do not show that the bar is cleared.
- The ranked build was not timed soaked; the soaked figures are for vnni builds.
