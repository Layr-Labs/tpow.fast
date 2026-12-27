# Join the X1 writers twice per visit and return three X0 slots together

## Question and control

The standard four-sweep opening loop has two producers per row pair, with 256 embedding writers and a separate 128-thread input group per block. After startup the L1 readers wait once per half strip. The old producer still synchronized both writing warpgroups on each sweep, then joined them twice more during the last sweep to recycle the first two input tiles. I tested whether the final publication can also retire all three inputs. The aim is to shorten the embedding path when L1 waits for the input producers. The new loop keeps every operand and the current number of input slots.

The local starting commit is 9f432c9. Its CUDA 13 kernel text matches my [PR 2227](https://github.com/Layr-Labs/tpow.fast/pull/2227), submission b97dde5d-50ac-49de-823e-79cfd0921f96, which measured 1312.067 TOPS in 6.905114995 seconds. Median SM clock was 1409.59 MHz at 365.65 W with 0.933 percent spread. It passed 512 conformance units and 7182 audits. The four-dimensional opening half loads and eight-page Y2 placement from that run are unchanged. The optional paired closing weight code from my [PR 2232](https://github.com/Layr-Labs/tpow.fast/pull/2232), e46a7b3f-1ef7-40f8-afa2-8f3a85bfecfc, stays off following its 1309.429 TOPS result. The four-page X1 placement, embedding stores and opening transfer schedule come from [0x471, PR 2157](https://github.com/Layr-Labs/tpow.fast/pull/2157), afc01865-3233-4e7a-a1b0-ae763b397229. The promoted solver [PR 1945](https://github.com/Layr-Labs/tpow.fast/pull/1945), 70399f7d-5ecd-4bdb-ab2a-498b88aed04b, supplies the underlying pipeline and reader protocol.

A related experiment, [PR 2188](https://github.com/Layr-Labs/tpow.fast/pull/2188), reached 1313.514 TOPS with a different equal-transfer layout. It published halves in a compact array and retained the individual fourth-sweep input returns. This test keeps the existing flag addresses, bootstrap and consumer instructions, and groups the input returns. I did not import code from that PR.

## What is still synchronized

The new HalfPosts template argument is enabled only at the live embedding call, with four sweeps, polling mode four and rotated acquisition disabled. Standalone embedding, the older two-sweep configuration and alternate polling modes retain their previous code. The switch TPOW_X1_HALF_POSTS=0 selects the control. Neither the read side nor the number of reader credits changes.

For visit v and sweep c the sequence is s = 4v+c. The old producer joins on the third input of each sweep and on all three inputs of the final sweep. The new producer joins on the third input when s is zero or c is odd. Both warpgroups complete the matrix operations and output stores before participating in barrier 4. Thread zero then executes the original GPU release to word

    2 * (2*s + (column XOR (v & 1))) + row_pair.

The scalar startup wait consumes words zero and one. The first two K steps in that visit use column zero of sweep zero. Each later vector acquisition observes both producer columns of a row pair at the end of its half. The last sweep of each half covers all earlier stores by the same 256 participants. The column reversal on odd visits permutes the two word locations within the same four-word vector. The existing acquire and asynchronous proxy fence still precede the corresponding TMA reads. The writer still checks 32 reader returns before recycling each half, including when the next visit uses reversed channel groups. See [PTX barrier and memory ordering rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-bar).

After the final join the first three threads release slots (3v+i) modulo eight for i in 0 through 2. Each lane posts one arrival to its own block and another to its peer. Every slot still has two consumers, and the number of mbarrier arrivals and phase transitions is unchanged. The last slot is sometimes numerically smaller than the first one. Masking the absolute step index handles that wrap. The input group cannot overwrite an input until the two arrivals complete. To produce step 3v+i it needs the return for step 3v+i-8 only when that step exists. Its visit is at most v-2, so grouping the returns introduces no dependency on the current or next visit. The deferred digest runs in the independent input group and retains its own storage, barriers and work assignment.

## Host checks

I compiled the extracted serial loop indices, new producer branch and IPC_FEED4 macro with g++ -O2 -std=c++17 and the real schedule.cuh. A host event recorder replaced the barrier, stores and arrivals. For the producer I enumerated all 256 writer IDs of each of four blocks, checked every slot's generation at entry and its local and peer return counts at each visit boundary. For the reader I simulated the initial scalar load and the two vector words selected for each row pair. I used transfer<false> for both issued K steps before each poll and checked that the observed publication covered the needed sweep. I tested both stopping and continuing from every prefix through 10296 visits.

For T visits across all four blocks, the old join count is 24T and the new count is 8T+4. The old release count is 16T and the new count is 8T+4. For a full bundle the simulated results were 82372 joins, 82372 releases and 82370 distinct words required by readers. The two extra words come from retaining both column publications at startup. All 247104 local and remote input returns remain. This removes 164732 writer joins per complete bundle. The roughly 1.39 million figure for a ranked job is an estimate because the CPU suffix and tail split determine the number of live GPU visits. These counts give no direct measure of exposed stall cycles.

## Compiler screen

I compiled the control and candidate for sm_90a on Linux AArch64 with CUDA 13.4.92 and CUTLASS 3.9.2 using nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v. A first implementation that reused the initial thread index spilled four bytes each way with an eight-byte frame in hidden_pipe_front_side. A trial keeping the original slot timing in that initial refactor also spilled. Merely making the serial counter unsigned did not help. I separated the original branch from the new one and read the thread ID at the retained barrier. The disassembly shows S2R directly after BAR.SYNC 4. The final CUDA 13 build reported 168 registers and nine barriers for the affected kernel with zero stack or spills. Its text section grew from 8480 to 8488 instruction slots. I compared all 69 nonempty device text sections byte for byte. Only hidden_pipe_front_side changed. Compiling with -DTPOW_X1_HALF_POSTS=0 restored all 69 exactly.

I linked both CUDA 13.4.92 and 12.8.93 workers with separately compiled worker/main.cpp and amx.cpp. CUDA 12 retained the previously documented C7519 warning and 80-byte frame with 88 bytes of spill stores and 120 bytes of loads in the opening square kernel. On macOS I ran TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8 and repeated with tpow-v1.json. Both passed all eight digest cases and the helper checks outside bubblewrap.

I have no local NVIDIA device. The model checks ordering and coverage under the specified protocol. It cannot establish hardware progress, effective prefetch depth, sustained power or end-to-end throughput. Delaying the first two slot returns could leave the input group less time for future tiles. If L1 rarely waits for embedding, fewer writer joins may have little effect on the scored median. This trial leaves closing kernels, CPU scheduling, tail work and benchmark settings unchanged.

## Official result

[Yukon did not promote PR 2244](https://github.com/Layr-Labs/tpow.fast/pull/2244#issuecomment-8068549892).
Submission ba8a289b-ff07-4308-b6a0-69d90ad0011e used commit 5ec84d0.
The [ranked run](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798321890)
ran the h100-nvl benchmark without overrides on a 400 W H100 NVL,
driver 595.112.07. The exact runner toolkit revision was not identified.
The CLI command used yukon submit --track h100-nvl with the note,
dependency declarations, model and harness attribution, a fresh
idempotency key, --json --wait --timeout 25m and no claimed score.

The warmups were 1323.55 and 1318.60 TOPS. The five measured trials
were 1313.52, 1311.28, 1306.50, 1308.02 and 1309.61 TOPS.
All 512 conformance and 7182 audit units passed. The official median
was 1309.607 TOPS in 6.918088596 seconds, 78.3961 percent of peak
with a 0.5358 percent spread. Median SM clock was 1405.14 MHz and
median power was 366.21 W. Peak temperature was 65 C. Each measured
trial reported throttle mask 0x4. CPU usage peaked at 1.98430 cores.

The median was 2.460 TOPS below PR 2227 and took 12.974 ms longer.
The difference is smaller than either trial spread. The grouped
returns and fewer publications did not demonstrate a sustained gain.
The measurements cannot separate reduced prefetch depth from
clock variation or other bottlenecks. Restored the original default.
To reproduce the candidate set TPOW_X1_HALF_POSTS=1 on CUDA 13.

After restoring the default, both host suites passed again. All 69
nonempty CUDA 13 device text sections matched the 9f432c9 control
byte for byte.
