# Review of the final4 claim (tree f2, tpow_solver.cu md5 6269dbf6...)

**Verdict: real gain. Trustworthy, with caveats.** Final minus base +2.09 TOPS, final minus frontier +4.59 (+4.08 without each job's first round).
Read-only review: raw logs, sources and binaries. No jobs submitted, nothing re-run on a GPU.

## 1. ABBA, recomputed from the raw run lines

| Final minus | Job | Pairs (TOPS) |
|---|---|---|
| base | 13664 | 2.83 1.63 2.64 1.08 1.64 |
| base | 13690 | 1.33 3.19 2.74 2.06 |
| base | 13727 | 1.55 1.20 2.75 2.53 |
| frontier | 13690 | 6.15 4.28 4.32 4.11 |
| frontier | 13727 | 6.14 3.77 4.06 3.92 |

- Base: n=13, mean +2.090, se 0.199, 13/13 positive. Frontier: n=8, mean +4.594, se 0.344, 8/8. Without round 1 of each job: n=6, +4.077, se 0.085.
- Every round is a palindrome inside one job. Output hashes match across all builds, frontier included, in every round. Counted rounds ran at 65-68 C.
- Job 13727 ran after f2 was selected, so its +2.01 is free of selection bias.
- f2_vnni and final_vnni are the same file (md5 b31cc880).
- Controls: base_vnni is the base_anatomy build; its source md5 equals refs/harvest/36f3bc11. The frontier control's source directory md5 equals git 6691c1d.

## 2. Exactness: verified

- Job 13663 tested f2_{vnni,pure,bwrap}. Their md5s equal final_{vnni,pure,bwrap}.
- Each build: verify_exact_ext 12/12, and two full 2^22 runs with 0 mismatching units and 0/58 bad tpow-kat slices.
- f2_bwrap (sha256 227b7591...) is the sandboxed ranked build. run.json records that same hash for all three final harness runs.

## 3. Build and limits: pass

- Pure and vnni logs: max 168 registers, 0 spill bytes, 0 stack, 0 C75x.
- The sandboxed build log is cut at 64 KiB, so its "0 C75x" is not proof by itself. I decoded the GPU images: all 57 kernels in final_bwrap are byte-identical to final_vnni, and its own metadata gives max 168 registers and zero stack. The integrator's claim holds.
- CPU max: 1.968 in ABBA, 1.499 for the final tree in the harness. Init 0.59 s max in the harness, 3.81 s worst case on SXM.

## 4. Source: clean

- Local, remote src/final and src/f2 match. Ten regular files. Only tpow_solver.cu differs from the base. final.patch applies with -p3 and reproduces it.
- Environment, /proc, sleep and allocation lines are unchanged. No seed, unit-index or audit special case. No change to tpow_init.
- Weight copies split in two: same bytes, contiguous, same mbarrier totals.
- Head hold: one barrier-5 arrive (WG2) and one sync (WG0) per visit. wait<4> and wait<2> match the four half batches. L3 also uses barrier 5 (count 384), but a CTA runs either L3 or L4, never both.
- Credits and Y1 publish on warp 1: same number of atomics, same waits before each release, one elected thread per warp.
- Latent only: with TPOW_L34_ADVANCE_SS=0 or a swizzle other than 32, the head hold would skip the t=15 commits and the matching sync. Shipped defaults are not affected.

## 5. Harness: 0 audit mismatches in all nine runs

- Cooled medians: final 1302.50, 1303.54, 1304.39; base 1301.87, 1302.36; frontier 1297.29, 1298.33.
- Final minus base +1.4, final minus frontier +5.7. Few runs, not interleaved.

## Caveats

- In the harness, the ranked build's gain over the base is smaller (+1.4) than in ABBA (+2.1). ABBA used vnni builds; the GPU code is the same but the CPU path differs.
- f2 is not shown to beat stack2: +0.27 pooled over 8 pairs, and the replicate was -0.20.
- The "rule fixed before job 13690" cannot be checked from the logs.
- 13705 run 0 was excluded after the fact (disclosed). Including both hot base runs would inflate the gain, so the exclusion is conservative.
- No final harness median reached 1,305.888. This review does not support a promotion claim, and the integrator makes none.
- L4 Main is exactly at the 168-register limit.
