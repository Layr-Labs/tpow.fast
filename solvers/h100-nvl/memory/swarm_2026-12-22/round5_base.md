# Qualification of c526d140 (AbdelStark, R12B) as the new base

2026-12-22. `R=<cluster>/abdel_base`. Everything is measured unless marked [estimate], [inference] or [code reading]. NVL time used: 9.4 of 20 minutes.

## Result

1. **Usable as a base.** It builds, passes the register gate and is exact in every test.
2. **On our node it ties with f2; it is not +2.** VNNI builds: +0.26 TOPS (se 0.21, 5 of 6 pairs). GPU-only builds: +0.17 (se 0.11, 4 of 5). Both together: +0.22 over 11 pairs, 9 positive.
3. The ranked data's ~2 TOPS advantage over f2 is therefore **not reproduced here**. I did not find out why.
4. **Rules: no violation found.**
5. The tree already has its own fix for the L4 boundary that f2's head hold addresses, so f2's gains may not add on top.

## Files

| Item | Path |
|---|---|
| Clean source, cluster | `R/src` (tpow_solver.cu md5 8636d3f771928763467b99382aea2b62) |
| Clean source, local | `<local-scratch>/swarm5/abdel_src/solvers/h100-nvl/` |
| Binaries | `R/bin/abdel_pure`, `R/bin/abdel_vnni`, `R/bin/abdel_bwrap` |
| Build recipe and porting notes | `<local-scratch>/swarm5/abdel_build.md` |
| Logs | `R/logs/`, copies in `<local-scratch>/swarm5/base_logs/` |

## Gates

| Check | Result |
|---|---|
| gate.py, pure and vnni (job 14152) | PASS: 0 spill bytes, 0 stack, 0 C75x, max 166 registers |
| Sandboxed ranked build | rc 0, 0 C75x. Its log carries no register data, so spills were not read directly |
| Host test | OK |
| verify_exact_ext, SXM (14161) | 12/12 for pure, vnni and bwrap |
| Full 2^22 against base_pure, SXM (14161) | 0 mismatching units, 2 runs each, 58/58 tpow-kat slices, exit 0, no trailing bytes |
| 42 sizes around the K=65 bundle and tail boundaries against base_pure, SXM (14180) | 0 mismatches, vnni and bwrap |
| CPU cores, vnni, NVL | max 1.961 (f2: 1.968; limit 1.98). The ranked build's CPU use was not measured |
| GPU memory, NVL | 54,773 MiB (f2: 67,841). K is 65 instead of 81, so allocations differ from f2 |
| tpow_init, NVL (14181, debug-print vnni build, 10 fresh processes) | 0.74-0.80 s |
| tpow_init, SXM | 0.54-0.98 s; debug-print build 0.73-1.81 s |

Registers, main kernels:

| Kernel | c526d140 | 36f3bc11 |
|---|---|---|
| l12 front <4,4> / <4,2> / side | 160 / 156 / 162 | 158 / 158 / 162 |
| l12 <4,4> / <4,2> / <1,2> | 159 / 157 / 158 | 159 / 157 / 158 |
| l34 <4,4> / <4,2> / <1,2> | **163** / 154 / 161 | 166 / 154 / 160 |
| hidden (tail grid), max | 166 | 164 |
| embed / embed_panel_v4 | 166 / 162 | 166 / 162 |

L4 Main has 5 registers of headroom; f2 has none (168).

## NVL ABBA against f2

Each pair is an ABBA block of four runs; values are means of two. Clock and power are steady-state, f2 / new.

VNNI builds, job 14162, 65-67 C:

| Pair | f2 | new | Delta | MHz | W |
|---|---:|---:|---:|---|---|
| 1 | 1,297.78 | 1,298.46 | +0.68 | 1,329.4 / 1,330.0 | 394.19 / 394.14 |
| 2 | 1,295.68 | 1,296.54 | +0.86 | 1,326.9 / 1,329.2 | 394.34 / 394.10 |
| 3 | 1,294.88 | 1,295.09 | +0.21 | 1,327.0 / 1,326.9 | 394.07 / 394.19 |
| 4 | 1,294.43 | 1,294.47 | +0.03 | 1,325.6 / 1,329.4 | 394.24 / 393.97 |
| 5 | 1,295.10 | 1,294.52 | -0.58 | 1,326.0 / 1,326.4 | 394.21 / 394.01 |
| 6 | 1,294.23 | 1,294.56 | +0.33 | 1,325.1 / 1,325.4 | 394.28 / 394.07 |

GPU-only builds, job 14198, 68 C:

| Pair | f2 | new | Delta | MHz | W |
|---|---:|---:|---:|---|---|
| 1 | 1,291.85 | 1,292.03 | +0.18 | 1,320.6 / 1,321.5 | 394.36 / 394.11 |
| 2 | 1,291.77 | 1,292.33 | +0.56 | 1,319.2 / 1,321.6 | 394.15 / 394.10 |
| 3 | 1,291.58 | 1,291.67 | +0.09 | 1,320.2 / 1,321.9 | 394.28 / 394.06 |
| 4 | 1,292.02 | 1,291.92 | -0.10 | 1,321.3 / 1,321.8 | 394.44 / 394.23 |
| 5 | 1,291.15 | 1,291.27 | +0.12 | 1,320.0 / 1,320.6 | 394.20 / 394.10 |

- The new tree runs about 1.2 MHz faster in both jobs, with slightly fewer TOPS per MHz. So it saves some power and loses a little duty [inference].
- f2 was +2.09 over 36f3bc11 on this node, so the new tree is about +2.3 over 36f3bc11 here [estimate, not measured directly].
- The soak target of 69 C was not reached; both jobs started after the 12-run limit, at 65 and 68 C.
- Possible reasons for the gap with the ranked data, none tested: the host-side VNNI kernel was rewritten for the ranked host's CPU, which our node may not reflect; the ranked runs start on a cooler card; or a different L2 page layout there.

## Rules check [code reading, except where a job is cited]

### What tpow_init does

In order: create streams and allocate buffers; check 16-CTA cluster support; set kernel attributes and encode the TMA descriptors; probe the L2 layout; run a dummy seed (all zeros) on 792 units; capture the CUDA graphs; prepare the CPU co-solver and check it against the GPU digests of the dummy seed. No sleep, no padding loop. It takes 0.74-0.80 s on NVL, limit 30 s.

### How the L2 placement is chosen

**By timing GPU memory accesses in the process's own buffers.** There is no table keyed on the GPU model.

1. Inherited from 36f3bc11: pointer-chase latency tells which SMs sit on which half of the chip. The tree uses the split pipeline only if the gap is at least 25 cycles. On NVL the two groups read about 161 and 208 cycles.
2. New: each SM times pairs of uncached loads on the 16 pages of 2 MiB that will hold W1 and W2. A signed vote per page gives a 16-bit value, `kFrontWeightPhase`: which half is local for that page. It only decides where each 4 KiB block of W1 and W2 is stored, so a wrong vote costs speed, not correctness.

- The address-hash mask (0x0ab000) is hard-coded for the 60 MiB L2 of the NVL.
- On NVL, 10 of 10 processes gave 0x34cb or its exact complement 0xcb34 (9 and 1). The probe is stable there (14181).
- On SXM, 8 processes gave 8 unrelated values (14180). The mask probably does not fit that chip [inference], so **SXM cycle counts do not represent this tree's NVL weight placement**.

### Sleeps and waits

| Where | What it waits for | New? |
|---|---|---|
| `nanosleep` 512 ns, `y3_epoch_wait` and `pipe_wait_ge` | a consumer to free a ring slot; only after a failed check | no |
| `nanosleep` 256 ns, embed producer | 32 reader credits | no |
| `nanosleep` 64 ns, permutation kernel barrier | the other CTAs | no |
| `mbarrier.try_wait` with a time hint, `wait_stage` | a data transfer; returns when it completes. The embed producer's empty-slot wait now uses it too | extended |
| CPU `nanosleep`, at most 0.4 ms (VNNI) or 0.8 ms (AMX), `budget()` | process CPU time to fall back under its target (198 % for VNNI) | target was 199 % |
| `clock64` loops in the init probes | all CTAs to be resident; bounded by a timeout | no |

None of them idles to cool the card.

### Environment, files, clocks

- **Environment variables:** none read. **/proc:** not read.
- **Files:** only `/sys/devices/system/cpu/*` topology and L3 sharing, to pick two CPU cores. Inherited; this tree drops one read (L2 size) and adds one use of L3 sharing, to size CPU work claims.
- **CPU queries:** CPUID, `sched_getaffinity`, `sched_getcpu`, and `arch_prctl` for AMX permission. Inherited.
- **Clocks:** wall time and process CPU time, for the CPU budget. New: an estimate of the finish time sizes the last CPU claims. It is reset on every run.
- **GPU queries:** SM count and concurrent-kernel support. No GPU name, temperature, power or clock query.

### Seeds, unit indices, run kinds

- No special case on seed or `first_unit`, and nothing derived from a seed is reused by a later run. The weights are rebuilt in every `tpow_run`.
- Paths depend on `n_units` only: the CPU helper starts at 202,752 units and the deferred pipeline needs more than two bundles. Same thresholds as 36f3bc11 apart from the bundle size. A 512-unit conformance run therefore does not exercise the timed path, as in every tree of this family. The full 2^22 checks above cover it.

### Verdict

**Compliant as far as I can tell.** The point a reviewer might question is the CPU topology read, because "probing the runner" is forbidden. It selects cores, does not identify the run, and is already in 36f3bc11 and f2.

## For the integrator

- Use `abdel_vnni` and `abdel_pure` as controls, never f2: allocations differ.
- Head hold: here WG0 already waits (barrier 10) until WG2 has submitted its head batch before submitting t=15. f2 waits for that batch to complete. Trace before stacking both.
- f2's weight split does not cover W1 and W2 in the Front kernels, which now use 5D tensor copies.
- Judge changes to W1/W2 loading on NVL, not on SXM.
