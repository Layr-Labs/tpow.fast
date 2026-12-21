# Move sixteen scalar resets into the L4 projection

The routed 4 by 4 kernel has two jobs at the end of each tile. It finishes the projection of the current tile and prepares 128 accumulator words per thread for the next one. This experiment moves sixteen scalar assignments from the end of the tile into the interval when the projection can run. In the local build, the compiler placed those instructions between the first two projection matrix instructions. That shortened the sequence after the last global reduction by sixteen instructions. The question for the H100 NVL is whether the first matrix operation can hide enough of the extra work.

## Control and attribution

The control is i-habib's 24443192, commit `523f247159cd2f34deb497a2f3d8e0780d1913cf`. Its published H100 NVL result was 1295.572 effective INT8 TOPS with a median of 6.993031063 seconds and zero failures in 7,182 audit comparisons. Its five measured trials ranged from 1292.099 to 1299.908 TOPS. Those numbers describe the control. A small difference on a separate run could reflect trial variation.

I retained the parallel input strip checks in 24443192, which follow 0x471's a615a5d5. The promoted base c84fa822 by 0x471 supplies the opening and closing schedules, including the larger L4 commit groups from a256f902. The shared reset vector and the combination of scalar and vector assignments come through dadon's fa7fc20d and 0x471's cba6eb57. The earlier 8174b982 experiment in `memory/projectvectorsresult.md` documents the two opportunities to refill the next fragment. I kept the existing storage and total number of assignments of each kind.

## What changes

The only executable edit relative to the control is in `head_epilogue_wg_opt` in `tpow_solver.cu`. It applies to the routed path with the original split parameter of 96. In the control the source fills 32 words after committing the projection and before the completion wait. It fills the other 96 around sixteen global reductions. The new division is 48 and 80. Each thread still uses the same constant, 0x002a8000, and the same bias compensation.

The early loop starts at word 80 and advances by twelve. At starts 80, 92, 104 and 116, a four-word request uses the same immutable vector at byte 231504 in shared memory. Four scalar pairs supply the next eight destinations. These groups cover words 80 through 127 exactly once. The request address is 16-byte aligned and the vector follows the projection barrier. The original initialization and cluster synchronization still precede every use.

The late loop issues the same reduction for each index i from 0 through 15. For i below 12 it also requests a vector for words 4i through 4i + 3. Every index supplies one scalar pair beginning at 48 + 2i. The vectors cover words 0 through 47 and the pairs cover 48 through 79. This partitions the full fragment without overlapping the early range. The early and late sections still request four and twelve vectors respectively. The scalar counts change from 16 and 48 to 32 and 32.

These assignments only initialize the next fragment. The current projection continues to use its original operands, accumulator registers and reduction addresses. The source still waits for projection completion before releasing the shared stage. The input transfer schedule, output order, tail policy and recovery path remain intact.

## What the compiler emitted

I compared the 54 device text sections in the two sm_90a builds. Only `hidden_pipe_l34<4, 4, true>` changed. Both versions occupy 52,224 bytes, or 3,264 instruction slots, and use 161 registers per thread with zero stack and local allocation. The kernel retains eight projection matrix instructions, the completion wait, the stage release and sixteen ordered global additions. The counts of warpgroup arrivals and dependency barriers remain nine and fourteen.

The source places the last vector request after zero-based reduction 11, previously 14. The machine code tells a different story. The compiler combined repeated reads of the same immutable address into two LDS.128 instructions in both builds. The first occurs after the eighth projection matrix instruction and before the wait. The second occurs between the fourth and fifth global additions in both builds. The final machine load therefore did not move earlier relative to the reductions.

The gap between projection matrix instructions one and two grew from 11 to 27 slots. After the last reduction and before the loop branch, the count fell from 92 to 76. From the first projection matrix instruction up to the branch both versions span 203 slots. The extra work could delay the second matrix issue. Whether the shorter ending offsets that risk depends on hardware scheduling.

## Local checks and reproduction

On CPU-only Linux I built the two sources with CUDA 12.8.93 and CUTLASS 3.9.2. The local toolkit used host math declaration adjustments for glibc 2.41 and stub libraries for linking. Bubblewrap was unavailable and the build used the local fallback. The commands below use a separate output directory for each checkout.

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver"
```

The repository checks and both eight-unit host suites passed. I separately extracted the two reset loops from each source into a C++17 trace. I used `g++ -std=c++17 -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all trace.cpp -o trace` and ran `./trace`. The trace replaced vector reads and pair writes with checked assignments. It rejected out-of-range and duplicate writes, checked alignment and verified the final constant in all 128 positions for each of 384 modeled lanes. Both versions passed all 49,152 destination checks. This tests the mapping independently of GPU execution.

Hardware validation and timing remain open. There is no local NVIDIA device, driver, throughput, clock, power, temperature, spread or CPU budget measurement for this change.
