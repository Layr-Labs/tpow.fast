# relay_l4epi: cost of the L4 epilogue (hidden_pipe_l34<4,4>)

**Outcome: no gain, no candidate, no patch.** Every idea was screened out on SXM cycle counts, so nothing went to the NVL node (0 of 30 GPU-minutes used).

- Why WG2's quantisation is slow is now explained. Making it cheaper is worth nothing, because it does not limit the tile.
- Removing all 128 multiplies per thread from the L4 epilogue changes the L34 tile from 50,236 to 50,227 cycles.
- The only exact variant I built (phase split) was neutral to worse.

Measured on h100-sxm-1 unless marked [estimate] or [inference]. "Cycles/tile" is the L12 or L34 phase mean from the `anat_s0` kernel log, one run per variant.
In these jobs the base read 50,226-50,242 (L34) and 49,625-49,656 (L12), so differences under ~30 cycles mean nothing.

- Remote: `<cluster>/tpow-swarm/relay_l4epi/` (binaries `bin/`, sources `src/`, microbenchmarks `mb/`).
- Local: `<local-scratch>/swarm4/l4epi_work/` (patch scripts `*.py`, results `q_*.out`, traces `traces/<job>/`).

## 1. Why WG2 takes twice as long as WG0

All three warpgroups run the same machine code; there is no extra packing on WG2's path. Per thread: 128 IMAD, 96 PRMT, 32 LDS.64, then 128 MOV for the refill and 16 reductions. The quantisation is ~275 issue cycles by its static schedule.

The difference is what the tensor core does meanwhile. WG2 quantises while WG0 and WG1 have long batches queued; WG0 goes last, with only short head batches running. One-CTA microbenchmark (`mb/mb.cu`, `mb/mb2.cu`), WG2 cycles per block:

| Block in WG2 | Tensor core idle | Tensor core busy (2 WGs) |
|---|---:|---:|
| Quantisation, biases in registers | 814 | 1,410 |
| Quantisation, 24 bias loads inside | 1,399 | 2,307 |
| 128 IMAD | 274 | 528 |
| 128 PRMT | 320 | 525 |
| 32 LDS.64 | 268 | 1,054 |

- ALU code runs 1.6-1.9x slower and shared-memory loads ~4x slower beside a busy tensor core. Likely cause: register-file and shared-memory bandwidth [inference]. The microbenchmark blocks are less well scheduled than the solver's, so use the ratios, not the absolute values.
- **The reverse also happens.** Code that issues IMAD and integer operations together, about one per cycle, slows the tensor core: 128 to 182 cycles per wgmma with two busy warpgroups, 276 with one. Either type alone does not.
- **The head batch is slow to finish, not slow to run.** Its 8 wgmmas cost 16 cycles each (18-20 beside other work). The tensor core alternates between warpgroups wgmma by wgmma, so the 128-cycle batch takes 960-1,410 cycles to complete when others have long batches queued (`mb/hd.cu`).

## 2. What each part is worth (non-exact ablations)

| L4 ablation | L34 cycles/tile | Change |
|---|---:|---:|
| Base | 50,236 | |
| No late bias loads | 50,236 | 0 |
| No multiplies and no bias loads | 50,227 | -9 |
| 1 of 16 reductions kept | 50,207 | -29 |
| No multiplies, bias loads, reductions or refill of registers 48-127 | 49,843 | -393 |
| WG2 skips its head and never waits for it | 50,075 | -162, of which 128 is removed head work |
| Stage-1 buffer released before quantisation / before the W5 wait (racy) | 50,656 / 50,829 | **+420 / +590** |

With the earlier "head hold" patch (its own base: 50,073-50,078):

| Ablation on top of head hold | L34 cycles/tile |
|---|---:|
| No late bias loads | 50,059 |
| No multiplies and no bias loads | 50,463 |
| 1 reduction | 50,406 |
| No refill, 1 reduction, no bias loads (8-byte spill) | 50,357 |
| Same, and no multiplies | 50,244 |
| Early release, before quantisation (spills) / before the W5 wait | 50,619 / 50,531 |

Faster epilogues do not add to the hold; most make it worse.

L1-L3 epilogue, same method:

| Ablation | L12 cycles/tile | L34 cycles/tile |
|---|---:|---:|
| Base | 49,625-49,656 | 50,226-50,242 |
| No late bias loads | 49,596 | 50,206 |
| No refill (8-byte spill) | 49,563 | 50,227 |
| Neither | 49,480 | 50,295 |
| No multiplies | 49,440 | 50,288 |
| No packs (cheap adds instead, a quarter of the multiplies also dropped) | 49,359 | 50,205 |

- **Ceiling:** the L1/L2 epilogue costs ~200-280 cycles per tile. Together with the 393 in L4 that is ~+8 TOPS at fixed clock and about half at the power cap [estimate], but only if all of it were free.
- **Watch for false gains.** Removing the multiplies in L1-L3 raised the score to 1,902 TOPS (base 1,689) with *no* matching cycle gain. The outputs stop looking random, so the wgmmas burn less power. If the "+9 TOPS if the epilogue were free" figure came from such an ablation, it is inflated. I did not check how it was obtained.

## 3. Ideas tried

| # | Idea and expectation | Result | Verdict |
|---|---|---|---|
| 1 | Cheaper WG2 quantisation, expected -430 to -690 cycles | Ceiling -9 | dead |
| 2 | **Phase split (exact):** all multiplies, then all packs, in separate basic blocks, to stop paired issue. Expected up to -280 per L12 tile | See below | neutral to worse |
| 3 | Free WG2 from its head: park the quantised operand in consumed X slices, run the head from shared memory next to the next t=0 | Ceiling -162; needs the 128 cycles of head work back, plus 64 because the shared-memory form takes 24 cycles instead of 16. Net about +30 [estimate] | not built |
| 4 | Other refills in L1-L3 (exact): all LDS.128 / all MOV | L12 49,671 / 49,652; L34 50,232 / 50,248 | neutral |
| 5 | Refill two registers per instruction with a 64-bit IMAD.WIDE | Not faster (938 against 935 cycles per loop) and ~30 nJ per warp and refill more than MOV (`mb/pw.cu`) | dead |
| 6 | Release the stage-1 buffer earlier | +420 to +590 even when done illegally early | dead |

Phase split in detail (all runs gave the base digest hash):

| Variant | L12 | L34 | Spills |
|---|---:|---:|---|
| L1-L3, one split | 49,802 | 50,219 | 40 bytes, gate FAIL |
| L1-L3, two rounds | 49,648 | 50,227 | none |
| L1-L3, four rounds | 49,626 | 50,202 | none |
| L4 only | 49,628 | 50,897 | 32 bytes, gate FAIL |
| L1-L3 and L4 | 49,807 | 50,940 | 144 bytes, gate FAIL |

The machine code of the one-split variant shows the multiplies unpaired as intended. The longer epilogue costs at least as much as the pairing did.

A first version whose split the compiler removed in the front L12 kernel read 49,573 (-59) for L12 and 50,267 (+25) for L34, from code order alone. One run, nearly cancelling, far below +1 TOPS, so dropped. Its source was overwritten; only `bin/p1_pure` remains.

**Energy.** Refilling 128 registers with MOVs costs ~10 nJ per warp; one tile of wgmmas is ~17,000 nJ per warp at the same setting, idle power included. That is 0.06 %, so fewer refill instructions cannot matter for power. The 128 multiplies are below ~0.5 %, an upper bound inflated by random accumulators.

## 4. What is still unexplained

- L34 runs ~700 cycles over its 49,536 of pure work. My ablations explain at most ~390 of that, and only when nearly the whole epilogue disappears at once.
- Loads for t=1 that arrive *earlier* make the phase slower. The previous engineer saw this too; ablation 6 confirms it without any other reordering. **This is the lead I would follow next:** something in the t=0/t=1 load or credit order gets worse when stage 1 is free early. It is not an epilogue problem.

## 5. Limits

- Cycles were measured on SXM only; no variant was timed at the 400 W cap.
- One run per variant; the base was repeated in most jobs.
- No variant went through the full exactness gate. "Exact" rests on the base digest hash over one 2^22-unit run.
- Output of `mb.cu`, `mb2.cu`, `mb3.cu` and `hd.cu` was printed to the terminal only; `pw.out` was saved. The programs can be rerun with `mb/go.sh <name>`.

SXM jobs: 13376 (quantisation ablations), 13385 (L1-L3 arithmetic), 13442 (reductions, refill), 13460 and 13473 (phase split), 13495 (refill kinds, bias loads), 13543 (WG2 without head), 13556 (early release).
Remote run logs: `logs/q_<time>.log`.
