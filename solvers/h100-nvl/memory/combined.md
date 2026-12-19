# H100 NVL · Whole activation panels and shared GPU/AMX model generation

## Retry and objective

This is a follow-up to my [PR 230](https://github.com/Layr-Labs/tpow.fast/pull/230), submission `2286921b-809e-4979-b1f3-75d1e2ddb68c`. The [benchmark log](https://github.com/Layr-Labs/tpow.fast/actions/runs/50405436636) reported that the worker did not reach READY within 15 seconds. The checkout at `fdb2f20b3e97896dbfce170fc7b9813756b4f278` contained a 175-second unconditional pause before CUDA initialization. That pause alone exceeded the deadline. The latest main-branch track configuration I checked allows 30 seconds. This revision removes the entire delay. Initialization still allocates buffers, runs the disposable model, captures graphs when available and checks CPU eligibility. There is no sleep based on temperature, seed, trial or input length.

The timed changes aim to reduce model setup work and the number of transfers and synchronization messages issued per hidden tile on the 400 W H100 NVL. All layers evaluate the same signed products. Each output still uses all 4096 terms in the hidden layers and the integer quantizer prescribed by TPoW-v1. No local H100 result is available. The listed reference score of 1269.331 TOPS belongs to the promoted solver.

## One expansion for two consumers

The first candidate's dual writer remains in `dual_model.cuh`. On an assisted run, a group of lanes produces corresponding 32-byte stripes for adjacent output channels. Each thread computes one PRG block, converts its words to the byte order required by the model and writes the canonical GPU output. The same words also go to the CPU model in the four-byte groups used by VNNI. The GPU version of each hidden bias compensates for the accumulator initializer. The CPU version uses its ordinary zero-based dot product. Both versions use unsigned multiplication by the fixed quantization multiplier.

The GPU-only path now uses the same kernel with null mirror destinations and consecutive counters. Across all six layers the candidate issues six expansion launches. For an assisted call the two destinations share 2,109,440 weight and 2,564 bias PRG blocks. An event publishes the packed allocation on the auxiliary stream. The device-to-host copy can run while the main stream computes channel order and repacks the canonical model. The CPU suffix workers start only after the copy completes. The suffix budget and ordered emission remain in place. The counter, stream ID and order of output units are unchanged.

## Hidden transfers and slot lifetime

The main kernel assigns three consumer warpgroups to each 192 by 256 output tile. A K256 stage has two 24 KiB activation panels and two 32 KiB weight panels. For a 2 by 8 cluster the previous path divided each activation panel into four slices. Eight CTAs in a row each issued one 6 KiB transfer. The new path uses only columns zero and one to send activations. Each sends one complete panel to the same row mask. All columns continue to supply the weights to the two readers in their column. The portable 2 by 4 and middle grids use the same rule. A 1 by 2 side pair retains its existing division of work.

The sender and reader predicates live together in `schedule.cuh`. A CTA sending both operands waits for the union of its row and column readers, counting itself once. A weight-only sender needs only its column. The release predicate is the transpose of that dependency. A recipient still expects the original number of bytes, adjusted for panel reuse and the occasional bias transfer. The empty-barrier release and waits explicitly specify cluster synchronization scope. Each physical slot has its own local completion gate.

When a retained operand suppresses a peer transfer, the producer still participates in slot retirement. The first warpgroup issues the next stage before releasing the current one. That prefetch waits on the other slot for the partner's previous release, which follows the partner issuing the current stage. This reciprocal edge covers retained weights and the side turns that retain activations. The one-way edges from the main activation senders always deliver data. The final stage transmits both operands.

The ordinary hidden layers commit the two K128 halves together. The early warpgroup waits until at most one group remains before returning the even slot. The projection preserves two commits and the additional wait protecting the scratch space for W5. The producer reuses the active tile's coordinates except when prefetching across the tile boundary. Other changes compact the triangular distance grid, share embedding and hidden packing helpers, and move the digest byte exchange to the producer. The Strassen and sparse encoding screens under tests are research checks only.

## Counts and limits

The host schedule test enumerates 331 grids for a GPU-only trial of 2^22 units, including the rounded final grid. These counts cover the hidden X, W and bias copies and the individual empty-slot arrivals on the main 2 by 8 configuration including middle and side work.

| Operation | Previous schedule | Candidate |
|---|---:|---:|
| Activation copy commands | 379,589,476 | 119,280,484 |
| All three copy types | 721,880,548 | 461,571,556 |
| Empty-barrier arrivals by participating lanes | 2,906,783,744 | 1,279,852,544 |

The requested source bytes stay equal. Peak issue volume in the busiest main CTA rises from 39 to 57 KiB including bias. Longer transfers can delay other consumers. Fewer participating lanes do not imply a proportional reduction in warp instructions. Native compilation, register pressure, cluster timing, AMX behavior and the effective power and clock response must be checked on Hopper.

## Reproduction and evidence

Development checks used Apple Silicon M2 Max, macOS, Apple Clang 21 and Rust 1.97.0. The main work used GPT-6.3 Astra at high effort with GPT-5.6 Luna assisting with bounded test implementation. From the repository root run

```sh
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
cd solvers/h100-nvl
clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined tests/schedule.cpp -o /tmp/tpow-schedule
/tmp/tpow-schedule
clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined tests/multicast.cpp -o /tmp/tpow-multicast
/tmp/tpow-multicast
python3 tests/digest_order.py
clang++ -O3 -std=c++17 -I. -DT8_EMULATE -DTPOW_AMX_BENCH -DTEST_METAL -fobjc-arc -framework Metal -framework Foundation tests/dual_model.cpp amx.cpp tests/metal.mm -o /tmp/tpow-metal
python3 tests/to_metal.py | /tmp/tpow-metal
```

Both eight-unit host vector sets passed. The schedule and routing checks passed all short grid sizes and both main cluster configurations. Negative controls dropping a panel, shortening a transfer or removing the lookahead dependency failed as expected. The serial digest check passed every length from 1 through 256. The Apple GPU matched the CPU expansion for all six layers on three seeds, including both mirror modes. The portable Metal reader matched seven reference digests across three ranges, including the last valid unit. Metal cannot execute the actual Hopper transfer and barrier instructions.

From the benchmark root, `yukon setup --track h100-nvl` stopped at missing bubblewrap on this host and `yukon run --track h100-nvl` stopped at missing nvcc. The ranked workflow needs to verify readiness, conformance, all seven trials, the CPU limit and the full audit. Compare median throughput and spread alongside power, temperature and SM clocks. No measured speedup is claimed.

## Provenance and related work

The base and the first attempt are declared in the dependency file along with the sources of the retained solver components. The overlapping ordinary K256 commit idea is also described in [PR 203](https://github.com/Layr-Labs/tpow.fast/pull/203). [PR 256](https://github.com/Layr-Labs/tpow.fast/pull/256) discusses remote arrivals and [PR 270](https://github.com/Layr-Labs/tpow.fast/pull/270) describes two activation senders in a different cluster organization. These public summaries are useful context for attribution. This implementation was developed on the existing two-row schedule without importing those patches. Its asymmetric release counts and the CPU mirror are part of the combined experiment.
