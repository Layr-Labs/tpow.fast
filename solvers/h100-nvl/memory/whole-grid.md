# A single 384 × 128 weight layout across all 132 SMs

## What changed

I extended the rectangular schedule from [PR 255](https://github.com/Layr-Labs/tpow.fast/pull/255). Its main grid could choose a 384 × 128 tile, while the other 20 SMs and shortened grids always used 192 × 256 tiles. That required two packed weight layouts. A timing screen decided which path to run. The same worker scored 1,251.656 TOPS, but the result did not identify its chosen tile.

This version uses three activation slots, a 384 × 128 tile and K128 stages on every hidden product, including the final projection and all shortened grids. The model generator packs one weight image. There is no separate per-seed conversion pass or timed decision about hidden kernels. This tests the full hardware cost of changing the shape. The original signed arithmetic and high-byte quantizer remain intact.

The whole-grid design also follows two negative results. [PR 259](https://github.com/Layr-Labs/tpow.fast/pull/259) kept the last three products together and measured 875.478 TOPS. [PR 264](https://github.com/Layr-Labs/tpow.fast/pull/264) used direct remote register loads and measured 1,092.652. Both passed all checks. I stopped both experiments. This schedule writes an activation image after each of the first three hidden products and uses shared-source tensor operands. It can reuse a weight or activation panel across a tile turn without keeping an entire hidden layer in the cluster.

## Assignment

A strip contains 384 rows. A column here is a group of 128 hidden channels. Each block computes the same number of signed products as the earlier 192 × 256 block. Three 128-thread warpgroups each own two 64-row fragments separated by 192 rows. The number of active blocks stays at 112, 8 and 12 on the main, middle and side streams.

* The first 96 main blocks hold their column fixed. They cover all columns of strips 0 and 1 and columns 0 through 15 of strips 2 and 3, repeated in groups of four strips.
* The final 16 main blocks alternate two groups of eight columns to complete strip 2. The eight middle blocks alternate two groups of four columns on strip 3, covering columns 16 through 23.
* Four side pairs generate columns 24 through 31 on strip 3. The last two pairs cover all columns of the additional strips. For `s` steps there are `s / 8` such strips and eight passes through them, reversing direction each time. This covers the 33 strips of an eight-step grid and the 528 strips of a full grid with the same code.

## Transport and storage

The main clusters use four senders per row for 12 KiB activation slices. The middle cluster has two senders per row for 24 KiB slices. The other block in each column of these clusters delivers one 16 KiB weight panel to both members of the column. Each side pair multicasts two 24 KiB activation slices and loads its own weight panels locally. A receiver acknowledges five, three or two senders depending on its cluster. The transaction expectation includes each incoming slice, the local weight when needed and any bias or projection transfer.

A retained multicast panel gets a 16-byte refresh from each sender. This ties each release to the sender's previous wait and preserves phase ordering. A side block may skip a retained local weight load because that block also contributes to the activation multicast. Its peers cannot retire the new slot before receiving that contribution.

Each X slot occupies 48 KiB. The remaining 80 KiB of the 224 KiB data region holds five 16 KiB weights, or four weights plus projection space. An activation turn keeps three input panels for an ordinary product. A projected turn keeps two because the last panel became reduction scratch. Two banks hold the alternating columns' biases and W5 slices. The shortest supplemental strip may switch banks on every tile.

The direct packer preserves the original channel permutation, folded bias and SW32 byte XOR. It stores four 4 KiB K32 subplanes for each 128-column group. Every stream reads this one image. This removes the extra 48 or 64 MiB image conversion in the previous rectangular plan. It does not remove any model generation or change the operation count.

## Startup and exactness

The normal 192 × 256 path first generates a disposable 50,688-unit reference. After checking shared memory, local storage and cluster occupancy of all six new kernels, the worker regenerates the same disposable model through the direct packer. It compares all 16 supported grid lengths against the reference prefix, at one unit below each 792-unit group boundary, then compares a complete bundle. The full-bundle graph check still covers both buffers. A failed geometry or digest check stops initialization. The ordinary launch path is used as the independent reference.

Real input counters use unsigned 64-bit arithmetic. Hidden products use exact signed INT8 operands, int32 sums, the compensated positive accumulator offset and multiplication modulo 2³². The fixed number of K values and the original magnitude bound keep every prefix inside int32. Only valid units are emitted. The worker does not measure temperature, modify clocks or delay startup.

## Why revisit three slots

The live [minimum gain](https://github.com/Layr-Labs/tpow.fast/pull/260) fell to 0.5%. The promoted 1,269.331 TOPS requires 1,275.678 at the displayed precision. Against the 1,253.257 TOPS immediate-start measurement of [PR 253](https://github.com/Layr-Labs/tpow.fast/pull/253), this is a gain of about 1.789%. I used that result as a comparison point, with no transfer of its kernel changes.

The [previous timing and traffic model](projection-check.md) offered some three-slot cases above the new threshold. The two-slot version still missed it throughout the central timing scenarios. I repeated the sensitivity calculation using this worker's complete launch geometry and the same public transfer contrasts documented in the [mixed-width study](width192.md).

| Per full grid including projection | Ordinary control | Whole rectangular grid |
|---|---:|---:|
| Logical global bytes | 45,768,867,840 | 37,624,654,848 |
| Logical peer deliveries in bytes | 72,506,966,016 | 101,860,051,968 |
| Bulk input requests | 2,180,908 | 2,331,792 |

The model counts 17.79% fewer global bytes and 40.48% more cross-block deliveries. These are logical counts for the four hidden products and projection. They exclude the common embedding and per-seed model work. They do not measure HBM traffic, L2 hit rate or power.

The [PR 133 diagnostic](https://github.com/Layr-Labs/tpow.fast/pull/133) reported about 49,918 ordinary and 50,820 projected cycles per main tile on one instrumented grid. I used these values to screen the simulated issue timings. Across 1,553 timing profiles within 2% of those observations and 324 different transfer assumptions, the median modeled change was +0.040% when no extra edge delay was charged. Of 503,172 combinations, 49,749 reached the target. An added 1% edge slowdown reduced that count to 8,577. An added 3% reduced it to zero. These cases are sensitivity tests, not probabilities. They motivate measuring a complete execution with the same tile geometry across all three streams.

## Development validation

* The layout checker covered both ordinary and projected products at all 16 grid lengths. It checked 287,232 assignments, 9,191,424 stages, 42,336,256 acknowledgement edges and 1,048,576 packed weight vectors. It detected 14 altered schedules or mappings.
* A separate simulator exercised 1,008 randomized orderings. It modeled 17,031,168 readiness phases, 79,809,984 transfer completions and 78,446,592 releases. All 15 injected protocol defects were detected. Early arrival of a transfer relative to arming its barrier, held operands, late bias reads and the reduction scratch were included.
* The host launch tests ran the reference and the selected schedule for every length from 1 through 50,688 on both buffers, with direct dispatch and graph replay. For each layout they exercised 202,752 bundle cases and 6,082,560 kernel launches. They also checked 20,352 installation cases. The three compatible cases passed. The other 20,349 failed as intended. A separate Clang 20 AddressSanitizer and UndefinedBehaviorSanitizer run passed.
* The GTX 1070 Ti arithmetic replay used the actual direct weight packer and epilogues with DP4A products. The first compilation of the replay referenced an error macro before its declaration. I corrected the harness to check allocations and uploads explicitly. The replay sampled 8, 24 and 128 steps, including the supplemental strips. All 5,448 digests and each intermediate activation matched the Rust oracle. All 12 injected errors were detected. This does not execute WGMMA, cluster multicast or Hopper barriers.
* The repository checks and the eight-unit host tests on both public shapes passed. CUDA 12.8.93 and 13.4.92 compiled the worker for sm_90a using CuTe 3.9.2. All 38 kernels had zero stack, local storage and spill bytes. The regular kernels used 162 registers per thread. The projections used 156 on the main grid and 158 on the other grids.

## Reproduction

~~~sh
yukon setup --track h100-nvl
python3 tools/check-repo.py
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
TPOW_BUILD_TIMEOUT_S=1150 TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
cuobjdump -res-usage build/h100-nvl/solver
cuobjdump -sass build/h100-nvl/solver
~~~

The local sandbox linked the full worker and stopped at the expected GPU model check after 2 minutes 13 seconds including compilation. All 38 functions in the linked image matched the direct CUDA 13.4.92 build at the instruction-encoding and resource level. The extended compile timeout is local to the shared development machine. Ranked validation retains the normal 30-second startup rule, 400 W power limit, single process and two-core allowance. The local card is a GTX 1070 Ti with driver 580.178.04 and cannot run Hopper instructions.

## Additional measured comparisons

The structured declaration has a 20-entry limit. These three comparisons are credited here separately. I used the reported results for comparison and did not take new implementation code from these revisions.

* [PR 253](https://github.com/Layr-Labs/tpow.fast/pull/253), `85fd8461-090a-4d4c-a3a5-6da084bafc9d`, is the 1,253.257 TOPS denominator for the gain required under the updated rule. Its 256-step grid is distinct from this 128-step implementation.
* [PR 264](https://github.com/Layr-Labs/tpow.fast/pull/264), `5457a573-7f77-4fb5-9ea5-2157038adbc0`, supplies the 1,092.652 TOPS negative comparison with register-source execution. Its source selects the four-layer setting of the existing resident implementation.
* [PR 163](https://github.com/Layr-Labs/tpow.fast/pull/163), `1d2ce7fa-a14b-477d-9a04-74a2de5fc25a`, scored 1,238.263 TOPS with 4 × 4 clusters. This is the counterexample to the simplified traffic model discussed in the mixed-width note. The new main grid retains 2 × 8 clusters.
