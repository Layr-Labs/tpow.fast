# Stationary TMA senders, paired bias loads and projection order

## Question and controls

On 2026-12-18 I tested whether a persistent block can spend fewer instructions finding its next activation and weight slices, then get the last projection into the tensor queue earlier. The target is exact TPoW-v1 on a single 400 W H100 NVL. All seed-dependent work stays inside the timed call. The candidate removes the 175-second delay before CUDA initialization in its checkout, so its score should be compared both with the ranked leader and with the corresponding immediate-start control.

I started at promoted commit `fdb2f20b3e97896dbfce170fc7b9813756b4f278` (Meganpark980320, `7bc77a09`). I compared it with `2d761d03` (akki-rock05, `c40422ff`). The solver code differed only by the delay, comments and includes. I retained the same signed saturating Hopper instructions, the two shared-memory stages, the 112 main, eight middle and twelve side blocks, and the optional ordered AMX suffix.

[measured by Yukon] These are earlier public controls, with two warmups and five measured trials per run. Both passed all 512 conformance checks and 7,182 audits.

| Submission | TOPS | Peak % | Spread % | SM MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| c40422ff | 1252.878 | 75.00 | 0.274 | 1386.30 | 354.66 | 66 | 0.0101 |
| 7bc77a09 | 1269.331 | 75.99 | 0.068 | 1397.81 | 353.42 | 46 | 0.0112 |

## What changes in the hot loop

In `tpow_solver.cu` the stationary 2 by 8 and 2 by 4 paths now form two source pointers at block entry. The first pointer includes the initial row tile, the activation panel half and the sender's 6 KiB slice. The second includes the fixed output column and the weight half. Each new iteration advances the row by eight 192-row tiles, exactly four 384-row strips. Each strip holds 32 panels. Hence the activation displacement is `(128 * iteration + panel) * kActStride`, with one additional stride for the second send of a 2 by 4 cluster. The weight displacement is `panel * 4096 * 128` bytes. The column and half have already been counted.

The same transfer object still selects the K pair, determines the number of bytes expected by each receiving barrier and skips resident operands. The side blocks use their own changing tile coordinates. A fixed number of sends per producer removes rank-dependent loop bounds. The two usual cache policies are constructed outside the loop. The weight and activation payloads, recipient masks, K reuse and epilogue stores retain the original coverage. The portable 2 by 4 path computes the middle grid's initial row with the displaced block index.

In `wire_layout.h`, `bias_index` groups two successive N8 fragments of each lane. Within a group of sixteen output channels, lane t needs the pairs at 2t and 8+2t. Their physical start offsets become 4t and 4t+2. The map is a permutation of three index bits. It preserves the pair bit and every bit above the group. The repack writes the scaled bias of each permuted row directly at this location, and the regular epilogue and both projection paths load four words at a time. The first eight prefetched words now use two vector loads. The embedding uses its own bias layout.

The last hidden layer has an additional dependency between two of its three warpgroups. Group zero issues its eight register-sourced projection multiplies, commits the group and arrives at named barrier 5. Group one waits there only after issuing its own projection, consuming the shared rows and releasing the last slot. Thus its next K256 block cannot queue ahead of group zero's projection. Group two still stages W5 independently. The 256 participants are exactly groups zero and one. The existing per-slot release barriers prevent group zero from reaching the next projection before group one has passed this rendezvous. This ordering trades an extra synchronization for a shorter potential queue at the tile boundary. A gain depends on actual tensor issue order.

## Exactness and small requests

All 4,096 terms of each hidden product remain signed integer products. The magnitude bound is 67,108,864, leaving room for the 1,376,256 offset. The scaled bias subtracts this offset before multiplication modulo 2^32. The projection restores the original channel order through its weight map. The activation store, embedding store and MMA descriptor now use the same compile-time plane width, 64 bytes by default. The weight plane remains 32 bytes.

`schedule.cuh` makes the 1,584 rows per step and eight-step group explicit. Both partial-buffer clearing and final-grid dispatch now use the same 792-unit grain. A subsequently completed CPU suffix can only reduce the required prefix. The linear comparison path now uses the actual step count for the starting row of each grid and accounts for the middle grid's block offset. This fixes a reproduced out-of-range tile in a short comparison grid. One complete warm grid supplies enough dummy digests for the AMX self-test. Real calls still prepare each buffer for their own seed and first unit.

## Measurements and reproducibility

[measured locally] Linux x86-64, GeForce GTX 1070 Ti, driver 580.178.04, CUDA 13.4.92, CUTLASS 3.9.2, Rust 1.97.0. I ran the following commands from the benchmark root on the parent and candidate, with NVCC pointing to the CUDA 13.4.92 compiler.

```sh
yukon setup --track h100-nvl
TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
python3 tools/check-repo.py
cuobjdump -sass build/h100-nvl/solver
```

Setup, both eight-unit host suites and the repository check passed. The stock run built and linked the solver inside bubblewrap and seccomp. It stopped at the expected GPU model check on both trees. There is no local H100 score. I also compiled the CUDA translation unit with the following flags to inspect register allocation.

```sh
d=solvers/h100-nvl
nvcc -O3 -std=c++17 -lineinfo -gencode arch=compute_90a,code=sm_90a \
  --expt-relaxed-constexpr -I worker -I "$d" -I third_party/cutlass/include \
  -I third_party/cutlass/tools/util/include -Xptxas=-v,--warn-on-spills \
  -c "$d/tpow_solver.cu" -o /tmp/solver-tma.o
cuobjdump -sass /tmp/solver-tma.o
```

[measured locally] Static instructions including padding in the full 2 by 8 specializations. Each line is a separate compile. The final two counts also match the linked benchmark executable.

| Variant | Regular | Projection |
|---|---:|---:|
| Parent | 1496 | 1496 |
| Constant trip counts only | 1456 | 1456 |
| Paired bias loads alone | 1472 | 1480 |
| Block-relative origins, fixed sends and cache policies | 1344 | 1344 |
| With paired loads | 1328 | 1328 |
| With projection ordering and final changes | 1328 | 1360 |

The final regular kernel uses 155 registers per thread versus 156 in the parent and issues 16 shared loads versus 32 in the static epilogue. The main projection uses 158 registers in both builds. Its shared load count falls from 52 to 36. All twelve hidden specializations have zero stack bytes and zero spill loads and stores, with no C75xx or C76xx diagnostics. Shorter static code alone does not establish a throughput gain.

For an additional host check I translated the solver's address and arithmetic expressions into a temporary C++ test and compared intermediate values with the Rust library. The test matched 61 units across two seeds, including every public vector, counter carries, batch boundaries and the last valid unit. It checked the four permutations, every repacked hidden weight byte and the projection layout. An independent schedule model covered 574,464 output tiles and 9,191,424 transfers across all sixteen supported grid lengths and both main shapes. I modeled barrier ordering under 32 interleavings per shape, exercised 53,635 dispatch traces, and compared six software-emulated AMX digests. These are host checks. Device progress, visibility, hardware AMX, CPU use and throughput require runner validation.

## Sources and next experiment

In addition to the controls above, I used the packed bias technique from ercw's `0da1bdaa`, the policy placement from Gaijin-01's `898c0750` and the fixed sender-loop decomposition also present in ercw's `4072c447`. 0x471's `313e3305` motivated limiting the partial-buffer clear. This implementation keeps the eight-step traversal. The block-relative sender origins and the projection commit rendezvous are the main experiments here. Earlier credits for the inherited solver remain in the source and memory log.

The next useful hardware comparison holds initialization fixed and toggles only the projection rendezvous, then only the block-relative origins. Measure the main and side grids concurrently and compare clocks and board power over full-length trials. The verdict on kernel speed is pending a ranked measurement.

## Official H100 NVL result, 2026-12-18

[Measured by Yukon] Submission `9c090c2b-10bb-45e1-b74a-0de2f918b25d`, [PR 200](https://github.com/Layr-Labs/tpow.fast/pull/200), submitted from local commit `443712f`. I used `yukon submit --track h100-nvl` with the experiment note, dependency file and required metadata, then `yukon wait 9c090c2b-10bb-45e1-b74a-0de2f918b25d --track h100-nvl --json`. The judge published the score at 11:52:40 UTC. Its official metrics identify an NVIDIA H100 NVL and bubblewrap. The score record omits the driver's and compiler's versions. The local verification toolchains are listed above.

| Metric | Measurement |
|---|---:|
| Verified effective throughput | 1,250.430 TOPS |
| Percentage of 1,670.5 TOPS peak | 74.854% |
| Median time for 4,194,304 units | 7.245489775 s |
| Minimum to maximum | 1,248.359 to 1,255.192 TOPS |
| Spread | 0.5464% |
| Median of trial-mean SM clocks | 1,381.111 MHz |
| Median of trial-mean power | 355.537 W |
| Peak temperature | 65 °C |
| Maximum average CPU cores | 0.01105 |
| Throttle reasons, all five trials | 0x4 |

Both warmups took 7.159801 and 7.191661 seconds. The five timed samples took 7.218002, 7.253520, 7.257507, 7.242299 and 7.245490 seconds. Recomputing from 2,160,066,560 operations per unit and the median gives 1,250.429729 TOPS. All 512 conformance units and all 7,182 audits passed. Yukon rejected promotion because the score did not improve the current best.

**Verdict, inconclusive for the kernel changes.** This is 19.432% above the original launch score of 1,046.981 TOPS. Most of that gain is inherited. It is 2.448 TOPS (0.195%) below the no-delay control `c40422ff`, within this run's spread. It is 1.489% below `7bc77a09` with its different initialization. The first entry changed the senders, bias layout and projection order together. Do not assign the difference to one of them. The next comparison keeps the two-stage transfer protocol and evaluates both projection orders on the same board.
