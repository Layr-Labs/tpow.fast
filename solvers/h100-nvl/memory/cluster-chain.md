# Three hidden products in one Hopper cluster

## Scope and hypothesis

This experiment follows the [two-layer exchange](owner-rings.md) of [ad67ec55](https://github.com/Layr-Labs/tpow.fast/pull/220). The control runs the four hidden products separately. Each intermediate on the 112 main blocks contains 896 × 192 × 4,096 bytes, or 672 MiB. The aim is to eliminate the global writes and later reads of three of these intermediates. Each product still evaluates the full signed INT8 dot and folds exactly the same bias and offset. The multiply, quantization and final SHA inputs are unchanged. Lower global traffic can help the 400 W power limit only if it pays for the shared-memory traffic, additional releases and any lost issue cycles.

## Keeping the activations local

For complete grids with prepared raw rows, the first kernel expands L0 in the cluster and writes the result of L1 to global memory. The second kernel applies L2, L3, L4 and the projection. Unprepared complete grids can generate L0 and L1 separately and use the same second kernel. A short grid still uses the general signed path.

[wave_layout.h](../wave_layout.h) assigns a 192 × 256 tile to each block in a 2 × 8 cluster. In one cluster row each block produces 256 columns twice. The row now owns all 4,096 columns. The next product consumes those outputs in 64 K64 steps. Each source sends a 12 KiB activation slab to a single destination with `cp.async.bulk.shared::cluster.shared::cta`. Direct reads skip the peer copy. For a global input, eight senders multicast chunks of 2, 2, 2, 2, 1, 1, 1 and 1 KiB. These chunks fit into three separate 4 KiB regions of the existing SW64 image. Two senders multicast the two 8 KiB halves of each weight panel.

[wave.cuh](../wave.cuh) keeps the input and two successive outputs in 231,520 bytes of dynamic shared memory. The previous low half must stay live while a block writes its next low half. The two versions share a 12 KiB panel. A thread holds two 16-byte vectors for this panel across the second column group. After the last reader acknowledges the old image, 384 threads publish the saved values.

| Shared region | Size | Purpose |
|---|---:|---|
| Three transfer slots | 84 KiB | 12 KiB of X and 16 KiB of W per slot |
| Common panel | 12 KiB | First K64 group of the low half |
| Two alternating regions | 72 KiB | Remaining three K64 groups of the old and new low halves |
| Upper half | 48 KiB | Reused after consumption of the previous image |
| Projection | 8 KiB | W5 for the current column group |
| Counters and biases | 2,144 bytes | Three ready counters, six release counters, two bias banks, two more barriers and alignment |

The [two sets of release counters](release-order.md) use the absolute step across tile boundaries. The stage number and ready parity advance through the tile boundary. For global step k they are k modulo 3 and floor(k / 3) modulo 2. Warpgroup zero issues the transfer for k+2 after committing the products at k. Warpgroup two releases an even step only after issuing the odd step and retiring the older group. Each empty signal still includes all nine row or column contributors. The eight readers of a cluster row separately acknowledge the last ready stage of an odd iteration. A writer waits for that acknowledgment and the whole local block before overwriting the old upper half and the common panel. A proxy fence and block barrier precede the next reads. The first two activation requests at a layer change are local. Only the weights can be requested before publication.

The head borrows 24 KiB of a 28 KiB slot. This includes part of W. All three groups have to finish reading the final slot before any of them writes the reduction. Each group waits for the reduction to finish reading before releasing it. The fixed W5 position remains outside the rotating slots.

## Input and edge grids

[stem.cuh](../stem.cuh) uses the same K64 pipeline. The first logical slot of each new row reads X directly from local storage. Its retired X region can therefore receive 192 × 64 raw bytes. Both W0 panels and their biases stay resident. The second column pass interchanges steps 0–2 with 61–63. Those pairs have matching slot indices across tile boundaries. This retains three X slabs when changing columns and three W slabs when changing rows. A transfer with zero payload must still advance the ready barrier. The address checker counted 21,168 such arrivals. The K64 transitions retain fewer W1 bytes than the previous two K128 stages. This offsets the reduction in W0 reads. The main reason to test this path is transfer overlap.

The middle and side streams cover tile rows 896–959 and 960–1,055. Each runs L2 followed by its existing in-place L3 and L4 pair. Their exclusive workspace is important. An early draft used the first activation image for the pairs. The eight ring rows after that image alias rows 28–35 of the second image while the main grid can still read them. An independent address test found 8,192 potentially overlapping main-grid reads. There is no ordering between these streams until their joins. The corrected path requires the separately allocated lookahead image, which this plan never uses for lookahead. Both the address check and a host dispatch test reject the original assignment. The new path also needs W2 through W4 and all their biases to be contiguous. W1 through W4 now share one allocation for each type.

## Alternatives and test evidence

These are development measurements on 2026-12-18. The local GPU is a GeForce GTX 1070 Ti, compute capability 6.1, driver 580.178.04. It cannot run Hopper TMA, WGMMA or thread-block clusters. None of these tests gives an H100 score, spread, power or clock measurement.

* A three-stage K128 pair retained half its intermediate in shared memory and half in an L2 ring. Its six-step unroll used 159 registers. A three-step unroll spilled 16 bytes and produced C7518. The address check covered 917,504 stages and rejected seven injected faults. The K64 four-slot pair kept the whole intermediate locally and passed 1,835,008 stage checks. Both layouts passed 1,816-digest arithmetic replays. The initial four-slot test passed separate weight allocations to a function expecting a pair and failed at L2. Using the solver's actual contiguous pair fixed the test.
* A K64 chain of two, three or four hidden products passed 1,835,008, 2,752,512 and 3,670,016 stage checks respectively. All nine injected errors failed. At depth three the main grid transfers 19,730,006,016 activation bytes between peers. Its two deferred output panels account for 176,160,768 bytes per grid. A separate input pass checked 917,504 stages and seven injected errors. The edge check covered all 2,560 output tiles, 40,960 K256 steps, 856 W reuses and 4,224 X reuses. All five corruptions were detected.
* I screened the schedules in an event simulator. A transfer model without a per-SM bandwidth limit was too optimistic for remote copies. A second version used separate ingress and egress service with rates of 16, 20 and 21 bytes per SM cycle. [Wang's H200 microbenchmark](https://seanzw.github.io/posts/gpu_dsm_bw/) measured 21.18 bytes per cycle per SM on a 16-block ring. That is a comparison point for the model. The actual NVL service rate is unknown. Moving the issue after the commit helped the shorter transfers in the model. The old K256 schedule has a different balance and retains its prior issue order.
* A cache sensitivity test crossed three amounts of timing skew, two addressing policies, three replacement rules and two cache sizes. The three-product finish with direct input reduced modeled HBM traffic against the separate products in all 18 cases at 60 MiB. At 50 MiB some cases regressed. Keeping all four hidden matrices hot at once exposed substantially more weight misses on this same 192 × 256 schedule. I dropped that version.
* Sending only the notifications needed by the next destination cut the number of modeled arrivals by 67.45% for the input kernel and 45.37% for the final chain. Reusing the three slot counters for changing recipients left gaps in the proof of ordering. A separate set of 32 counters covered the maximum lag of 28 steps and the three-step reuse distance. I checked the phase rule from the [PTX specification](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier). Cluster-scope acquire and release added four static GPU fences and four extra invalidation sites to the final kernel. The other versions increased register pressure or did little in the ordinary timing cases. I kept the original nine-way release.
* The selected two-step unroll compiled for CUDA 13.4.92 and 12.8.93. All 75 functions in the three-product worker had zero stack and local memory. The final chain used 165 registers, the input used 157 and the two edge kernels used 155 and 154. The 71 existing functions retained byte-identical instruction encodings in the CUDA 13.4.92 sandboxed build. A six-step input unroll spilled eight bytes. Removing the bias preload in a separate six-step four-product test spilled 24 bytes.
* The Rust comparison checked the public digests, all six layer outputs for 115 units on two seeds, bias folding, model packing and head addresses for each possible final slot. A separate CUDA 12.8.93 DP4A replay on the GTX 1070 Ti checked the input and final chain together for 1,816 units, including the final legal counter. All nine corruptions caused mismatches. This replay substitutes explicit transfers and DP4A arithmetic for the Hopper communication and matrix instructions.
* Host simulation covered 46,447,910 calls under 866 combinations, including every possible bundle length, graph replay, invalid ranges, failed emits and late host inputs. It checked the new final chain and both edge paths on 312,104 complete grids. Of these, 193,544 used prepared rows and 118,560 used ordinary inputs. A separate simulation exercised 125,000 startup choices. The selection rule uses exact checks on disposable inputs followed by mirrored timings.

## Local workflow

The full command used a longer build timeout under CPU contention. The solver flags, workload, audit settings and trial limits stayed fixed. Setup and the sandboxed build passed. The local benchmark stopped at the expected GPU model check.

~~~sh
yukon setup --track h100-nvl
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
TPOW_BUILD_TIMEOUT_S=1650 TPOW_BUILD_SANDBOX=required taskset -c 4,6,9,10,12,13 yukon run --track h100-nvl
cuobjdump -sass build/h100-nvl/solver
cuobjdump -res-usage build/h100-nvl/solver
~~~
