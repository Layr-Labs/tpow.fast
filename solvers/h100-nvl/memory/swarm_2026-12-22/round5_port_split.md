# port_split: the weight-copy split on c526d140

2026-12-22. Remote `W=<cluster>/port_split`. Everything is measured unless marked [estimate] or [inference].
NVL = h100-nvl-vm-1, soaked, ABBA against the unmodified c526d140 that I built with the same flags.

## Result

- **The +1.0 TOPS does not carry over. About +0.35 TOPS does, and only from the L1||L2 part.**
- The final patch splits only the 5D tensor copies of W1/W2 in the live L1||L2 kernels. Two 8-pair vnni runs gave +0.30 (8/8 pairs) and +0.39 (7/8): **+0.35 over 16 pairs, standard error 0.06**.
- The full port, with L3/L4 split as well, gave +0.01 over 6 pairs. The L3/L4 part alone gave -0.14 over 3 pairs. It is left out.
- The lever still works on the old base today: on 36f3bc11 the original split gave +0.99 (4/4 pairs). So the new base lost the gain, not the node or the method.
- +0.35 TOPS is 0.03 %. The patch is safe to stack, and not worth a submission alone.

## How the split maps to the new base

| Loads | In c526d140 | Port |
|---|---|---|
| W1/W2, live L1\|\|L2 (all three Front kernels) | one 5D tensor copy, box {128,32,2,2,2} = 32 KiB | box {128,32,2,2,1}, two copies at `v` and `v + 1`, destinations 0 and +16 KiB |
| W3/W4, and W1/W2 of the prefilled L1\|\|L2 kernels | raw 32 KiB bulk copy | direct, two 16 KiB copies. Works, no gain, not in the final patch |
| W4 at t=15 in the routed L4 kernel (`post_h4_hi`) | already 16 KiB per issuer | nothing to do |

- The outermost box dimension is also the slowest one in shared memory, so the two halves are adjacent. The barrier still expects 32 KiB and receives 2 x 16 KiB. Issuers, masks, L2 hints and L2 placement are unchanged.
- One descriptor of the same size is used. No allocation or kernel parameter changes.
- Machine code check (full port against base): tensor copies in L12 <4,4,front> go from 22 to 44 and in <4,2,front> from 7 to 14.

## NVL ABBA

| Variant | Build | Job | Pair deltas, TOPS | Mean | Clock MHz | Power W |
|---|---|---|---|---:|---:|---:|
| full port (`all`) | vnni | 14178 | +0.05 -0.16 -0.04 -0.03 +0.13 +0.13 | +0.01 | +0.36 | +0.04 |
| L3/L4 and prefilled L12 only (`l34`) | pure | 14179 | -0.04 +0.02 -0.41 | -0.14 | -0.02 | -0.13 |
| live L1\|\|L2 only (`fr`), screen | pure | 14179 | +0.34 +0.25 +0.85 | +0.48 | +0.09 | +0.04 |
| `fr`, confirmation | vnni | 14250 | +0.31 +0.21 +0.49 +0.37 +0.32 +0.21 +0.44 +0.06 | **+0.30** | -0.38 | +0.11 |
| **`final`** (the patch) | vnni | 14281 | +0.36 +0.63 +0.71 +0.17 +0.47 +0.70 -0.12 +0.17 | **+0.39** | -0.42 | -0.03 |
| control: original split on 36f3bc11 | vnni | 14245 | +1.10 +1.25 +0.97 +0.65 | +0.99 | -0.97 | +0.01 |

- The two `pure` rows have only 3 pairs each: use them as screens, not claims. The `fr` screen is excluded from the +0.35 because it was used to choose the variant.
- `final` and `fr` differ by the order of 29 instructions out of about 90,000 lines, so I re-verified and re-timed `final`.
- Median TOPS in job 14281: 1,293.94 base, 1,294.21 final. CPU 1.960 cores for final, 1.961 for base (limit 1.98).

## Gates

| Check | Result |
|---|---|
| CUDA 13.4.92 build, `gate.py` | `final_vnni`, `final_pure` PASS: 0 spills, 0 stack, 0 C75x, max 166 registers (same as base) |
| L12 <4,4,front> / L34 <4,4> registers | 160 / 163, same as base |
| Ranked sandbox build, host test | rc 0, 0 C75x; host test OK |
| Exactness, SXM job 14278 | vnni, pure and bwrap: 12/12 `verify_exact_ext`; full 2^22, 2 runs each, 0 mismatches against `base_anatomy/bin/base_pure`; 58/58 tpow-kat slices |
| Paired-L2 path active on SXM | yes (`pipe=1`, debug build of the full port), so the 5D copies were exercised |

`final_bwrap` was not timed on NVL.

## SXM cycle counts (jobs 14218, 14233)

- No variant moves cycles per tile beyond scatter (about 50 cycles): L1||L2 stays at 49,690-49,800 and L3||L4 at 50,050-50,160.
- The same is true on 36f3bc11, where the split does gain on NVL. **SXM cycle counts therefore cannot screen this lever**, and I cannot explain the mechanism.
- L3||L4 on SXM is ~50,090 cycles in c526d140 against ~50,275 in 36f3bc11. A possible reason for the lost gain is that its new t14/t15 seam already removed the stalls the L3/L4 split was hiding [inference, not tested].

## Tried and dropped

- Full port: +0.01, 6 pairs.
- L3/L4 (and prefilled L12) split only: -0.14, 3 pairs.
- L3/L4 main clusters only, or side pairs only: no cycle change on SXM, not timed on NVL.
- Raw copies in four parts: fails the gate (104 spill bytes, 40 bytes of stack).

## Files

- Patch: `<local-scratch>/swarm5/port_split.patch` (one file; applies cleanly to c526d140; `-DTPOW_W_SPLIT_FRONT=1` restores the old transfers).
- Full port with switches: `<local-scratch>/swarm5/port_split_work/full_switchable.patch`.
- Cluster: `W/src/final` (candidate), `W/src/cand` (full port), `W/src/base`; binaries `W/bin/{final,base,all,l34,fr}_{vnni,pure}`, `W/bin/final_bwrap`.
- Logs: `W/logs/{abba,exact,cyc,sxab,build,fin}_<job>.log`; copies in `<local-scratch>/swarm5/port_split_work/logs/`.
- NVL time used: 21.5 of 25 minutes.
