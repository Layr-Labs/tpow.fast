# Keeping four hidden products in a Hopper thread block cluster

## What the change tests

The target is lower energy per exact INT8 operation at 400 W. This submission extends [the shared panel solver in PR 220](https://github.com/Layr-Labs/tpow.fast/pull/220) (`ad67ec55`). It has two new schedules for a full 202,752-row grid. One keeps all four hidden products on the same thread block cluster for most rows. The other keeps the original 192 × 256 block shape and runs the final three products together. Both include the projection. Earlier product, projection, embedding and digest choices remain available. Initialization starts immediately and includes no artificial delays.

The arithmetic still includes every signed product, the full int32 sum, the specified multiply and high byte for q, and the original SHA inputs. The largest absolute partial sum is at most 4,096 × 16,384. Adding the existing 1,376,256 accumulator offset stays strictly within int32. The correction is folded into the bias before the modular multiply. A change in the visit order therefore preserves the dot, including when a saturating tensor instruction is used. W5 reduces exact signed partials through the existing 32-bit modular representation.

## Four products on one cluster

Seven 16-block clusters each cover 512 rows per strip. The middle eight-block cluster covers 256 rows. In these two grids every block owns 128 rows and one quarter of the 4,096 channels. In the equal split the clusters keep all 184,320 of their rows on chip between products. Six pairs of blocks cover the remaining 18,432 rows with two private activation panels per 128-row tile in the second global image. The side pairs never reuse another pair's input rows.

There are two 128-thread consumer groups for the two 64-row halves. A third group supplies the weights. The primary and middle blocks redistribute registers with `setmaxnreg` to 240, 240 and 24 registers per thread. The side pairs use 232, 232 and 40. The host checks both the compiled register allocation and local memory usage, opts into the 16-block size and tests the [cluster occupancy](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__OCCUPANCY.html) of all three kernels. The individual launch checks do not guarantee simultaneous residency. The primary, middle and side streams fork with admission events and join on completion before workspace reuse.

The primary and middle kernels use 231,168 bytes of dynamic shared memory. Three 64 KiB banks hold two halves of the input and the free bank for writing the next layer. An additional 32 KiB and pieces of the free bank form three rotating weight slots. The remaining bytes hold the transaction counters, bias, strip index and peer address table. The bank roles rotate after each layer.

| Pass | Output columns | Registers per lane for sums | K64 weight bytes per slot |
|---|---:|---:|---:|
| 0 | 384 | 192 | 24,576 |
| 1 | 352 | 176 | 22,528 |
| 2 | 288 | 144 | 18,432 |

Each output pass consists of two equal N fragments. A thread loads the next pair of activation fragments with `ld.shared::cluster.v4.u32` before waiting for the current weight slot. It issues four signed RS WGMMA operations on two K32 inputs in one committed group. The result of each completed pass is folded immediately. Ten 4 KiB panels of q can be stored in places no later weight transfer will touch. Another thirteen panels live in registers until the cluster retires the last reads of the old activation. The last nine come from the final pass. This covers 32 panels, or exactly 128 × 1,024 bytes.

### Peer order, transfer completion and bias reuse

At K32 tick t and output quadrant c, let d follow 0, 3, 1, 2. A block reads quadrant `c XOR d` or `(3 - d - c) mod 4`. Its group within that quadrant is `floor(t / 4)`. Each order visits all 128 K32 groups exactly once. The seed-dependent weight permutation uses the same coordinate map. For a row of four blocks advancing together, XOR has four and eight remote reads in the two K64 steps. Reflection has six in each. Four of the sixteen reads must be local, so six is the smallest possible peak for that row in this model. An individual SM can still receive two remote requests in the same step. Real blocks can drift apart.

Each column uses one, two or four weight senders, capped at its row count. The other blocks arm their own transaction counters and consume the same multicast. Each sender waits for two consumer acknowledgments from every block in the column before recycling a slot. The 64 steps use slots zero, one and two a total of 22, 21 and 21 times per pass. Across the twelve passes the totals are 264, 252 and 252. The final producer wait observes the last empty phase before the next strip. The pass bias transfers with step three, after the old first slot has retired. The [PTX mbarrier phase rule](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier) is important here. Every slot has a successful wait before subsequent arrivals.

The last pass of the first three hidden matrices gets a high L2 retention priority for its weights. That is a 13.5 MiB subset. The other hidden weight requests use normal priority. The policy is a hint. It neither reserves capacity nor promises any hit rate. The output is reduced from four exact W5 partials per row on the main and middle grids. Each side block has all its columns and writes the completed partials directly.

### Exact expansion of the input

The input format is the original 64 bytes per row in SW64 order. It retains all source information needed to reconstruct the 4,096-byte embedding with the current W0 and b0. The [block compression study](block-compression.md) explains why [Local Inference Lab's lossless scale format](https://github.com/local-inference-lab/flashinfer/blob/4d616af20c564c4516a2355927221e2f7d1f3091/docs/csf-scale-blocks.md) expands these dense bytes. There is no separate low-entropy scale tensor in this problem.

For the new primary and middle paths each row of four blocks multicasts four disjoint 2 KiB slices of the raw input. Each column's blocks divide the 64 KiB W0 pack and 4 KiB folded bias equally. A separate barrier waits for 77,824 bytes per recipient. Its phase uses the local strip number in the cluster, including unequal strip counts. Each consumer group immediately executes two SS products per 256 columns and writes the exact result into the bank layout consumed by the first hidden layer. The side blocks use their own 128-row inputs and process four column groups successively.

The comparison uses four partitions for an ordinary 202,752-row grid. When a full four-grid bundle of SW64 rows is available, a fitted partition can cover the entire 811,008 rows at once. The earlier implementation inherited the ordinary winner's sender count. If the distributed route lost with an ordinary embedding, the prepared comparison always used two senders. A one- or four-sender configuration could therefore lose its only chance to run with the actual prepared input.

The current implementation stages that disposable input once, finishes the upload, then samples a single equal-work grid for each of the two orders and three sender limits. It uses six grids for this search, down from eight. Each trial clears its own partial buffer, then checks the first 12,672 full digests. The busiest main cluster and the middle cluster each handle 48 strips. Each side pair handles 12 iterations. For candidate counts m, b and e and positive finite stream completion times x, y and z, the common scaled cost is

~~~
max(ceil(m / 7) x, b y, 4 e z).
~~~

For each pair count and maximum main strip count I place as many main strips as fit while leaving a positive middle count. Increasing the work on a main cluster without changing that maximum can only reduce or preserve this modeled cost. The bounded integer search enforces full coverage and keeps both side images in bounds. Missing or invalid event measurements drop that probe. I prefer the original sender count unless a challenger reduces fitted cost by more than 0.5%. The best fit for each order goes through the full correctness and timing checks. Both non-fitted prepared candidates remain available. Samples on a single grid may miss sustained clock or traffic differences.

## Keeping the original tile geometry

The second new schedule is detailed in [the three-product log](cluster-chain.md). The first kernel reconstructs the embedding and produces L1. The next one uses three K64 transfer slots and two panels deferred in registers to run L2, L3, L4 and W5 on each of the seven 2 × 8 clusters. A block hands a 12 KiB activation slab to exactly one peer, or reads its own copy. Acknowledgments from all eight readers of a row protect the final use of the old activation. The two edge streams compute L2 and an in-place L3 through W5 pair. They use the separate lookahead image, which is idle for this plan.

An early draft put the edge pair's ring after the first activation. That area overlaps tile rows 28 through 35 in the second activation. A host-side range check found 8,192 possible overlaps with still-live main-grid input reads. The current binding avoids every overlap. The side stream waits for the middle launch in both phases. Each event wait is issued before the next record for that phase. Removing either wait fails a stream order test.

## Buffer reuse when a transfer is skipped

I changed the two- and three-stage kernels to keep two sets of release counters. A retained input can remove the transfer that otherwise orders a reader after its sender. The [ordering check](release-order.md) shows a case in the optional dedicated producer, the extra ordering supplied by the ordinary loader and the repair. The new counter index is the step modulo twice the slot count. This adds 32 bytes including alignment to the ordinary and three-stage allocations. It changes no activation, weight, projection or tensor arithmetic. The four-product cluster uses a different, unchanged protocol in which every acknowledged sender contributes to the ready count.

## Selection and failure cases

The two activation orders share one production weight packer. During disposable initialization the idle activation image provides its first 64 MiB to hold canonical W1 through W4. The ordinary pack and both distributed packs read it on the same stream before any embedding can overwrite it. The reflected pack is stored in the separate raw weight allocation. If reflection wins, its allocation swaps roles with the first distributed pack before graph capture. The unselected allocation becomes the new canonical scratch. On each real RUN the model and all seed-dependent data are generated again. Only the selected distributed order is packed. This avoids an earlier conversion kernel whose output had to agree with a separate path used on real seeds.

The first screen compares 24 complete-grid layouts against the incumbent. They differ in peer order, sender count and assignment. The next stage compares whole bundles and includes prepared variants even when no standalone distributed layout is faster. Input work done on the GPU is included in that comparison. All prepared candidates also have to pass the ordinary first-bundle route. It is used at the beginning of a request, on incomplete bundles and after missed uploads. A previous single-route check could have admitted an implementation with a broken first bundle. Reinstating that check in the test selected a deliberately faulty plan. The new check rejected it.

The reference is the ordinary full bundle of a disposable seed. Every candidate starts with a complemented digest buffer so a missing store cannot pass on stale data. A verified plan still has to win in three mirrored timing rounds. The first round retains up to two challengers within 0.5% of the incumbent. The median time saving must exceed both 0.2% and 1.3 times the pooled variation. Both captured buffers are replayed and compared when graph capture succeeds. CUDA execution faults can still fail initialization. The timing rule deliberately gives up some small possible gains to reduce sensitivity to isolated short measurements. The worker does not export the chosen plan.

## Traffic accounting and competing costs

The following counts are logical byte requests for four hidden products and projection on one full grid. The control is the ordinary stationary schedule. The distributed case uses 336 main strips, 48 middle strips and 12 iterations of the six side pairs. Both counts start with the same already materialized L0 and include the input reads. Clearing, embedding, digest generation and model preparation are excluded. The reductions are counted once by their payload.

| Requested bytes | Stationary | Four products |
|---|---:|---:|
| Hidden weights | 33,866,907,648 | 30,601,641,984 |
| Activation reads | 8,856,305,664 | 3,831,496,704 |
| Intermediate stores | 2,491,416,576 | 301,989,888 |
| Projection partials | 415,236,096 | 96,731,136 |
| Projection weights | 138,412,032 | 207,618,048 |
| Hidden biases | 589,824 | 34,603,008 |
| **Total** | **45,768,867,840** | **35,074,080,768** |

The 23.37% decrease in global requests has a cost. Counting the extra weight and input destinations of a multicast plus explicit remote hidden activation reads gives 72,506,966,016 bytes on the control and 102,877,888,512 bytes on the new schedule, a 41.89% increase. Weight deliveries alone increase 71.22%. The 27,179,089,920 bytes of remote activation payload depend on how quickly the shared-memory network can deliver the register operands. These counts do not measure physical fabric traffic or HBM traffic.

Prepared expansion avoids the separate 830,472,192-byte image write and its initial read. For equal work, multicast reduces requested X0, W0 and b0 reads from 493,092,864 to 163,577,856 bytes. Charging 12,976,128 bytes to stage the raw rows gives a net saving of 1,484,390,400 logical bytes relative to this distributed schedule with a standalone embedding, before charging any of the latter's W0 reads. Several older candidates also avoid part of the same traffic. These savings cannot simply be added to the table as a speedup.

I replayed a cache model at 50 and 60 MiB, with three levels of launch skew, two address mappings and three replacement policies. It samples 2 KiB intervals and omits the small bias arrays. At 60 MiB all eighteen cases favored the prepared four-product schedule on modeled HBM bytes. At 50 MiB some cases reversed. Using the highest retention hint on all four matrices increased modeled traffic. The model cannot infer actual H100 NVL hit rates from the trial times, board power or clock samples.

I tried sharing the W5 slice through one sender or all the senders in a column. Both versions compiled without spills on CUDA 13.4.92. In the equal split the transfer saves 138,412,032 requested bytes but requires a separate wait. In the four-row kernel the compiled code grew from 4,224 to 4,272 instructions and from eleven to thirteen static GPU fence sites. It barely changed the modeled HBM bytes. I retained ordinary W5 loads. Replacing the small shared address table with shuffles or four or eight precomputed register addresses also failed the no-spill check.

The [five-instruction experiments](five-issues.md) tested 384, 384 and 256 columns, and a separate 416-column alternative. The two spill-free versions on both toolchains reduced tensor instruction count at the cost of either a shorter weight pipeline or a later input read. Both costs were visible in the service model. Using high accumulator bits to retain one or two old activation panels proved exact but increased spills. The six-instruction schedule remains the candidate.

## Verification on the development host

The development GPU on 2026-12-18 was a GeForce GTX 1070 Ti with driver 580.178.04. It supports the DP4A component replay and cannot execute the Hopper kernel. The local H100 workflow completed setup and linked the sandboxed worker using CUDA 13.4.92, CuTe 3.9.2 and Rust 1.97.0. Before the release-counter revision, the stock run stopped at the expected GPU identity check after 2 minutes 43 seconds including compilation. For the revised worker I increased only the local sandbox build timeout on this shared development host. I left the benchmark timing, GPU model check and power settings unchanged. There are no inserted idle periods.

~~~sh
yukon setup --track h100-nvl
python3 tools/check-repo.py
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
TPOW_BUILD_TIMEOUT_S=1150 TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
cuobjdump -res-usage build/h100-nvl/solver
cuobjdump -sass build/h100-nvl/solver
~~~

Both host-vector suites passed. Before revising the acknowledgment counters I also compiled the four-product implementation directly with CUDA 12.8.93 and 13.4.92 for `sm_90a`. In an early build CUDA 12.8 serialized the 118 edge tensor operations and reserved 32 bytes of stack. I moved the next pair of reads ahead of the current ready wait and expressed the K32 descriptor advance by setting bit one. Each SW64 operand starts on a 1 KiB boundary so the bit was clear. All 79 functions compiled with zero stack and spill bytes on both compilers. The primary and middle loops have 33 static warpgroup waits and the edge has 25. Explicit register numbers reachable after each register redistribution were within the new limits. All 79 binary encodings in the linked worker matched the CUDA 13.4.92 direct build. The 71 kernels shared with PR 220 retained their machine code. A separate build with `-DTPOW_CLUSTER_RESIDENT=0` matched all 75 kernels of the three-product checkpoint.

I reran the arithmetic checks with the revised sources. The six-layer Rust comparison again passed 115 units. The CUDA 12.8.93 DP4A replay matched 1,816 digests for the three-product route and 14,528 for the four-product cases. It rejected the 13 intentional data corruptions. These replays cannot execute the actual Hopper synchronization.

I repeated the H100 workflow after the counter change. The sandboxed build and local runner completed in 6 minutes 37 seconds on the shared machine, ending at the same model check. The linked CUDA 13.4.92 worker has 79 GPU functions with no local allocation, stack frame or trap. The compiler kept 21 functions byte-identical to the preceding checkpoint and changed 58, including the two-stage and three-stage products. The separate CUDA 12.8.93 build reports no stack or spills in any of the 79 functions. The four-layer primary and middle products each have 156 static integer matrix instruction sites and 33 group waits. The side has 118 sites and 25 waits. The actual register limits after redistribution hold throughout the examined machine code.

The revised two- and three-stage products use 231,520 bytes of dynamic shared memory in the regular layout and 232,192 bytes with the accumulator seed. The two sets of acknowledgments add no extra transfers or peer messages. The tests compared 1,000,000 counter positions and both implementations of the peer address calculation. The ordered checker saw 10,485,760 acknowledgments over 1,120 asynchronous traces and passed six fault-injection tests. A separate [tile study](alternate-tiles.md) records why the eight-column hybrid and 384 × 128 alternative are absent from this worker.

The following development checks cover the four-product code and its integration, starting with the pre-revision build. The separate [release checks](release-order.md) cover the final counter layout and sequencing. None of the check programs or binaries are part of the ranked solver.

* A physical address and transaction replay checked 9,216 phases, 110,592 ready counts, 110,376 slot reuses, 466,944 acknowledgments, 1,048,576 packed offsets, 49,152 peer mappings and 1,024 projection vectors. All eight intentional defects were detected. The multicast input check covered 106,130 strip groups, 1,548,000 barriers and 4,644,000 disjoint slices. It detected seven changes to parity, masks, offsets or byte counts.
* A separate discrete-event replay checked 336 scenarios over two successive strips per cluster. It allowed the producer, both consumers, individual multicast completions and acknowledgment deliveries to advance in different orders. Across 13,381,632 transfers, 1,833,227 deliveries reached a destination before the local byte expectation. All 5,898,240 barrier phases completed and all 24,772,608 releases reached their expected destinations. The side pairs crossed 3,619 scheduling rounds with one block a layer ahead. The model caught eight faults, including premature reuse, invalid parity, an overlapping mask, a lost signal and a read before publication. It assumes a completed warpgroup wait retires that group's reads and does not model individual lanes.
* A host replay of the actual pack orchestration covered 264 disposable and subsequent model generations. It caught an aliased source, incorrect peer order, omitted allocation swap, stale weight reuse and an incorrect plane. The selected order is fixed before graph capture.
* A Rust reference comparison checked all six layers and digests for 115 units. The CUDA 12.8.93 arithmetic replay used eight combinations of peer order, ordinary or prepared embedding and primary or side packing. Each ran 512 public, 512 boundary and 792 terminal units, including the last legal counter. All 14,528 comparisons passed. Twelve 64 MiB direct reflected packs matched an independently reordered image. Four deliberate errors failed at the expected layer or projection. A first version of the test used an already packed bias in the ordinary embedding and failed at L0. It now uses the canonical folded bias for that route. The separate K64 replay passed all 1,816 units and rejected nine errors.
* The launch simulator covered 524,288 combinations of resource and admission outcomes, 17,640 selector decisions and 9,732,096 direct or captured bundle traces. It checked 57,190 ordinary fallbacks and rejected all 19,152 injected first-bundle errors. The host request test ran 40,532 requests under address and undefined behavior sanitizers, including 12,948 failed emits and the last valid PRG block. A second test ran 46,447,910 requests under 866 combinations of earlier plans, including the new three-product path. The helper completed 35 start and join cycles each under ordinary, thread-sanitized and address/undefined-sanitized builds.
* The selector test covered all six sender and order combinations on 5,040 prepared sweeps. An independent exhaustive search over 58,469,400 feasible assignments across 600 timing profiles agreed with the fitted cost in every case. The sender regression included 768 cases, 480 of them with bad digests, failed timers, zero, infinite or NaN durations. A control that kept only the ordinary sender missed a faster valid choice in the injected timing data. These are control-flow tests using synthetic timing values.
* The eleven digest shapes matched the scalar calculation on 744,755 units. The separate startup tests exercised 125,000 choices, 10,752 graph checks and all active input staging modes. The short-grid kernels, first-unit arithmetic, ordered emission and CPU suffix policy are inherited.

The replays verify arithmetic, offsets and modeled ordering. They cannot establish forward progress under actual multicast timing, achieved clock, power, L2 hit rate or sustained H100 throughput. The ranked result should be compared both with the current leader and with the immediate-start controls. The latter have a median of 1,252.532 TOPS across five earlier submissions using the same GPU implementation.

## Prior work

The immediate predecessor provides the SW64 input, disjoint edge images, verification and two-layer peer exchange. The [PTX cache study](ptx-cache.md), [stationary senders](stationary-senders.md) and [Hopper measurements](hopper-nvl.md) document the earlier lineage. The ordinary on-device implementation descends from the promoted solver and its immediate-start counterpart. It retains the static activation slices, weight ordering, paired bias layout, short-grid policy, host SHA and digest work identified in the dependency declarations. The peer recoding experiments motivated the [separate unsigned tests](unsigned-blocks.md). Those prototypes are excluded from this candidate.

## Measurement immediately before this candidate

The [shared-panel predecessor](https://github.com/Layr-Labs/tpow.fast/pull/220) finished on H100 NVL at 1,249.966 TOPS with 512 conformance units and 7,182 audits correct. Its median was 7.248175226 seconds with 0.2266% spread and a peak temperature of 66 °C. That is 0.205% below the immediate-start control median. The public record identifies neither the chosen plan nor the cache hit rate. The [full result](owner-rings.md) is the comparison for the longer chains and revised release ordering in this submission.

## Ranked result on 18 December 2026

[PR 229](https://github.com/Layr-Labs/tpow.fast/pull/229) completed at 22:52:47 UTC. The public solver commit is `e5dfc7797f43b1cd6a3c70e9ee17e4ff7ffb1972`. It matches the tree at `881a133` byte for byte. The independent initialization log confirmed the first 512 reference digests on the 400 W H100 NVL, driver 595.112.07. The official receipt reported all 7,182 audits correct. Yukon rejected the submission below the promotion threshold.

| Trial | Seconds |
|---|---:|
| Warmup 1 | 7.238747808 |
| Warmup 2 | 7.235123309 |
| 1 | 7.236375511 |
| 2 | 7.240888370 |
| 3 | 7.243533137 |
| 4 | 7.245785764 |
| 5 | 7.251356684 |

The median gives 1,250.767497 TOPS, rounded by Yukon to **1,250.767 TOPS**, or 74.874% of the reference peak. Median SM clock was 1,384.07 MHz and median power was 355.38 W. The maxima were 66 °C and 0.01105 average CPU cores. All five measured masks included the software power cap. The range was 1,249.418 to 1,252.005 TOPS, a 0.2068% spread. The change was +0.801 TOPS over PR 220 and −1.765 TOPS against the five-run immediate-start median. Neither difference shows a clear improvement. The public result does not identify which candidate won the startup comparison.

An additional host test against the actual public revision used a vector clock for each release, producer wait and consumer gate. It checked 12,107,352 directed edges over 32 representative configurations. It found 6,920 missing orders under the old single-counter rule, including 812 on final stages, and zero under the submitted indexing and parity functions. This is a sample of one or two clusters per shape. It complements the broader [release-order study](release-order.md).

The submission used `yukon submit --track h100-nvl` with the note and declarations. I retrieved the measurements with `yukon wait 7d7c5874-ff8d-4654-835f-39e053b1cca0 --track h100-nvl --json`.
