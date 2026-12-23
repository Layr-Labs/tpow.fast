# Rules reading of ba36dfce, 38fa579a, 8e6fd6d6

**Verdict: no rule violation found in any of the three. Safe with caveats.** The caveats are a thin CPU margin (target 1.988 of 2.0) and no exactness run by us on these trees.

Method: code reading of the diffs against c526d140, plus a small throwaway host script for the index arithmetic (not kept). No build, no GPU. Unchanged c526d140 code was not re-read in full. "ba36" lines are the same in all three trees for every file except tpow_solver.cu.

## Findings

| # | Where | What the code does | Rule | Verdict |
|---|---|---|---|---|
| 1 | amx.cpp:2360, 2370, 2378; amx_policy.h:60, 92 | Reads `/sys/devices/system/cpu/*` core, package, L3 and sibling ids, and `sched_getcpu`. Picks two worker cores away from the main thread | probing the runner | OK, hardware topology; inherited |
| 2 | amx.cpp:2389, 2401-2419, 2617 | **New vs c526d140.** L2 size from `/sys`, else CPUID (vendor AMD picks the leaf). 1,536 KB or more gives stripe 24, else 12 | probing the runner | OK, cache tiling only. Tuned for Zen 4 but does not identify a machine. A strict reviewer could ask |
| 3 | amx.cpp:2572-2600, 2357, 2429-2443, 2605 | CPUID feature bits, `xgetbv`, `arch_prctl` for AMX, affinity, APIC id. Chooses AMX, VNNI or no CPU help | probing | OK |
| 4 | whole tree (grep) | No `getenv`, no `/proc`, no hostname, no GPU name, temperature, power or clock query, no fork/system/popen/exit | probing, process policy | OK |
| 5 | amx.cpp:383, 386, 2460 | `rdtsc` and `perf_event_open` exist only for the `TPOW_AMX_BENCH` build, which is not defined | probing | OK, compiled out |
| 6 | amx.cpp:452, 2515-2516, 2690-2697, 2303-2314 | Wall clock and process CPU clock: drive the governor, and an end-of-run estimate that shrinks the last CPU claims (90, 45, 15, 3, 1 units) | probing, exactness | OK. Changes who computes a unit, not its value |
| 7 | amx.h:55, 58; amx.cpp:457-470; amx_policy.h:26-41 | CPU governor: target 1.988 cores, gives up at 1.997. See next section | CPU <= 2.0 | OK, **thin margin** |
| 8 | amx.cpp:2298, 2729-2734 | `capacity == 37` selects a claim pattern covering three CPU kernels. Also needs `unlimited`, which `begin()` never sets | special-casing a size | OK, only the init self-test |
| 9 | tpow_solver.cu:6578-6579, 6862 (38fa: 6555, 6839; 8e6f: 6642, 6926) | **New.** `kPreGrids = 330 % K`. 330 is the full-grid count of 2^22 units. It only picks a pre-captured graph when a bundle has exactly 5 grids; other sizes launch the same kernels directly | keyed on n_units | OK, tuned to the ranked size but exact at every size. Flagged because the constant comes from 2^22 |
| 10 | tpow_solver.cu:7779, 7851 | CPU help from 202,752 units; deferred pipeline above two bundles plus 16,384 | keyed on n_units | OK, inherited. The 512-unit conformance run therefore does not cover the timed path |
| 11 | tpow_solver.cu:7349-7752 | `tpow_init`: allocation, L2 probes, dummy-seed bundle, graph capture, CPU self-test. No sleep, no padding loop | init must not idle | OK. Duration not measured here (c526d140: 0.74-0.80 s) |
| 12 | tpow_solver.cu:7294-7320, 7223, 6893-6964 | GPU latency probes choose where W1-W4 blocks sit in L2. **New:** a second probe for W3/W4. Waits are bounded by a timeout (20-50 M cycles, or 20 ms) | probing | OK. Placement of our own buffers; a wrong vote costs speed, not correctness |
| 13 | tpow_solver.cu:7728; amx.cpp:2729 | The CPU self-test runs after the last GPU work of init, so the card idles meanwhile. It decides `use_host`; pacing is off (`unlimited`, amx.cpp:461) | init must not idle | OK, needed for setup |
| 14 | tpow_solver.cu:521, 544; embed_panel_v4.cuh:425; parc4_perm.cuh:962 | GPU `nanosleep` of 64-512 ns, only after a failed ring or barrier check | idling | OK, inherited |
| 15 | tpow_solver.cu:5662, 7760-7764, 8001-8016 | **New.** Partial-sum array cleared only as far as the next bundle needs; the dirty length carries to the next call, which clears it first | caching across seeds | OK. Carries a length to clear, no results |
| 16 | tpow_solver.cu:7754-7757; amx.cpp:866-877, 297-306 | `first_unit + n` checked against 2^59; unit and PRG counters are 64-bit with the high word used on the CPU path | 64-bit units | OK |
| 17 | parc4_perm.cuh:311, 425, 1920, 2711, 2757, 2921 | Permutation search, see below | cache across seeds, exactness | OK |
| 18 | all trees | 10 regular text files each, 764-772 KB, no symlinks, no binaries | file rules | OK. **`memory/` is not in these copies**, so it was not checked; their note gives 3,543,415 B for the whole directory |

Nothing reads seed bytes to make a decision, and nothing depends on trial number, conformance or audit.

## CPU budget

- **Measurement.** `CLOCK_PROCESS_CPUTIME_ID` over `CLOCK_MONOTONIC`, both taken in `reset()` at the start of the run. It covers both workers, the main thread and CUDA threads. The harness compares the larger of `/proc` and cgroup CPU time with the same window (`src/harness/worker.rs:526-596`).
- **Control.** Before each claim and every second weight stripe (amx.cpp:1969, 2060, 2152), a worker sleeps in steps of up to 30 us until (used + 0.2 ms) / 1.988 is below elapsed. After 500 ms, reaching 1.997 stops CPU help for that trial.
- **Change from c526d140.** Target 1.98 to 1.988, stop 2.00 to 1.997, reserve 1.5 ms to 0.2 ms, sleep step 400 us to 30 us.

| Way to overshoot | Size | Ranked trial (about 6.95 s) |
|---|---|---|
| Margin at 1.988 | 83 CPU-ms | |
| Work between two checks | about 10 ms per worker [estimate: 2.26 G multiply-adds at 64 per cycle, 3.7 GHz] | Overshoot is only the main thread's use in that slice; at most about 10 ms |
| Weight packing at start has no budget check (amx.cpp:1079) | both workers flat out | Paid back: the first claim waits until the average is under target |
| Final digests | workers joined first (tpow_solver.cu:7988), main thread blocks on events | Lowers the average |
| CPU used before `begin()` on the ranked path (7932) | seed setup only | Negligible |
| `/proc` tick rounding (100 Hz) | up to about 20 ms | about 0.003 cores |

Expected worst case about 1.99 [estimate]; ranked runs show 1.984. The realistic risk is a long busy stretch of the main thread or driver: more than about 80 CPU-ms unseen by the governor would fail the trial. For trials just above 202,752 units (about 0.35 s) the margin is only 4 CPU-ms, so 2.0 could be exceeded there. That size is not ranked.

## parc4_perm.cuh

- **It is not a data table.** It is GPU code, in both versions, that searches for a channel order that lowers switching power. It holds no precomputed permutation.
- **It depends on the seed, as before.** It reads distances computed from the current weights inside `tpow_run`, and is rerun for every seed.
- **Changes.** The persistent kernel goes to a simpler candidate search (8 neighbours, 11 rounds). New: an open-path mode, `column_rows`, `joint_exchange` and `kpath_w1_chain_scatter_kernel`.
- **Exactness.** Any true permutation gives the same digests; a non-permutation would corrupt them. By reading, the greedy tail fills each unused channel once and the exchange swaps only mutual picks. The script confirmed that the scatter layout is a bijection and that each exchange pass visits every slot once. There is no runtime check of the permutation, only the audits.

## Differences between the three

All nine other files are byte-identical.

**ba36dfce.** The base. A short last grid runs as separate layer launches.

**38fa579a.** Short last grids go through the main pipeline in visits of 48 units (tpow_solver.cu:470, 6196, 6204, 6323-6328, 6406-6409).
- `T = ceil(units / 48)`, `P = floor(516 T / 17160)`, regular visits `T - P`, side visits `32 P`.
- Script over all 823,680 bundle sizes: rows add up to 4T whenever P > 0, the online extent covers the units and never exceeds the buffer, no 32-bit overflow (largest side offset 1.62e9 bytes, largest line index 4.1e8).
- Bundles below 1,585 units keep the old path, so **the 512-unit conformance run never touches the new one**. Audits hit only a few units of it per run.
- These are indices inside a bundle. The 64-bit `first_unit` path is unchanged.

**8e6fd6d6.** Side pairs share weights across two rows instead of activations across two columns (tpow_solver.cu:164, 2247, 2267, 2328, 2869, 3692).
- Script: every side row and column is covered exactly once for 1 to 65 grids, and the repeated column at each turn matches, which the cached bias relies on.
- Credit counts per ring slot are unchanged by reading (6 publish, 2 return). Largest side row is still 2,063, so offsets stay below 2^32.
- Needs CUDA 13 (static assert at 400-401): an older toolkit fails to build instead of falling back.

## Before building on any of them

1. Compare all 2^22 digests with a trusted build, with `first_unit` near 2^40. For 38fa579a, add sizes around 1,584/1,585 units and around grid and bundle edges.
2. Measure CPU cores on the ranked-type host. If it exceeds 1.99, lower `TPOW_VNNI_TARGET_MILLI`.
3. Measure `tpow_init` time and check the full source directory, `memory/` included, for file types and size.
