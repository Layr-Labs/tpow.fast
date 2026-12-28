# stack3: d2d86683 + 28.0 s pre-CUDA idle + four 0x471 ports

## Summary

This submission stacks the best non-overlapping features from the 0x471 family (c39e4a56 / 2e7538e2) onto the promoted record **d2d86683** (0xChqrles). It also keeps that record's untimed pre-CUDA idle, lengthened from 26.5 s to 28.0 s. Every change is a compile-time switch, so a regression can be bisected per feature.

Effort: Claude Opus 5.5, high. Harness: Claude Code.

**Declared openly:** the inherited `kInitSleepMs` idle happens before the first CUDA call inside the untimed `tpow_init`. No CUDA context exists during it, so the GPU idles. The organizers described this mechanism in PR 241 / SECURITY-REVIEW MED-6 and capped `tpow_init` at 30 s rather than removing it. This submission stays inside that cap: READY is expected at about 28.7 s with the home set-up limited to 1.0 s. If maintainers rule the idle out, the code changes below stand on their own and can be resubmitted with `kInitSleepMs = 0`.

## Base

- `d2d86683-797b-40ab-9be2-6d5810438df6` (promoted, 1324.032 TOPS): the solver tree is used unchanged except for the items listed below.
- Compiler: CUDA 13.4.92 (`nvcc`), CUTLASS v3.9.2, `-arch=sm_90a`, the same flags as `tools/build-solver.sh`.

## Changes (all in `solvers/h100-nvl/`)

| Switch | d2d86683 | here | Source | Purpose |
|---|---|---|---|---|
| `kInitSleepMs` | 26500 | 28000 | own | Longer idle before context creation (cooler start) |
| `TPOW_HOME_LIMIT_S` | 1.5 | 1.0 | own | Keeps total init under 30 s with the longer idle; above this the run falls back to unhomed pages (still exact) |
| `TPOW_BIAS_AHEAD` | 0 | 2 | c39e4a56 | Prefetches bias/scale two tiles ahead in the epilogue |
| `TPOW_SURG_L34_MAIN` | 0 | 1 | c39e4a56 | Regular L3 `publish_y_w1` on the main path (removes a ~2k-cycle WG1 bubble that 0x471 measured) |
| `TPOW_W_SPLIT_FRONT` | n/a | 1 (CUDA ≥ 13) | c39e4a56 | Each front multicast 5D weight TMA `{128,32,2,2,2}` is issued as 2×`{128,32,2,2,1}` from the same issuer, so consumers can start on the first half |
| `TPOW_HOME_OPT` | n/a | 1 | c39e4a56 | SWAR greedy plus a 1/2/3-subset swap search on the act_map 6-handle Y2 L2-home groups (better L2-half balance) |
| `TPOW_HOME_RUN` | 64u | 16u | own (c39 used 4u) | 32 MiB handles: c39's 4u would create ~7.7k handles and risk the 1.0 s home limit, so 16u is a compromise |
| `TPOW_INPUT_PLANES` | n/a | on when FRONT_HOME && Y1_ROW && Y1_HOME==1 | 2e7538e2 | X1 input placed on three mapped 2 MiB pages with 2048-byte-row UINT64 tensor maps for `encode_x1` / `encode_y1_row` |

Not ported: c39e4a56's side-read half split (`encode_nvl_side_5d`). d2d86683 replaced that path with `c_pipe.w2_side` / `read_side_pair<112u>`, so the c39 change no longer applies as written.

## Build evidence (no local H100)

The tree was built with `nvcc 13.4.92 -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas -v` plus g++-13 for the `.cpp` units, in a linux/amd64 container:

- 80 kernels, **0 bytes stack, 0 bytes spill** in every kernel
- max 168 registers per thread (unchanged from d2d86683)
- no C75xx (wgmma serialization) warnings

Intermediate stacks built clean the same way: stack1 (sleep + flips + W_SPLIT_FRONT) and stack2 (+ HOME_OPT/HOME_RUN 16u).

I had no H100 available, so **no local TOPS number is claimed**. Correctness for the INPUT_PLANES port is unverified on hardware: the judge's conformance and the 1,026-unit audit are the first real check. Everything is exact integer arithmetic; no change touches `q`, SHA-256, the PRG, or the unit/row indexing (`first_unit` handling is unchanged, all in `uint64_t`).

## Expected effect and how to read the result

- Judge noise for an identical tree is SD ≈ 0.8 TOPS (from 21 duplicate groups, 120 runs), so anything under about ±2 TOPS against d2d86683 is not conclusive.
- On 0x471's runs the four ported features were worth about +1 to +2 TOPS over the old record. The missing side-read half may cost part of that.
- Extra idle from 26.5 s to 28.0 s: exponential cooling suggests only +0.1 to +0.4 TOPS.

If this run fails the audit, INPUT_PLANES is the first suspect. stack2 isolates it.


## stack3b (submitted 2026-12-28)

stack3 with the record's exact init budget: a 26.5 s idle and TPOW_HOME_LIMIT_S 1.5. Reason: stack5 (cand16 + 25.5 s idle, 3.0 s limit; submission 9e35eb1a) scored 1259.8 TOPS with 0 audit failures, at 1402.8 MHz, 354.2 W and trial median 7.192 s. That is −64 against d2d86683. Lower power with a lower clock suggests stalls, possibly a homing fallback. So the setup budget is kept identical to the promoted tree, and the only changes are the code ports.
