# H100 NVL: consolidated dead-end catalog

Merged from `README.md` (frontier log + "Known dead ends", pre-launch through launch seed
`65efaf4`) and `campaign.md` (Dec-17 experiment table base…port5 + paired SXM/NVL data).
Deduplicated by mechanism. Sources cited per row. Do not re-test a row without a new
structural reason; the point of this file is to make re-tests expensive.

## The one meta-rule

**The card is power-capped (400 W NVL / 640–650 W SXM dev hosts) and every losing variant
loses the same way: sustained SM clock falls (1,095–1,245 MHz vs 1,230–1,260 for the winner)
at unchanged wattage.** (README "Known dead ends"; campaign.md telemetry columns.) The only
metric that matters is **energy per exact INT8 op**. A change that adds work anywhere —
compensation arithmetic, extra barriers, extra stack traffic, redundant multicasts — pays for
itself in clock throttling even when its isolated kernel looks faster.

## 1. Custom PTX epilogue / head kernels

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| iter 3 (exp), README | Custom `mma.m16n8k32` fused Head(32×4096)+q+SHA-256, 1-unit/CTA and 8-unit/CTA | Head `int32 C` is only 4 MiB (L2-resident); strided `X_5` reads broke 128-byte coalescing | −1.5% vs cuBLASLt Head (738.2 / 740.3 vs 752.0 @1M) |
| f1, f2, campaign.md | Apply W5 to quantized fragments in registers; gather/scatter via cluster smem | Main/final grids must finish together; smem round-trip cost | final layer 4,324 vs 3,922 µs |
| f3, f4 | Head private accumulation across column tiles (8 / 4 partial planes) | Final reduction 71→36 µs, but fused layer lost the saving | reverted |
| m1, m2, m3 | W·Xᵀ in first 3 hidden layers, 4 warpgroups; STSM transpose + TMA stores; + g3 unsigned indices | 24–56 B stack/thread spills in all variants; m3 didn't fix spills | m2 SXM 1,593.8 vs base2 1,636.6 |

## 2. Cluster multicast / CTA geometry

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| iter 8 (exp) + "Known dead ends", README | Threadblock clusters 2×1×1 / 1×2×1 / 2×2×1 TMA multicast on hidden 128×256×128 | `W_l` (16 MiB) already L2-resident across the macro-batch; cluster sync barriers cost more than multicast saves | 1,032.3 / 1,000.4 / 999.8 vs 1,054.8 TOPS |
| a1, a2, campaign.md | 4×4 main clusters; retry with z3 single remote-release set | Extra sharing cost more on both devices; fewer requests still no throughput | a1 SXM 1,576.8 vs base 1,582.9; NVL 1,192.7 vs 1,200.1 |
| k1, k2 | 3-group input layer; one-group tile width 256→128 | k1 slow (401 µs); k2 helped embed (350→318) but base2 already reached 307 | reverted |
| bl1, bl2 | Blocked activation layouts from 7e634061 (768 KiB extent / 384-row blocks) | No clear SXM advantage; 384-row slower than 192-row | reverted |
| u1 | 112+8+12 block launch for one more 8-block multicast group | Occupancy allowed it; extra stream gained nothing | reverted |

## 3. Scheduling, raster, batch geometry

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| iter 8 (exp), README | Raster `AlongN`; `AlongM` swizzle 8; sm_count=128; custom scheduler | `AlongM` swizzle=1 with 132 SMs uniquely optimal: bounds in-flight `X_l`+`W_l` to ~20 MiB < 60 MiB L2 | 545.4 / 989.8 / 1,028.6 / 1,013.9 vs 1,054.8 |
| Hidden raster AlongM swizzle 8 (campaign-era probe) | explicit rastering | default heuristic better | 970.3 vs 1,041.8 |
| iter 7 note + "Known dead ends", README | `kBatchUnits=32768`; `kBatchUnits=512`; wave-quantised 16368=66×248 | 32k: weight-traffic amortisation exhausted at 16k, bigger activations hurt. 512: per-batch fixed cost ~0.24 ms ≫ HBM saved. Static wave count: persistent scheduler already balances the tail | 1,040.8 vs 1,042.8; 825.9 vs 1,041.8; 1,037.9 vs 1,041.2 |
| Cross-batch stream pipelining (iter 11 exp + "Known dead ends") | batch b+1 PRG+embed on aux stream under batch b's chain | Persistent full-device GEMM occupies every SM; at 400 W no spare power for concurrency | 1,045.0 vs 1,057.6 @1M (−1.2%) |
| i3 | Shrink activation grid to 49.5 MiB, keep digest batch via graphs | Higher freq didn't cover shorter grid lifetimes | reverted |
| j2 | Two-slot reuse traversal (abbde692/7e634061) on t5; X horizontal move, W turn; reload overwritten X half | Throughput below promoted control despite all checks passing | reverted |
| l1 | Keep full K256 group in flight; TMA after releasing previous slot | Large throughput loss at higher clock | reverted |

## 4. Tile shapes and epilogue subtiles

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| Hidden mainloop variants | 128×128×128; 128×256×64 (8 stages); 256×128×128 | 128×256×128 best "by a wide margin" | 898.9 / 974.6 / 985.9 vs 1,054.8 |
| Hidden epilogue subtile 128×128 | bigger epilogue smem | costs mainloop stages; clock fell to ~1,180 MHz | 1,016.8 @4M; keep 128×64 |
| Embed epilogue subtile 128×256 | single TMA store per tile | within noise; embed is at its HBM-write floor | 1,039.9 vs 1,041.2 |
| Pingpong on hidden layers | `KernelTmaWarpSpecializedPingpong` 64×256×128 | CUTLASS static-asserts M==64 for non-coop epilogue; halving M-tile doubles X TMA/SMEM read energy per MAC → −216 MHz under 400 W | 963.0 TOPS, 2.488 T/W vs 1,054.8, 2.703 T/W |

## 5. CUDA graphs / launch overhead

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| iter 11 (exp), README | Digest inside single-batch graph; 8-batch unrolled graph | Host already enqueues ~2 batches ahead; nsys head→digest gaps were tracing artifacts; nothing to recover | 1,053.4/1,037.4 and 1,047.7 vs 1,052.1/1,037.6 |
| Marginal-cost probes, README | re-run a stage (bit-identical, audits still pass) | x0 PRG 64 µs/batch (0.19%); unit digest below noise; embed+head together ~2.4% and both at HBM floor (1 GiB store / 1 GiB load) | SHA-256 PRG not worth optimising |

## 6. Register pressure / PTXAS limits (recurring failure mode)

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| b1–b3 | TMA in producer warp/warpgroup; register redistribution; residency bounds | PTXAS C7602: needs ≥154 registers under a 128-reg target | dead end |
| d1–d3 | 4 K128 stages, one group outstanding; static unroll / explicit fences | d1 C7519 serialization; d2 stack traffic; d3 avoided both but slower | reverted |
| p1, p2 | Split last K step into two N128 groups; peel final step | C7511 serialization even without spills | reverted |
| p3 | Two N128 accumulator sets; early epilogue on first drain | C7514 + 48–64 B stack | ~8% slower |
| r2 | Reset accumulator words as they die in quant loop | 512–528 B stack/thread | 29.9 TOPS short check; stopped |
| g6, g7 | Full 16-step unroll; peel-two-steps unroll | 3,072 instrs + 8–80 B stack; 512 B stack | lower score; dead end |
| v4 | Extend early dispatch 2→4 stages | C7517 + C7511 | worse score |
| z6 | Fence accumulator regs once around same-shape multiplies | compiler inserted 32 waits vs 4 | large slowdown; dead end |
| q2 | Prepack bias pairs (32 LDS.64 → 16 LDS.128) | instruction shrink alone didn't move speed | reverted |
| r5, r6, r7 | Constant-space offset loads; 32 constant locations; shared-bytes vector loads | compiler didn't retain LDC.128 / 87 ULDCs slower / kept LDS.128 but lost throughput | reverted or inconclusive |

## 7. Pipeline ordering / barrier tricks

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| c1 | Move TMA issue between WGMMA commit and wait | Throughput fell despite higher clocks | reverted |
| v5, v6 | Queue second-K-transfer after first commit; queue group-2 last multiply early | lower throughput despite higher frequency | reverted |
| v7, v8 | Issue/commit half of producer's penultimate step before wait | **conformance stalled** — ordering breaks exact-KAT contract | dead end, stopped |
| z2 | One named barrier collecting 3 consumer completions before multicast release | fast group can signal twice before slowest group; conformance stalled | dead end, stopped |
| g1, g5, g? | ordered named barriers; unroll two steps with g2 descriptors | within noise | inconclusive |
| t1 | Weight bands; cluster finishes a row group before next | lower frequency and throughput | reverted |
| t2 | Alternate groups of 4 activation producers by pipeline slot | within noise | inconclusive |
| v1 | Align all three warpgroup issue windows at every K stage | extra sync left tensor cores idle | reverted |
| v3 | Earlier group enqueues last two matrix steps before draining | within 0.4% of control | inconclusive |
| v9 | group-2 queues last two stages on prod1, slot-specific releases | no clear incremental gain | inconclusive |
| z1 | Predicate shared address mapping / remote arrival | within noise | inconclusive |
| z4 | Split two TMA loads across two warps of first group | no improvement | reverted |
| y1 | Normal eviction for TMA activation loads (encourage local reuse) | lower frequency | reverted |
| y5 | 256-byte L2 transactions for adjacent input transfers | within noise | inconclusive |
| w1 | Saturating integer variant (prefix bound makes it safe) | no clear energy advantage | inconclusive |

## 8. Numerics / representation shifts

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| h1 | X → unsigned bytes, per-channel weight-sum compensation | no clock gain on SXM | inconclusive |
| h2 | W unsigned in layers 2–4; exact row sums via DP4A + atomics in earlier layers | higher clocks didn't cover extra work | SXM 1,611.4 vs base2 1,636.3 |

## 9. Activation layout (conformance-adjacent)

| Attempt | Mechanism | Why it failed | Measured |
|---|---|---|---|
| y2 | Contiguous 64-byte panels for producers+consumers | **346/512 conformance digests differed** — head reused parts of a split panel before all groups retired it | dead (wrong) |
| y3 | CTA barrier at final K step of fused head to fix y2 | passed checks, slower than 128-byte layout | reverted |
| y4 | Distribute y3 split panels among all 8 senders (t3 style) | no improvement | reverted |
| y6 | Each group reuses only its own retired 4 KiB panels; coalesced 64-byte stores without y3 barrier | correct but slower | SXM 1,601.8 vs base2 1,609.2 |
| s5 | Skip L1 prefetch when bulk transfer loads shared W5 panel | no clear incremental increase | inconclusive |

## What is NOT dead (kept / shortlist lineage — do not "rediscover")

The winning chain (campaign.md) compounds small energy wins; current frontier builds on:
**v2** (early-epilogue ordering at last K step) → **x7** = z3 (per-slot barrier, single
signalling warp) + x6 (alternating bias vectors) → **x12/x13** (w2+w3 weight/activation
swizzle + resident weights, +0.81–1.10% paired) → **x15** (explicit barrier.sync/arrive,
+0.81%) → **x16/x17/x18** (8-producer schedule 6 KiB uniform + accumulator carry,
+0.83–0.87%) → **s2/s3** (coalesced 8 KiB bulk reduction, issuer-only release, +1.0–1.14%)
→ **t5** (single elected issuer; 1,584→1,504 instrs, +1.21%) → **prod1** (+0.91%).
Also kept: iter-9 `IMAD(acc,Q_MUL,b')` EVT epilogue, iter-10 `Shape<_128,_64>` epilogue
subtile + fused PRG/bias kernel + single-batch cudaGraph, iter-11 embed retile
128×256×64 Coop, `kBatchUnits=16384`.

## What remains untested / open (from the record, not invented)

- **Energy-per-op is the only lever** and no candidate in the record attacks the two
  largest fixed costs jointly: embed+head together are ~2.4% of trial time and each is at
  its HBM floor (1 GiB store / 1 GiB load per 4M-unit trial). Fusing or shrinking that
  traffic (e.g. output-side compression is impossible — KAT-exact — so only layout/traffic
  changes remain) is the biggest untouched pool.
- **Digest/PRG side**: measured negligible (0.19% + below noise) — confirmed not worth work.
- Everything in "Inconclusive" above is genuinely untested at ≥0.5% significance: several
  showed small positive first pairs (w2 +0.19%, q1/q4, i5, x8/x10/x11, s5, r5, v9, z1,
  y5) that never replicated. A repeatable bracketed-pair methodology exists (alternating
  controls, 4 trials each, per campaign.md); inconclusive rows are the cheapest place to
  spend paired runs — but only with a structural reason to expect replication, since the
  power cap means noise-level wins rarely survive.
- **Clock/power**: nothing in the record may touch clocks/power settings (fixed by harness
  and 400 W gate); all wins must be structural.
- H100 SXM results do not transfer directly (different power cap, 700 W vs 400 W; README
  table): every NVL claim needs an NVL row.