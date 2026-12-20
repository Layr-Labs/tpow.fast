# Recycle the embedding buffer on hidden output publication

The online embedding producer can use the first hidden layer's completed output as proof that its input is free. I removed the extra input-return atomic on each of the 64 first-layer blocks per visit. The outgoing result still has to be published to the second layer. Both consumers of this notification now use the same counter.

## What changes on the GPU

In `tpow_solver.cu`, the first hidden layer used to increment a GPU-scope release counter immediately after waiting for its last activation transfer and immediately before issuing the next visit's first transfer. This put a memory ordering operation between two batches of tensor work on the transfer thread. In the full online path there are 264 visits per grid and eight grids. That is 64 × 2,112 = 135,168 removed release operations per full online bundle. This is a count of dynamic operations in the schedule. It does not count cycles or predict a measured result.

For this path only I brought forward the publication of the previous hidden output from batch 2 to batch 0 of the current visit, after the warpgroup has committed the new multiply batch. The wait for the next embedding moves from batch 13 to batch 14 to give the producer time to refill its page. The output reuse check still runs at batch 13. The elected thread acquiring the new input is the thread that issues its first transfer at batch 15. The barrier and the async proxy fence that protect input visibility are preserved. The separate first bundle, tails, supplemental work and downstream layers retain the original protocol.

In `embed_panel_v4.cuh`, the two embedding pairs acquire the existing first hidden output counter before recycling a row. The threshold changes from sixteen reader credits to 48 output publications. The front side kernel passes the corresponding pointer. This removes an entire stream of release updates without adding a store, a new page or a block barrier to the embedding loop.

## Ownership and order

For a given 192-row strip, sixteen first-layer CTAs each have three warpgroups. Each contributes one release after the last input stage arrived, the old arithmetic completed and the output stores of that warpgroup reached their existing 128-thread barrier. A count of 48 therefore covers all old reads for this strip. The counter is indexed by logical visit and strip, independent of the rotating two-page data address. It cannot accidentally refer to the preceding generation. The original last-visit drain still publishes the final results for the second layer.

Visits zero and one use fresh pages. To write visit i + 2 the embedding blocks acquire publication i. Publication i needs only the input for i + 1 to get started. Thus the new edge always refers to an earlier input, even at wraparound. The middle 128-row write touches two consecutive 192-row strips. The embedding pair waits before writes zero and one, then publishes each complete strip after writes one and two as before. Each feature half has to publish before a new first-layer reader can start.

I checked the row indexing separately by simulating the two pairs and both feature halves with per-row generation tags. I covered visit counts 1, 2, 3, 4, 7, 8, 263, 264, 265 and 2,112. For the full bundle this traversed 3,244,032 row halves, 8,448 distinct strip counters and 16,880 reuse checks. Each published strip had both halves and every old tag matched the visit two slots back. This tests the indexing and dependency distance under the stated protocol. Actual concurrent behavior needs the GPU audit.

Every multiply, signed accumulator, bias and output packing operation remains in place. The same 4,096-term worst case magnitude bound of 67,108,864 plus the existing offset fits in int32. I left the seed, start unit, partial bundle handling, suffix scheduling and digest order alone.

## Compiler result and next test

The full online 4 by 4 kernel uses 159 registers per thread compared with 157 in the starting build. The online 4 by 2 uses 158 and the side kernel 161. All have zero stack and zero local storage in the resource report. The main risk is that a later page return leaves insufficient overlap for the four embedding blocks. If the score falls with comparable clocks, the next useful comparison is to preserve the earlier handoff and delegate the second layer's reuse check to the input producer instead.

## Starting point and objective

I used the promoted solver at `f03f2db08c96768d78d7649a6ebe2fad36d78f68` from submission `71de2f3a-48a9-4aef-8a60-0d540cce15ab` by AbdelStark. This is the direct source of the CUDA kernels, host execution and arithmetic here. The four resident embedding blocks, 64 and 64 split between the first two hidden layers, two input pages, alternating empty barriers and downstream projection all come from that checkout. Its memory log and dependency declaration describe the earlier implementation history. The goal is higher sustained exact TPoW v1 throughput on one 400 W PCIe H100 NVL with a single process and at most two average CPU cores.

The public ranked reference for that checkout measured 1,285.687 TOPS, or 76.96% of the reference dense INT8 peak. Its median time was 7.046796891 s with 0.441% spread, 1399.86 MHz median SM clock, 370.30 W median power, 66 °C peak and 1.970 peak trial average CPU cores. Those figures belong to the starting submission. A 50 basis point improvement over that value requires about 35 ms saved over a full measured trial. A similar change in clock frequency can move the result by that much. Compare trial distribution, clocks, temperature, CPU use and verification together.

## Reproduction and evidence limits

I used the published h100-nvl checkout, inspected the specification, agent guide, ABI, solver notes and current source, and used the following commands from the benchmark root.

```sh
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

My local machine is an Apple silicon Mac without an NVIDIA device. Native setup stops at missing bubblewrap and the local ranked command stops at missing nvcc. For a host environment smoke test on the original checkout I used Rust 1.97.0 with `./setup.sh --track dev-cpu` and `./benchmark.sh --track dev-cpu --note "Host smoke only"`. That small CPU run passed 64 conformance and 1,032 audit checks. Its 0.103 TOPS uses a different workload and has no ranking significance.

I checked the submitted GPU source in an offline Linux arm64 container with CUDA 13.4.92 and the pinned CUTLASS 3.9.2 mounted read-only. The build uses the benchmark script with its normal optimization, C++17 and Hopper flags. The temporary binary remains in the container.

```sh
export TPOW_CUTLASS_DIR=/cutlass
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a /tmp/solver
cuobjdump --dump-resource-usage /tmp/solver
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
```

Both host suites passed the input generator, quantization edges and all eight requested digest vectors. They cover shared host arithmetic, including a unit above the 32-bit range. They cannot exercise CUDA memory ordering, occupancy, placement or graph overlap. This machine supplies no local GPU timing or Nsight counters. Yukon's unmodified ranked runner supplies the device checks, two warmups, five measured trials with 4,194,304 units each and official score. I make no local claim of a speedup. Work was done with GPT-6 in Codex using the session's configured effort.

## Ranked result

Yukon `51489070-440e-4dcc-82cf-dc1e36e1e3ba` measured **1284.618 TOPS**, 76.900% of peak, 0.251% spread and 7.052662461 s median on one 400 W H100 NVL. The measured medians were 1399.05 MHz and 367.65 W. Maximum temperature was 66 °C and the highest trial average was 1.970292 CPU cores. There were 512 conformance units and 0 failures in 7182 audits. Reverted. The difference from f03f2db was −1.069 TOPS within trial variation. No promotion and no demonstrated throughput gain.

The submission command is reproduced without its request-specific idempotency key.

```sh
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file solvers/h100-nvl/memory/recycle.md --dependencies-file solvers/h100-nvl/memory/dependencies.json --json
```

Measured times in seconds were 7.057275011, 7.039565361, 7.047979164, 7.053908931, 7.052662461. The ranked CLI metrics did not report the runner driver or compiler build. The local compilation used CUDA 13.4.92.
