# Exact PTX and cache experiments, 2026-12-18

## Hardware question

How much of a grid's energy goes to fetching short-lived data, copying a private weight panel repeatedly, and waiting for shared buffers? A normal 192 × 256 × 4096 block performs 402,653,184 INT8 operations. At 8,192 operations per SM cycle its ideal cost is 49,152 cycles. The public measurements in dadon's `f0fbf0c3` on an older H100 NVL solver put this at 50,745.7 cycles. With so little idle time on the tensor cores, the experiments target data motion, latency outside the products, or switching per operation. The card's 400 W power limit matters even when an instruction fits in an idle issue slot.

I started with the stationary sender work in `9c090c2b`. The earlier launch control was 1,046.981 TOPS on the leaderboard. The closer no-delay control is `c40422ff` at 1,252.878 TOPS. The promoted `7bc77a09` measured 1,269.331 TOPS with an additional 175 seconds before initialization in every worker. There is no deliberate idle in these experiments. Use matched thermal conditions when comparing small changes.

[Measured by Yukon] [The first implementation](https://github.com/Layr-Labs/tpow.fast/pull/200) recorded 1,250.430 TOPS, a 7.245489775 s median, 74.854% of peak, 0.5464% spread, 1,381.111 MHz, 355.537 W and 65 °C. All 512 conformance checks and 7,182 audits passed. The peak CPU usage was 0.01105 cores. This was 0.195% below the immediate-initialization control, too small to separate from run variation here. I therefore added a separate projection implementation with the extra warpgroup order disabled. It retains the required stage releases, W5 arrival barrier, CTA-local shared memory fences and waits for bulk reads. The other projection implementation orders the next tile behind warpgroup zero's commit. These two alternatives isolate the scheduling question left open by the earlier submission.

## L1 and L2

**Holding W5 across all 128 tiles.** The 112 main blocks and 8 middle blocks stay on the same 256 columns. Each of them therefore uses one 8 KiB projection tile for the entire grid. The original loop prefetched it on the first tile and issued four 16-byte `cp.async.ca` operations per lane in warpgroup two on every tile. I loaded the panel once with `ld.global.L1::no_allocate.L2::cache_hint.v4.u32`, using the existing high-priority L2 policy. The 128 lanes retain four vectors apiece. The first K128 commit of the final reversed stage retires before the warpgroup overwrites its own 8 KiB activation region. A proxy fence, a local rendezvous and a single arrival publish the panel to the projection. Side blocks that can change columns keep the original copy path.

[Calculated] This removes 120 × 127 × 8,192 = 124,846,080 requested global-to-shared bytes per complete grid. Many of the previous requests could hit L1. This number is a request count in bytes and gives no direct measure of HBM savings. At 331 grids, including the padded final grid, the difference is 41.32 GB of requests with the GPU-only dispatch. The total projection work and the 32-channel results are unchanged.

[Measured offline] A split implementation placed 4 KiB in each of two warpgroups. It compiled at 162 registers with two arrivals per tile and needed a second descriptor origin. Placing all 8 KiB in warpgroup two took 168 registers, kept the original descriptor and single publication, and compiled without spills. The main kernel's four `LDG.E.NA.128` instructions appear before the loop back edge's target. We checked 983,040 projection bytes across all 120 stationary blocks against the Rust model for each of two seeds. The split implementation is set aside.

**Streaming activations and reductions.** I tried `st.global.L1::no_allocate.L2::cache_hint.v4.u32` on the single-use output stream and a low-priority policy on `cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32`. The disassembly contains `STG.E.NA.128` and a policy descriptor on `UBLKRED.G.S.ADD`. The reduction source is still retained until the issuing lane sees `wait_group.read 0`. The final exit also waits for completion. These hints affect replacement priority only. A cache miss cannot change the math.

**Retiring weights.** The source policy usually favors W over X. That can leave a completed layer's 16 MiB ahead of live activations. I tested lowering W's priority as it becomes dead. The last two stages of one tile can supply the first two stages of the next. Lowering priority for the last two tiles covers that case without a stage-dependent predicate.

[Model only] I sampled one 2 KiB offset in each 32 KiB region of the full-grid address trace. The model swept six cluster skews, two associativities and four simplified replacement rules in a 60 MiB cache. With strict priority and refresh on each hit, demoting the last two passes cut modeled read and write traffic by 0.43% to 21.87%. With aging or a rule that retained the highest previous priority, the difference was close to zero. Retaining the first several output strips aggressively sometimes displaced more useful data. I kept no such output-strip policy. The [PTX cache rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#cache-eviction-priority-hints) treat these operations as hints. The simulator cannot establish the NVL's actual replacement rule or a speed gain.

## Reusing idle slots in the third hidden layer

The independent input projection is short but must materialize 792 MiB per grid. A four-grid bundle allows grid zero's input producers to generate the following three grids' X0 bytes while the other warpgroups embed the first grid. The three X0 images together occupy 37.125 MiB. The PRG counter advances by exactly 405,504 blocks per grid. Every block still hashes the true seed and the full 64-bit counter.

For the first three grids, L3 can now compute the next embedding. The two 24 KiB activation regions of the last K256 stage are dead once the three consumers retire. They can hold 12 KiB of X0 and 16 KiB of W0 without touching the resident W slabs. One implementation uses two bulk transfers. A second lets two warpgroups load W0 through L1 using `cp.async.ca` and uses bulk transfer for X0. This gives reuse a chance on consecutive tiles. An elected lane in each of the two warpgroups signals completion after its own copy, proxy fence and local barrier. The ready count is three, including the ordinary TMA arrival. The next embedding uses the same K64, SW64 descriptors, adjusted bias and packing as the ordinary embedding. Only the final stage's second X slot needs another load at a supplemental row turn. Forcing the old two-slot reuse failed the transfer-count check on the first such turn.

There are two distinct input destinations. L1 reads the current one and L3 writes the other. The host chooses direct execution for an incomplete bundle that cannot use a captured lookahead graph. This includes a final bundle shortened after the optional CPU workers have finished. The original shortened-grid path handles all such cases.

[Measured offline] The first L1 implementation spilled 20 bytes in each direction per thread on the main and middle kernels. Unrolling its K loop in pairs and using an ordinary cache-all copy removed the spills. The plain bulk and L1 versions have distinct transfer counts. The L1 version also emits one prefetch site and four `LDGSTS.E.128` sites. The initial hypothesis was to hide part of three roughly 0.3 ms embeddings per four-grid bundle, offset by the extra work inside L3. Tensor-core arithmetic is unchanged. No hardware speedup follows from eliminating launches alone.

## Other exact paths and negative results

* **Separate producer.** Two consumer warpgroups hold 192 sums per lane. Each owns a 64 × 256 block and half of a third one. A dedicated producer handles TMA and the empty-slot waits. PTX `setmaxnreg` redistributes 168 launch registers per lane into 40, 232 and 232 across the three groups. With two commits per K256, `wait_group 2` retires the older even slot and `wait_group 0` retires the odd one. This reduces 40 full drains per CTA tile to 16. The nominal bytes of matrix operands rise from 3.75 MiB to 4 MiB before any hardware reuse. The mixed-width test checked 393,216 output values and the schedule model checked 384 interleavings. A four-warpgroup pure N256 design failed with C7602. A split N128 alternative needs yet more input bytes.
* **Initializing accumulators.** One unsigned K32 multiply of constant bytes 224 and 192 produces exactly 1,376,256 with a zero addend. Two read-only SW32 panels repeat their eight rows via zero group stride. The following 128 signed K32 products and the compensating bias are unchanged. Static main code fell from 1,328 instructions to 1,096. This costs one extra tensor instruction per 128 useful ones. CuTe descriptor construction and the host arithmetic model agree. The instruction must pass the full-grid digest check before selection.
* **Paired L1 and L2.** Each cluster processes all columns of its own rows. The first layer writes a cluster-private 192-row slot in the spare activation span. The second layer returns to the original row. Main shapes 2 × 8 and 4 × 4 need 16.5 and 27 MiB of live scratch respectively, including middle and side blocks. Two staggered publications protect the first set of columns and the rest. The next epoch also arrives at step 6 and waits at step 13 before overwriting the ring. This extra handoff avoids depending on CTA-scoped remote releases for global memory ordering. The vector-clock model found zero read, overwrite, exit or barrier violations over 3,907,008 ring reads, even when checking overwrite order with the cluster barriers alone. Removing a publication fence, waiting one step late, or deleting the exit barrier caused violations in the corresponding negative controls.
* **Rejected encodings.** Selecting between X and its complement with sparse metadata can reduce weight popcount, but the prototype needed about 68% more fresh operand bytes. A separate exact groupwise weight shift needs a compensating dot product for every output group. In a random simulation of groups of four through 256 columns, the estimated switching benefit using public pair sensitivities was smaller than the ideal cost of the correction at every group size. Neither scheme was adopted.

The [DeepGEMM Hopper implementation](https://github.com/deepseek-ai/DeepGEMM/blob/main/deep_gemm/include/deep_gemm/impls/sm90_fp8_gemm_1d1d.cuh) motivated the explicit producer register budget. The [DeepSeek-V3 report](https://arxiv.org/pdf/2412.19437#page=14) describes specialized communication warps and limiting cache interference. [Hyperflare](https://github.com/NVIDIA/hyperflare-inference) and [Local Inference Lab](https://local-inference-lab.ai/) motivate preparing layouts and selecting implementations before graph capture. Their Blackwell inference kernels and low-precision formats are outside this solver. These experiments retain all signed products, exact int32 sums, modular bias multiplication and digest ordering.

## Selection before graph capture

The regular 2 × 8 grid is always the control on a device admitting 16-block clusters. The existing 2 × 4 fallback remains available if that probe fails. Each alternative must accept the requested dynamic shared memory and admit seven main clusters. For the dedicated producer, the runtime also checks that the compiler reserved at least the 168 launch registers needed by the redistribution.

The worker makes a disposable model and runs the control over a complete four-grid bundle. It filters each candidate by comparing the entire relevant digest range byte for byte with the control. The worker first tries the product modes, then the projection with the selected product, then lookahead with the selected combination. The first two comparisons use 12,672 units and the last uses 50,688. An unavailable configuration or a digest mismatch excludes a path. A CUDA execution error still fails initialization. Each timing round starts at a different candidate, traverses the list and then traverses it backwards. The worker takes the median of three paired time ratios and keeps the incumbent unless a candidate clears a 0.1% margin. This margin governs a local implementation choice. A leaderboard win requires a separate official measurement.

The new plan is fixed before graph capture. No actual trial seed or output enters selection. Each `tpow_run` still regenerates the entire model, including W5 and any packed W0, and computes every digest in order. Since the harness silences worker stderr, an official result measures the adaptive solver as a whole. It cannot identify the winning specialization in each process.

## Offline verification

[Measured locally] Linux x86-64, Ryzen 7 3700X, NVIDIA GeForce GTX 1070 Ti 8 GB, driver 580.178.04, compute capability 6.1, 180 W limit. Rust 1.97.0 and pinned CUTLASS 3.9.2. The Hopper build uses CUDA 13.4.92. The separate Pascal arithmetic tests use CUDA 12.8. The local GPU cannot run Hopper instructions.

```sh
yukon setup --track h100-nvl
TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
python3 tools/check-repo.py
cuobjdump -sass build/h100-nvl/solver
cuobjdump -res-usage build/h100-nvl/solver
```

Setup, both eight-unit suites, repository checks and the stock bubblewrap and seccomp build passed. The stock run stopped at the expected device mismatch. There is no local H100 NVL score, power, clock, spread or CPU measurement. I also used the offline `-gencode arch=compute_90a,code=sm_90a` command in [the previous experiment](stationary-senders.md).

[Measured locally] These are whole-function disassembly counts for the full main grid, including padding. A WGMMA count in the static code depends on unrolling. It does not measure work per tile.

| Main implementation | Registers per thread | Static instructions | Stack / spills |
|---|---:|---:|---:|
| Ordinary 2 × 8 | 155 | 1,328 | 0 / 0 |
| L1 bypass stores | 155 | 1,328 | 0 / 0 |
| Demote last W passes | 154 | 1,352 | 0 / 0 |
| Unsigned accumulator initialization | 154 | 1,096 | 0 / 0 |
| Dedicated producer | 168 | 1,376 | 0 / 0 |
| Paired 2 × 8 | 154 | 1,264 | 0 / 0 |
| Paired 4 × 4 | 154 | 1,208 | 0 / 0 |
| Projection with commit ordering | 158 | 1,360 | 0 / 0 |
| Projection without the additional wait | 158 | 1,328 | 0 / 0 |
| Register projection | 168 | 1,352 | 0 / 0 |
| Streaming reduction | 158 | 1,368 | 0 / 0 |
| Next embedding, bulk transfers | 164 | 1,736 | 0 / 0 |
| Next embedding, W0 via L1 | 168 | 1,560 | 0 / 0 |

All 55 compiled functions have zero stack and local memory in the linked image. All 42 hidden specializations were checked for tensor instructions, waits, cache operators and unexpected traps. Two failed intermediate builds are worth recording. An implicit accumulator refill default caused one path to use a null pointer. The compiler emitted a trap in place of its products. The refill destination is now explicit, and the disassembly checks reject traps and unexpected tensor instruction counts. The stock compiler also emits generic compute_90 PTX. It rejected unguarded `setmaxnreg`, so that instruction now uses the same architecture guard as the Hopper matrix instructions. The generic PTX compile emits multicast advisories. The linked implementation for this track is sm_90a.

[Measured offline] Source-based host checks against the Rust reference covered 115 units, all six layer outputs and final digests. The startup tests covered 125,000 combinations of drift, ties, device limits and incorrect final bytes. A dispatch simulator exercised 4,505,340 traces across 84 plans, every bundle length from 1 to 50,688, graph and direct launches, invalid ranges, CPU suffix splits and failed output callbacks. An independent input-handoff model checked 143,616 tiles, 2,297,856 transfers and 256 warpgroup interleavings per shape.

[Measured on Pascal] A CUDA component replay with DP4A products and local substitutes for multicast, cache operators and bulk reductions passed 512 public units, 512 boundary cases and a 792-unit final grid ending at unit 2^59 − 1. It checked the projection staging layout, every layer and every digest. A separate input producer test checked the PRG bytes and all 65,536 embedding outputs per unit for 65 samples across the three lookahead grids. These tests do not execute WGMMA, cluster barriers or Hopper's cache policies. The throughput verdict requires ranked validation.

## Compiler and timing checks after integration

I also checked the same hidden kernels with CUDA 12.8.93. Before the final adjustment, its three ordinary lookahead kernels produced C7520 diagnostics. In the 2 × 8 disassembly each of the 34 static `IGMMA` instructions had its own wait. The L1 alternative and the ordinary products were unaffected. A warp sync, a block sync, a named barrier and a shorter K unroll all failed to repair that scheduling. Declaring the new accumulator fragment to the compiler with `warpgroup_fence_operand` before `warpgroup_arrive` lets it keep the two K32 instructions in the same commit group. I retained zero-initialized C++ storage. The first multiply has an explicit zero scale for its old destination.

I kept two additional timing experiments outside the selected paths. An unconditional step-1 refill before the epilogue may block on a late peer. A single `mbarrier.test_wait.parity` partway through the epilogue allowed an opportunistic refill, with the original call used if the slot was busy. The source and destination geometry matched for all 14,224 eligible 2 × 8 block transitions. Under ordinary latencies the event model often issued earlier without changing completion time. With slower activation loads the model favored the later test by about 0.3% of cycles. The gain disappeared with slower peer releases. The extra predicate path increased the main kernel to 164 registers and 1,384 static instructions.

Another prototype split the embedding load among three warpgroups. Each group wrote a private 4 KiB input region and two groups split the weights. This version compiled at 162 registers with no spills and reproduced all 115 host cases. It trades a local rendezvous for extra TMA requests. These simulations and compile results are insufficient to establish a sustained throughput improvement for either alternative.

[Measured offline] With the operand fence, the 2 × 8 bulk path has seven wait sites in both toolchains. Its CUDA 12.8 instruction count fell from 1,952 to 1,768 and its CUDA 13.4 count fell from 1,872 to 1,736. Before adding the independent projection option, all 52 CUDA 12.8 specializations compiled without spills. The check used the same `-gencode` command as above with 12.8.93 as `nvcc`. The two compilers agreed on the static wait count for all 39 hidden specializations in that comparison. The fence changed only the three bulk lookahead instruction streams in the 13.4 build. I also made the descriptor definition available to the legacy embedding build. A separate compilation with `-DTPOW_EMBED_V4=0 -DTPOW_AUX_OVERLAP=0 -DTPOW_SIDE_TOPO=0 -DTPOW_FORCE_PORTABLE_CLUSTER=1 -DTPOW_GRID_GRAPHS=0` passed without spills.

The source-based arithmetic check also passed with randomized permutations and the address and undefined-behavior sanitizers. The first combined sanitizer invocation stopped after the public-seed group. I ran the same instrumented executable on the second group separately and verified all 43 remaining cases. The source expressions used by the arithmetic, dispatch and scheduling tests and the Pascal replay were unchanged by the fence and header edits.

For the extra projection comparison, I enumerated 863,544 reachable local event states without the gate and 885,847 with the gate over 128 tiles. Both models completed without a cycle. The test required warpgroup zero to commit before warpgroup one starts the next multiply at all 127 boundaries in the ordered implementation. This ordering is optional in the other implementation. CUDA 13.4 emitted the slot 4 arrival and wait in both kernels and the slot 5 pair only in the ordered one. Compare timed end-to-end trials with the immediate-initialization control. A lower static instruction count alone is insufficient to promote a kernel.

## Ranked result on 2026-12-18

I submitted commit `64aed40` with `yukon submit --track h100-nvl`. [PR 211](https://github.com/Layr-Labs/tpow.fast/pull/211), submission `1cc6ac0d-8e10-4579-82a4-5e725221597e`, published the same solver tree in `368091ca`. The harness returned **1,248.750 verified effective TOPS**, 74.753% of dense peak. This was below the 1,269.331 promoted score and the run was rejected. All 512 conformance units and all 7,182 audits passed. The runner was an H100 NVL with the track's 400 W power limit. The public metrics omit the driver and compiler versions. Local compilation used CUDA 13.4.92.

The warm-up times were 7.199445 and 7.276761 seconds. The five timed trials took 7.292966, 7.248642, 7.250476, 7.255234 and 7.256093 seconds. Using the full precision from the report, 4,194,304 units times 2,160,066,560 operations divided by the median 7.255233690 seconds gives 1,248.750378 TOPS. The recorded spread was 0.6083%, median SM clock 1,386.48 MHz, median power 355.53 W, maximum temperature 66 °C and maximum CPU use 0.00970 cores. All five trial masks were 0x4.

This is 1.680 TOPS below PR 200 and 3.782 TOPS below the 1,252.532 median of five immediate-start controls. Both gaps fit inside this run's trial spread. There is no evidence here of a speedup over the matched control. The worker's chosen startup plan and hardware cache counters were unavailable, so no individual alternative can be credited or blamed for the result. The follow-up candidate reduces the number of repeated measurements for a given candidate set and requires consistent wins. It has more alternatives, so the total initialization time needs its own measurement.
