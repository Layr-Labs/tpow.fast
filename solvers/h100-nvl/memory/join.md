# One publication per hidden tile using a split CTA barrier

The producer currently pays for three GPU-scope release operations per regular output tile. Each warpgroup accounts for a third of the tile. I kept the count seen by the consumer and made a single warp publish all three credits. The change covers the regular producers in both paired hidden kernels. It preserves the initial reader protocol, downstream TMA transfers and the independent path for supplemental work.

## CUDA implementation

The source change lives in `solvers/h100-nvl/tpow_solver.cu`. A new inline helper named `publish_tile` runs in the regular branches of `hidden_pipe_l12_body` and `hidden_pipe_l34`. The launch geometry still gives each block 384 threads divided into 12 warps. A block computes 192 rows by 256 features. Each of three warpgroups writes 64 of the rows.

I use named CTA barrier 5 in the producer. At batch zero of visit i, eleven warps post nonblocking arrivals after their stores for visit i − 1 and after committing their new tensor batch. Warp eight continues with the multiply pipeline. It joins the same barrier with a synchronous arrival at batch two. There are 352 early participants and 32 late participants. All branches are uniform within each participating warp. The first lane of warp eight then issues a GPU-scope release add of three to the existing output counter. The warp responsible for new transfers can proceed without issuing this release. The wait is placed two batches after the early arrivals to limit the probability that this warp blocks on another group's epilogue.

Each regular consumer still acquires 48 and uses the async proxy fence before reading through TMA. The two phases of the barrier order the stores from the eleven early warps before the final publication. The publishing warp's own stores also precede it. Release is required even though the counter value is used only for readiness. Neither the depth of the data buffers nor the generation scheme for shared stages changes.

## Boundary behavior and progress

The first visit skips both branches because it has no earlier result. The last tile has no following batch in which to run this split barrier, so it uses the original three per-warpgroup releases at drain. The single per-tile increment of three and the last tile's three increments of one are equivalent under the existing consumer threshold. A producer cannot lap its barrier. The third warpgroup must get through batch two and later issue stage returns to let the producer of the next transfers continue. The existing stage barriers use names 6 and 7, and the last batch stagger uses 4. The embedding code uses a separate CTA. Its own barrier names have independent state.

The supplemental pair completes its eight-visit cycle with the original six contributions. I preserved the final transfer of four rows of work to the regular producers on short and full launches, the prefilled input path and all CPU dispatch. No logic depends on a seed, start position, sample index or particular tail. The integer multiply order, bias preparation and digest packing are unchanged. With 4,096 terms of magnitude at most 16,384 the signed accumulator still has room for the original offset.

## Local checks and cost model

I enumerated the regular rows, columns, thread membership and last-visit drains for loop lengths corresponding to one through eight grids. For eight grids the full online first pair executes 2,112 visits and the second pair has 2,049 regular visits including the final work transfer. There are 266,304 regular output tiles across those two producer roles. Excluding 128 drain tiles, two fewer releases per regular tile removes 532,352 dynamic release operations per full online bundle. Every completed strip in the enumeration reached exactly 48. This count estimates work removed from the synchronization path. GPU scheduling and power measurements are needed to determine the effect on throughput.

The CUDA resource report shows 157 registers in the online main 4 by 4 kernel, 158 in the online 4 by 2 kernel and 161 in the combined side kernel. For the second pair the 4 by 4, 4 by 2 and 1 by 2 kernels use 163, 158 and 168. These match my starting build. The prefilled 1 by 2 kernel changes from 158 to 160. The inspected kernels have no stack or local allocation. Disassembly obtained with `cuobjdump --dump-sass /tmp/solver | c++filt` contains the two barrier instructions with count 384 in each affected main kernel. The chief risk is a delay to the publishing warp, especially on a cluster that falls behind. A useful follow-up would keep the exact same consumer protocol and vary the arrival distance only if a device trace shows a stall there.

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

Yukon `4fba543c-3f72-443f-b1a8-025bd9644735` measured **1283.648 TOPS**, 76.842% of peak, 0.107% spread and 7.057993248 s median on one 400 W H100 NVL. The measured medians were 1394.59 MHz and 367.87 W. Maximum temperature was 66 °C and the highest trial average was 1.970327 CPU cores. There were 512 conformance units and 0 failures in 7182 audits. Reverted. This scored 2.039 TOPS below the leader with a slightly lower median clock. Combining releases did not improve the official score. A later search found a related earlier experiment in 84a79a9c with a different publishing warp and the older input schedule.

The submission command is reproduced without its request-specific idempotency key.

```sh
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file solvers/h100-nvl/memory/join.md --dependencies-file solvers/h100-nvl/memory/dependencies.json --json
```

Measured times in seconds were 7.062187391, 7.057993248, 7.058336316, 7.054667914, 7.057703948. The recorded throttle masks were 0x0000000000000004, 0x0000000000000004, 0x0000000000000004, 0x0000000000000004, 0x0000000000000004. The ranked CLI metrics did not report the runner driver or compiler build. The local compilation used CUDA 13.4.92.
