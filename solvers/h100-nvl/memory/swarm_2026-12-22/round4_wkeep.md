# wkeep: retain more weight planes in shared memory (fewer weight bytes landed per multiply)

**Verdict: loss. No candidate to land.** Three slot layouts were built and all are slower than base. The ceiling
of the whole idea also looks too low for the +3 target: +2.19 TOPS (3 NVL pairs) if it cost nothing.

No exact variant was timed on the NVL card. The exact variants were compared on SXM only (cycles per tile, and TOPS
at that card's ~700 W). The only NVL job was the non-exact ceiling ablation.

## Budget and idea
- Tile = 192 rows x 256 cols x K 4096. Panel = X 24 KiB + W 32 KiB. A stage is 2 panels, a tile is 16 stages, two stages
  are resident (224 KiB). kSmem is 231,520 of 232,448 B, so there is no room for an extra plane.
- The K snake already reuses all four resident W panels across the tile boundary (t=0,1 reuse the W of t=14,15).
- Only X space can make room. "Turn mode": in stages 12..15 and 0..3 each warpgroup streams its own 8 KiB X panels
  through private slots placed in stage B's X area. Stage A's X area (48 KiB) then keeps planes of the stage-12 weights
  until t=2 of the next tile.
- P slots per warpgroup leave this many retained 8 KiB planes: P=2: 6, P=3: 3, P=4: 0 (control).
- Global allocations and the activation layout are unchanged. Built for the 4x4 Main kernel of L1/L2 only.

## Ceiling (NON-EXACT ablation)
`abl6`: Main 4x4, all four layers; t=2 of revisited tiles lands 16 KiB of W instead of 64 KiB. No slot overhead.
NVL job 13383, log `R/logs/nvl_13383.log`: pairs +3.08, +1.00, +2.48; **mean +2.19 TOPS** (base ~1288.5, clock +1.4 to
+3.0 MHz, power within 0.2 W). Three pairs only, below the 4-pair rule, so this is a sizing number and not a claim.

By proportion [estimate]: 6 planes in L2 alone is worth ~0.55 TOPS, 3 planes in L2 alone ~0.27.

## Exact variants (SXM; one run each unless noted)
Base in the same series: L12 49,630-49,641 cycles per tile, 1,690-1,694 TOPS. L34 was unchanged throughout (~50,230).
All rows passed gate.py unless noted. "ok" = same digest hash as base over 2^22 units, one seed.

| Variant | P | Layers | L12 cyc/tile | TOPS | Digest | Job |
|---|---|---|---|---|---|---|
| t12 first version (2 runs) | 2 | L1+L2 | 53,029-53,042 | 1,651 | ok | 13391 |
| g2 half-panel units (gate FAIL, 44 B spill) | 2 | L1+L2 | 53,874 | 1,645 | ok | 13411 |
| g2L2 half-panel units (gate FAIL, 12 B spill) | 2 | L2 | 53,953 | 1,639 | ok | 13411 |
| g1L2 | 2 | L2 | 51,940 | 1,664 | ok | 13411 |
| g1L1 | 2 | L1 | 52,778 | 1,658 | ok | 13411 |
| g1s1 later WG1 release | 2 | L1+L2 | 53,384 | 1,647 | ok | 13411 |
| h1 W issued by leading warpgroup | 2 | L1+L2 | 53,207 | 1,649 | ok | 13458 |
| h1L2 same | 2 | L2 | 51,895 | 1,662 | ok | 13458 |
| p13 / p12 earlier input poll | 2 | L1+L2 | 54,331 / 56,758 | 1,641 / 1,617 | ok | 13471 |
| q2 / q3 / q4 rewritten with P slots | 2/3/4 | L1+L2 | 54,297 / 54,308 / 54,399 | 1,642 / 1,640 / 1,638 | ok | 13511 |
| q3s1 later WG1 release | 3 | L1+L2 | 54,361 | 1,640 | ok | 13511 |
| q3L2 / q4L2 | 3/4 | L2 | 51,949 / 51,916 | 1,661 / 1,666 | ok | 13526 |
| r2L2 / r3L2 trailing groups release X and stage earlier | 2/3 | L2 | 51,383 / 51,000 | 1,672 / 1,675 | ok | 13552, 13554 |
| u0 / u1 / u10 / u11 empty-wait fix and stagger choices | 3 | L2 | 50,946 / 50,969 / 51,064 / 51,036 | 1,677 / 1,676 / 1,672 / 1,673 | ok | 13586 |
| u4 | 4 | L2 | 51,208 | 1,668 | ok | 13586 |
| uu | 3 | L1+L2 | 54,014 | 1,641 | ok | 13586 |
| w2 / w3 slot credit split from load issue | 2/3 | L2 | 51,033 / 50,245 | 1,670 / 1,685 | ok | 13603 |
| **w31 = final** (4 s0 runs) | 3 | L2 | 49,958-49,977 | 1,680-1,688 | ok | 13603, 13622, 13625 |
| w31L1 | 3 | L1 | 53,680 | 1,650 | ok | 13623 |
| w4 / w41 | 4 | L2 | 50,295 / 50,299 | 1,679 / 1,684 | **WRONG** | 13603, 13622 |

Diagnostics that skip the input polls are non-exact by construction: p99 52,620 cycles (13471), q4n 53,260 and
q4L2n 51,915 (13526). Removing the polls therefore did not remove the loss.

### Runs that failed
- `r4L2` (13548) and `s1` (13571) stopped without output: end of stream, job elapsed ~60 s. After I removed a skipped
  empty-wait (`turn5.py`), the next builds ran.
- `w3b` (13603) and `w31b` (13615), P=3 on L1+L2 with the final code, also gave no output. **Not diagnosed.**
- P=4 with the split credit gives wrong digests. **Not diagnosed.** One guess is that X loads are issued before the
  next input is ready. P=3 uses the same mechanism, so it may hide the same fault even though its digests match.
- 13499 was launched before its binaries existed; it is not a result.

## Same-job comparison of the final tree (SXM job 13625)
| Build | base | final | delta |
|---|---|---|---|
| s0 (order final, base, base, final) | 1,691.5 / 1,690.4 | 1,687.9 / 1,680.1 | -7.0 TOPS |
| pure (order base, final, final, base) | 1,691.3 / 1,689.5 | 1,682.8 / 1,681.6 | **-8.2 TOPS** |
| L12 cycles per tile (s0) | 49,641 / 49,630 | 49,970 / 49,958 | +329 (+0.66 %) |

Two pairs, one per build type.

## Why it loses
- The P=4 control retains nothing and costs about as much as P=2 and P=3 (q4 against q2, q3; u4 against u0). The cost
  comes from streaming X per warpgroup, not from the retained planes.
- Instrumented timelines (`m1`..`m6`; these builds are themselves slower) show stages 4..10 on the normal cadence. Time goes at
  the tile boundary: warpgroups bunch up at t=14/15, the leader cannot run ahead because it has few X slots, and the
  tensor core waits while the epilogue drains.
- Splitting the slot credit from the load issue recovered the most (u0 50,946 to w3 50,245; w31 49,960), because a
  warpgroup had been waiting for its three cluster peers before submitting its next panel.
- L1 stays about 3,000-4,000 cycles slower in every form. I did not find out why.
- For w31 the remaining +330 cycles buy a saving worth ~0.27 TOPS [estimate]. Even at zero cycles it is under the
  +1 drop line.

## Dropped without building
- Side/sup kernel snake order and side 2x1 tiles: ~0.03 and ~0.3 TOPS [estimates].
- Turn mode in L3/L4: L4 leaves at most 5 planes; the ceiling above already includes these layers.
- Finer X layout (64 channels): needs an activation-layout change in the epilogues.

## State of the final tree
- `R/src/final` (md5 of tpow_solver.cu 7c2299a9d3a18250cd9931963f4167d0), binaries `R/bin/final_pure`, `R/bin/final_s0`.
  Local patch `<local-scratch>/swarm4/wkeep.patch`; it applies cleanly to base.
- Gate PASS for pure and s0: 166 registers, 0 spill, 0 stack, 0 C75x.
- verify_exact_ext 12/12 PASS on `final_pure` (job 13626, `R/logs/ext_final.log`). 2^22 digest hash equals base_pure for
  one seed (13625). `exact22.py` was not run. The vnni build was not made, so its CPU load is unmeasured.
- Keep as a record only. **Do not land or stack it**: it is slower and has the open faults listed above.

## GPU time and logs
NVL 187 s (3.1 min of 30), job 13383. SXM ~10.5 min. R = `<cluster>/tpow-swarm/relay_wkeep`; run outputs in
`R/logs/runlogs/`. Scripts and all intermediate sources: `<local-scratch>/wkeep/`.
