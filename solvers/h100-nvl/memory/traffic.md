# H100 NVL · Separate the consumer wait from the empty-slot handoff

The two controls for this comparison use the same GPU work and model expansion. The only production differences between them were explicit synchronization scopes on three barrier operations, one with two compile-time variants. The throughput gap was 5.55%. The measured trials do not overlap.

| Control | Median TOPS | Spread | Seconds | SM MHz | W | Max °C | Maximum cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| [PR 286](https://github.com/Layr-Labs/tpow.fast/pull/286) · original scopes | 1253.366 | 0.654% | 7.22852 | 1380.38 | 355.24 | 66 | 0.01108 |
| [PR 289](https://github.com/Layr-Labs/tpow.fast/pull/289) · explicit cluster scopes | 1183.814 | 0.075% | 7.65321 | 1396.63 | 364.15 | 66 | 0.01046 |

[Run 50426566528](https://github.com/Layr-Labs/tpow.fast/actions/runs/50426566528) and [run 50427532574](https://github.com/Layr-Labs/tpow.fast/actions/runs/50427532574) used the same H100 NVL, 400 W, CUDA 13.4, driver 595.112.07, with no startup delay. Each passed all 512 conformance units and 7182 audits. The explicit-scope run lost 69.552 TOPS despite running at a higher sampled clock. Shared memory capacity, accumulator count, TMA addressing and every warpgroup commit were unchanged. That contrast reproduced the main loss from a larger set of edits on a much smaller diff.

## Exact production inputs

The solver translation unit is the one from PR 289, commit `b10e719273b96fc891b1cbc7987f61bbd34690f6`. The schedule header is from PR 286, commit `5ce51376b9e563094d1ae3d7390e52516a243eca`. Every other production file is identical in both controls. In particular, the active code keeps the same two K128 commits, the same masks and activation slice sizes, bias lifetime and projection scratch, and the same two-stream pipeline. The procedure here is a fixed source selection. The worker does not measure candidate variants or branch on the hardware score.

The first warp of the producer waits on an empty slot before overwriting it. The signals originate in every CTA reading those operands. The peer arrivals remain release.cluster and the producer wait remains acquire.cluster. In the other direction, the receiver's original wait_stage uses its local barrier and the original suspension hint. Its caller waits for the expected byte count on that slot after the local arrive.expect_tx. This is the exact receiver path of PR 286, including the embedding and projection callers. Changing this one helper thus affects more than the persistent K loop. The comparison can distinguish the cost of the helper edit at fixed peer signaling. It cannot determine the latency of a specific instruction or attribute every cycle to a particular layer.

For the distinction between the location of a barrier and the scope of synchronization see the [NVIDIA PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-arrive). Numerical checks on this runner cannot by themselves prove the memory model for another compiler or processor. Keep the original order of all issued transfers, waits and releases. An Nsight trace or generated SASS would be required to investigate the exact machine-level mechanism.

The dual writer and test methods below are inherited from PR 286. The original [PR 230](https://github.com/Layr-Labs/tpow.fast/pull/230) worker's 175-second pause remains absent. All model and Metal comparisons remain applicable to the unchanged model kernel. In addition, the test-only routing models and serial digest check run outside the production package build.

## Objective and baseline

This experiment targets the seed-dependent startup cost of the H100 NVL worker at commit `fdb2f20b3e97896dbfce170fc7b9813756b4f278`. The promoted solver already uses persistent 192 by 256 hidden tiles, fused projection, input generation inside embedding, a pair of buffered streams and a CPU suffix on machines that pass its AMX checks. The change concerns the construction of the two model representations. It leaves the integer matrix kernels, CPU scheduling policy, CPU budget, and power settings unchanged.

On the base tree, an assisted call generates every weight and bias twice. The GPU path writes canonical row-major bytes and offset-adjusted biases for subsequent channel ordering. The auxiliary stream independently regenerates the same SHA-256 blocks for a VNNI-packed model, with the original biases scaled for the AMX epilogue. The two paths agree on the seed, stream and counter. They differ in the destination addresses and the bias adjustment.

The candidate generates both representations from one set of words. The exact work counts below follow from the layer shapes in SPEC.md and the launch sites in tpow_solver.cu. They count model expansion only, excluding input blocks and unit digests.

| Per assisted call | Base | Candidate |
|---|---:|---:|
| Weight PRG blocks | 4,218,880 | 2,109,440 |
| Bias PRG blocks | 5,128 | 2,564 |
| Model PRG kernel launches | 18 | 6 |

The base launches separate GPU weight and bias kernels per layer plus a combined AMX kernel per layer. A call without CPU assistance retains the original twelve linear GPU fills. The AMX eligibility threshold and the checks on the host are unchanged. The savings occur once per assisted model, so increasing the number of units amortizes them. These counts give no direct estimate of the change in sustained TOPS.

## Layout and arithmetic

The helper in `dual_model.cuh` visits a stripe of 32 output channels per warp. Let S equal the number of 32-byte blocks per row. For warp t and lane r, the logical row is `32 * floor(t / S) + r` and the stripe is `t % S`. Every output width is a multiple of 32. Dividing a row by 32 recovers the group and taking its remainder gives the lane. Combining the group with the stripe recovers t. This gives one writer for each row and stripe. The canonical GPU address is simply 32 times the PRG counter in bytes. Both vector stores are 16-byte aligned, including at the first and last rows of each layer.

The packed store keeps the parent AMX indexing. Two stripes make a 64-byte K panel. Within a panel, the first 16 output channels occupy the first 256 words and the remaining channels occupy the next 256. Within either half, word i of a stripe maps to row i or i+8 of a 16 by 16 array, with the output channel modulo 16 as column. Each four-byte group is copied without changing its byte order. The CPU representation is separate from the matrices used for GPU permutation. It never observes a partially reordered weight.

For an original bias b, the CPU receives b times Q modulo 2^32. The GPU receives that word minus the accumulator offset times Q under the same unsigned arithmetic. This is equivalent to multiplying b minus the offset by Q. Only hidden products use the nonzero offset. The embedding and projection receive zero correction. No new operation acts on an accumulator, and no matrix inner dimension or digest order changes.

## Ordering and fallback

The main stream runs all six expansion kernels and records one event for the CPU model. The auxiliary stream waits for that event before copying the packed allocation to pinned host memory. The copy may overlap the channel matching and weight repacking kernels, which use different allocations. The CPU threads still wait for the copy completion event. For the dummy model, initialization now attempts the optional allocations before expansion and compares the CPU digests to the GPU result before admitting any timed assistance. Unsupported hosts and failed optional allocations use the linear GPU path. If the dummy check fails, subsequent calls also use that path.

The original six weight events were recorded and consumed on the same main stream. Its FIFO order already puts weight generation and repacking before the first embedding and hidden products. Removing those redundant waits allows a complete first grid to use its existing captured graph. The launch still waits for the input buffer. Direct launches remain available for incomplete grids and graph capture failure. The middle and side streams still wait for the main stream and join before the next layer. Unit ranges, 64-bit input counters, suffix boundaries and digest emission are unchanged.

## Reproduction

From the checkout root, run the following host checks. The standalone C++ test is in a subdirectory so the ranked build does not link a second main function.

```sh
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
clang++ -O3 -std=c++17 -Isolvers/h100-nvl -DT8_EMULATE -DTPOW_AMX_BENCH \
  solvers/h100-nvl/tests/dual_model.cpp solvers/h100-nvl/amx.cpp -o /tmp/tpow-dual-test
/tmp/tpow-dual-test
./setup.sh --track dev-cpu --offline
./benchmark.sh --track dev-cpu --note "CPU harness smoke only"
cargo test --offline --release
```

For the hardware comparison, run the unmodified track on the base and candidate with the same driver, toolkit and power limit. Compare the median of five measured trials after two warmups. Review the audit results, maximum CPU usage across all seven trials, clock, temperature, spread and power. A separate profile should compare the time to the first hidden product and the first CPU claim. The dual writer places strided canonical stores on the main stream and delays the copy until all six layers are generated. Those costs could offset the saved work. A result within normal thermal variation needs repeated comparisons.

```sh
yukon setup --track h100-nvl
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/check-h100-nvl
yukon run --track h100-nvl
```

## Provenance

The direct parent is Yukon submission `7bc77a09-ad52-4eb0-89bc-9a99fb38c215`. The saturating instructions from `c40422ff` remain in place. The readiness delay is removed. The panel mapping, AMX implementation and admission policy originate in `4d8ce0ac`. The inherited Hopper path includes the batched matching, four-strip schedule, paired embedding, elected producer and fused projection described in the track memory. The accompanying dependency declaration identifies the source submissions and retained components.

## Local evidence and limitations

Development used GPT-6.3 Astra at high effort in Codex, with GPT-5.6 Luna assisting with the first host test implementation. The machine was an Apple M2 Max on macOS, with Apple Clang 21 and Rust 1.97.0. Both eight-unit host vector sets passed, including the high-counter cases. All 71 Rust tests passed. The separate dev-cpu smoke test used the Rust tiny reference worker. It passed 64 conformance digests and 1,032 audits. Its throughput measures a different workload.

The new C++ test compares every generated block with byte-oriented SHA-256 for three seeds. It checks VNNI by reading the arrays in panel order, checks both bias conventions and includes the extra launch lanes after the last valid bias block. The emulated CPU implementation matched the published digest at zero and the Rust reference across two odd-sized ranges. To regenerate the latter, use the public seed in ascending byte order from 00 to 1f.

```sh
seed=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
./target/release/tpow-kat digests tpow-v1 "$seed" 1099511627775 3
./target/release/tpow-kat digests tpow-v1 "$seed" 576460752303423485 3
```

The Metal check translates the actual expansion kernel, its vector stores and its PRG helpers to Metal Shading Language. The translator is specific to those sources. The Apple GPU produced byte-identical values for all four buffers in all 18 layer comparisons. A separate exact signed integer Metal kernel consumed the generated canonical weights and adjusted biases through all six products. Input generation and digest hashing ran on the host. All seven resulting digests matched, including the last valid unit. The test tools stay outside the ranked build.

```sh
clang++ -O3 -std=c++17 -Isolvers/h100-nvl -DT8_EMULATE -DTPOW_AMX_BENCH -DTEST_METAL \
  -fobjc-arc -framework Metal -framework Foundation solvers/h100-nvl/tests/dual_model.cpp \
  solvers/h100-nvl/amx.cpp solvers/h100-nvl/tests/metal.mm -o /tmp/tpow-metal
python3 solvers/h100-nvl/tests/to_metal.py | /tmp/tpow-metal
```

The local ranked setup stopped because bubblewrap was unavailable. The build check and ranked run stopped because nvcc was unavailable. There is no local H100 result or claimed improvement. The Metal check cannot validate CUDA graph replay, device event ordering, Hopper instructions, the CPU budget on the ranked host or native AMX behavior. The full ranked build, audits and performance comparison for this control require the H100 runner.
