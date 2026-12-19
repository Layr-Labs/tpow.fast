# H100 NVL · Isolate cluster synchronization scope

The starting point is [PR 286](https://github.com/Layr-Labs/tpow.fast/pull/286), commit `5ce51376b9e563094d1ae3d7390e52516a243eca`. The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50426566528) passed 512 conformance units and 7182 audit units. Median time was 7.22852 s for 1253.366 TOPS. This recovered 5.02% over the balanced [PR 283](https://github.com/Layr-Labs/tpow.fast/pull/283) implementation. Both used the same H100 NVL, 400 W limit, driver 595.112.07, CUDA 13.4 and no deliberate startup idle. Maximum temperature was 66 C in both. The faster control ran at a lower median SM clock and power.

| PR 286 trial | Seconds | TOPS | SM MHz | W | Max °C |
|---|---:|---:|---:|---:|---:|
| 1 | 7.25396 | 1248.97 | 1380.37 | 354.71 | 63 |
| 2 | 7.22208 | 1254.48 | 1388.70 | 354.88 | 65 |
| 3 | 7.22852 | 1253.37 | 1386.85 | 355.24 | 66 |
| 4 | 7.22449 | 1254.06 | 1380.38 | 358.19 | 66 |
| 5 | 7.26961 | 1246.28 | 1374.07 | 356.37 | 66 |

## The isolated change

The comparison brings over the explicit synchronization scopes of PR 283. The producer waits for empty slots with acquire.cluster. Each remote arrival that returns a slot uses release.cluster. The consumer ready wait in schedule.cuh uses acquire.cluster, including the variant with a suspension hint. Its shared callers in the embedding and projection therefore receive that same qualifier. Only these four inline PTX strings change across all production sources. The default configuration uses the ready wait with the suspension hint. The hint and the parity calculation are unchanged.

The memory address space in the PTX instruction and the set of threads covered by its synchronization scope are distinct. See NVIDIA's [mbarrier.arrive reference](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-arrive) and [wait semantics](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-test-wait-mbarrier-try-wait). The producer can target other blocks in its cluster. The broader synchronization scope was introduced alongside a previous change in activation routing. Those changes were never measured separately on this control. This experiment strengthens the explicit scope on the original schedule to see if the throughput loss follows that edit.

The worker still uses all original transfer requests, reader masks, arrival counts, one-stage lookahead and launch ordering. There are no additional barriers or changes to the number or order of tensor products. The two K128 commits, weight reuse and epilogue are unchanged. The distinction can matter on every K stage if compiled code differs or additional ordering is enforced. No particular SASS instruction or stall can be inferred from aggregate throughput. A successful audit checks outputs for the sampled run and is not a proof of synchronization behavior on all architectures.

The model writer, fallback, input preparation and rationale below are inherited from PR 286. Both sides preserve the original dual expansion from [PR 230](https://github.com/Layr-Labs/tpow.fast/pull/230) and drop its 175-second delay. The host route models cover the scheduling experiments separately and are outside the ranked build. The only new production changes are inline assembly, which needs the official Hopper run to check it. In addition to the model tests below the host schedule and serial digest checks cover every supported batch length and digest tails 1 through 256.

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
