# Channel order and split senders: two ranked dead ends

## 2026-12-17 · Global 4096-channel order on `8710f4e7`

Development machine: CPU-only Linux, CUDA 12.8.93, no GPU. There is therefore **no local throughput number** for this change.

**Change.** All four hidden layers compute their outputs in a per-seed order that lowers bit flips between consecutive weight rows. The mainloop, epilogues, embed and digest of `8710f4e7` are untouched (same registers, barriers and zero stack). The greedy walk covers all 4,096 rows instead of groups of 256 (`b6bd0068`) or 1,024 (`f0fbf0c3`). The four layers' walks are latency bound and run side by side in one launch.

**CPU simulation of the order quality** (random W, 4,096 rows of 32,768 bits, raw Hamming distance, mean reduction per link against 16,384 bits):

| Order | Reduction |
|---|---:|
| greedy walk, groups of 256 | 1.36% |
| greedy walk, groups of 1,024 | 1.62% |
| greedy walk, all 4,096 rows (used) | 1.85% |
| matched pairs, then matched quads (3 links of 4; the 4th is random) | 1.90% |

Swap local search on top of either of the last two changed the weighted objective by 0.001 points or less. About 1.9% is the practical ceiling for any permutation, so more work on the ordering algorithm has little left to win.

**Exactness check.** `prg_fill_kernel`, `reorder_weights` and `reorder_head` were extracted from the source and run thread by thread on the CPU, followed by a forward pass in the physical layout. Digests for units 0, 1, 2, 2^32+5 and 2^40 equal `tpow-kat`.

**Trap.** With two warps, a single `s_best[2]` slot pair lets a fast warp overwrite its slot while the other still reads it. Warps could then disagree on the current row and the result would not be a permutation. `order_rows` alternates between two slot sets.

**Verdict: no gain (`633d1343`, official).** 1,232.016 TOPS against 1,232.912 for the base (-0.07%), spread 0.24%, 1,374.3 MHz and 354.9 W median (base: 1,376.2 MHz, 355.6 W), 66 C max, 0.010 CPU cores, 512/512 conformance, 7,182/7,182 audits. This was the first device run of the ordering kernels, so they are functionally correct. The expected +0.3 to +0.7% from probes on other cards and kernels did not appear. One run cannot exclude an effect of about 0.2%, but ordering alone will not reach the 1% bar. Do not spend more work on better permutations: 1.9% fewer flips is the ceiling and 1.85% bought nothing measurable.

## 2026-12-17 · Split senders on `8710f4e7`

Port of the sender split in RKursatV's `f7d0a974` to the linear-copy kernel, without its reuse walk, 64-byte activation planes or 3D weight transfer, and without the channel order above. In the 2 x 8 main cluster a block sends either one 12 KiB activation slice to its row or both 32 KiB weight panels to its column. Each block then signals five peers per stage instead of nine, and the empty barrier expects eight (activation sender) or two (weight sender) arrivals. The portable 2 x 4 fallback and the side grid keep their original protocol.

CPU check of the cluster protocol: every block receives each activation and weight byte exactly once, and the releases sent to each block equal its barrier count. Build: main hidden kernel 159 registers (base 158), head 154 (154), no stack or spills. No local GPU, so no local throughput number.

**Verdict: rejected, slower (`30f587f4`, official).** 1,228.499 TOPS against 1,232.912 for the base (-0.36%), spread 0.16%, 1,367.9 MHz and 357.1 W median (base: 1,376.2 MHz, 355.6 W), 66 C max, 512/512 conformance, 7,182/7,182 audits. The protocol is correct on the device. Clock fell 0.60% while power rose, so fewer requests and releases did not save energy here. One run per variant; the uneven L2 load between blocks is a possible cause, not a tested one.

## Published cross-checks (other solvers, not our measurements)

- `ffb7ed1` note: per-seed channel permutation on `8710f4e7` measured -0.1% over 3 rounds on an H100 SXM, consistent with our ranked -0.07%.
- `8ddea35`: channel order in the linear multicast path with a changed digest transpose, ranked 1,233.734 (+0.07% over the base), also no meaningful gain.

## Open lead: utilization gap between NVL and SXM (arithmetic on published runs, no new measurement)

Score divided by `132 SM x 8192 ops/cycle x median SM clock`:

| Run | TOPS | MHz | Share of peak at that clock |
|---|---:|---:|---:|
| `8710f4e7`, ranked NVL | 1,232.912 | 1,376.2 | 82.8% |
| `30f587f4`, ranked NVL | 1,228.499 | 1,367.9 | 83.1% |
| `8ddea35` author's development NVL | 1,216.133 | 1,314.1 | 85.6% |
| `base` on NVL (campaign.md) | 1,200.058 | 1,305.1 | 85.0% |
| `base2` on SXM (campaign.md) | 1,604.020 | 1,606.8 | 92.3% |

The sources differ between rows, but not by enough to expect a gap of 7 to 10 points. Two explanations are open: the NVL stalls more inside the kernels, or the sampled median clock overstates the effective clock under the power cap. Test on an NVL: record SM cycle counters and wall time per tile in the main kernel (SXM reference in campaign.md: about 50,600 cycles per tile, ideal 49,152). Near 50,600 cycles means the clock reading is misleading and only energy matters. Near 56,000 means real stalls that a schedule change could recover.

**Resolved 2026-12-17 (measured): no recoverable stall.** Instrumented `8710f4e7` on a rented H100 NVL capped at 310 W (driver 595.x, CUDA 12.8.93 build, stock worker driven directly, 4,194,304 units, no sandbox). Counters: `clock64` and `%globaltimer` in thread 0 of each block.

| Grid | Cycles per tile (ideal 49,152) | Wait for operands | Epilogue |
|---|---:|---:|---:|
| main | 49,978 | 906 | 1,498 |
| main, fused head | 50,915 | 906 | 2,098 |
| side | 50,098 | 899 | 1,338 |
| side, fused head | 50,923 | 892 | 2,086 |

The main kernel is 98.3% busy on this NVL. In-kernel clock was 930 to 946 MHz while nvidia-smi reported a 960 to 990 MHz median, so sampled medians read 3 to 5% high here. The same counters have not been read at 400 W. The hidden grids take about 98% of the run; input layer, preparation and digest share the other 2%. Throughput is therefore set by the clock the power limit allows: only less energy per operation can give a large gain.

Same session, 3 interleaved rounds with equal digests in every round:

| Build | Mean TOPS at 310 W | Paired difference (standard error) |
|---|---:|---:|
| `8710f4e7` | 978.75 | control |
| global channel order (`633d1343`) | 972.08 | -0.67% (0.72) |
| `8ddea35` (peer) | 983.25 | +0.48% (0.87) |

Neither difference is resolved. The first run of the session was the coolest and went to the control, which biases both against the other builds. These are 310 W numbers and must not be compared with ranked scores.

## 2026-12-17 · L2-resident layer pairs and tile order, H100 NVL at 310 W

Rented NVL capped at 310 W, stock worker driven directly, 4,194,304 units per run, builds interleaved with shared seeds. Values are paired differences against `8710f4e7` with standard error. None of this was measured at 400 W, so treat signs as hints for the ranked card.

**Time budget** (timestamps in the first and last block of each kernel; this build ran about 1.4% slower than the control): hidden layers and fused head 98.3%, input layer 1.2% (354 us per grid), input PRG and partial reset 0.25%, digest 0.13%, launch gaps about 0.06%. Removing everything outside the hidden layers would save under 2%.

| Build | Change | Rounds | Difference |
|---|---|---:|---:|
| e1 | input layer without accumulator zeroing | 6 | -0.09% (0.08) |
| ub | DIAGNOSTIC, wrong digests: activation rows aliased modulo 3,072 so they stay in L2 | 4 / 3 | +3.06% (0.45) / +3.40% (0.27) |
| pair | two layers per kernel, layer B one row block behind layer A, 22 MiB scratch in L2 | 4 | -7.48% (0.15) |
| pairwb | pair with write-back stores to the scratch | 4 | -7.79% (0.13) |
| pef | pair with evict-first on all activation loads | 3 | -8.47% (0.24) |
| b4 | pair, odd clusters start with the other column half | 3 | -8.61% (0.34) |
| palias | DIAGNOSTIC: pair with one weight matrix for both layers | 5 | -6.73% (0.11) |
| pall | DIAGNOSTIC: palias with all main-grid activations in L2 | 3 | -5.72% (0.25) |
| b1 | DIAGNOSTIC: pair kernel in plain single-layer order | 3 | -6.37% (0.27) |
| b2 | base kernel, each cluster owns whole row groups | 3 | -2.45% (0.14) |
| b3 | base kernel, K phase fixed per cluster | 3 | -0.92% (0.12) |
| ph0, ph2, ph16 | base kernel, K phase step 0, 2, 16 panels per row group (base 8) | 4 | +0.24% (0.40), +0.17% (0.14), -0.85% (0.57) |
| ph4 | K phase step 4 | 4, then 9 | +0.53% (0.29), then +0.02% (0.38) |
| `8ddea35` | peer entry | 5, 4, 9 | +1.05% (0.18), +0.56% (0.81), +1.00% (0.44) |

**Verdict on layer pairs: dead end.** Off-chip activation traffic costs about 3% at 310 W, which is the most any such design could recover. The pair kernel produced equal digests in every comparison and has no stalls to speak of (50,952 cycles per tile against 49,979), but its clock was 7% lower. Cluster-owned rows (b2) already lose 2.45%, probably because two clusters no longer share each activation read. The rest of the loss sits in the pair kernel and is not explained.

**Power cap changes rankings.** `8ddea35` gained about 1% here and 0.07% in its ranked run. Do not predict ranked results from a 310 W card.

**Method.** Discard two warm-up runs; without them the first build gains up to 3%. Board noise is bimodal (steps of about 2% between runs), so use at least 8 rounds for effects below 0.5%.
