# H100 NVL judge comparisons starting 20 December 2026

I used the promoted f7d06cb worker as the original control. Each ranked run uses the unmodified h100-nvl profile. Local host verification uses the shared header and both vector suites with eight digests each in an offline ARM64 Linux container. The local CUDA compiler targets sm_90a. The actual benchmark is built separately by the judge. When hardware testing is limited to the judge, the candidate has no local benchmark score. Candidate and prior worker scores are separate observations.

```sh
src=solvers/h100-nvl
TPOW_HOST_CXX=1 bash tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a /tmp/solver
cuobjdump --dump-resource-usage /tmp/solver
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file solvers/h100-nvl/memory/submission-note.md --dependencies-file solvers/h100-nvl/memory/submission-dependencies.json --json --idempotency-key "$unique_request_id"
```

The request ID is a fresh UUID per distinct upload. For the actual benchmark use the source, public note and dependency declaration from the corresponding submission. Host tests used unchanged common files when only the kernel changed.

## sn2

20 December. This is the sn2 worker from g16 in [the EPYC 9654 comparisons](epyc9654-dec20.md). The source hash 27ed2aae3edb64f16a1898c9366e4ab612203175b923dc171283c736d8805c41 matched the sm_90a build. I ran both host suites again and both passed. The supplemental work for the final pair now reverses the column traversal every other row to retain its final two weight stages across the row boundary. All three large boundary streams and both 2097152-unit worker runs matched. Relative to the previous ranked candidate, the two differences of +1.146 and -0.033 TOPS were inconclusive. The comparison against the unchanged promoted solver was positive in both orders. The full ranked comparison will determine whether this saves time beyond the shorter test.

[c71f625a on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50663813378) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1273.767 TOPS (76.251% of dense peak). Measured trials in order were 1272.932, 1271.889, 1274.407, 1273.767, 1274.386. Spread 0.198%, median SM 1401.75 MHz, median board power 353.68 W, maximum temperature 66 C and maximum CPU 1.9473 cores. Gate temperatures 43, 48, 51, 54, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. Reverted the change. The full run was 0.815 TOPS below d4c09c09. Comparable gate temperatures and lower clocks limit what can be inferred from this one comparison.

## hot34

I returned to 04e7c838 to isolate the effect of cache retention. The main and supplemental exchange buffers have 7.5 MiB of storage and the paired kernel processes a single weight layer per GPU partition. I tested giving the stores and the following multicast transfers higher L2 retention priority, aiming to reduce writeback traffic. A version for both pairs (keep8) compiled with a 40-byte stack in the L12 two-block kernel, so I reverted that part before timing. Hot34 restricts the policy to L3 producer stores and L4 consumer loads. It changes no indices or arithmetic. The two local host suites passed for both variants. On CUDA 13.4.92 the hot34 build used 168/156/163 registers in L34 and 159/156/160 in L12, measured in 1x2, 4x2 and 4x4 order. None of the six specializations allocated a stack frame. The candidate has no pre-submission GPU result.

[3304c926 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50664818321) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1274.868 TOPS (76.317% of dense peak). Measured trials in order were 1275.455, 1275.978, 1274.805, 1274.868, 1273.988. Spread 0.156%, median SM 1409.81 MHz, median board power 353.37 W, maximum temperature 66 C and maximum CPU 1.9700 cores. Gate temperatures 45, 49, 53, 55, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. The cache hint did not beat the default policy control at 1277.696. Reverted.

## even22

I changed the transfer assignment in the four by four clusters. Each block supplies a complete panel of one operand to four recipients. A block that supplies activations no longer sends a weight panel in the same stage. I shortened the compiler unroll factor for the first three layers while keeping the number of iterations fixed. The output layout and the projection are inherited from 04e7c838.

I enumerated the 324 combinations of sending and receiving ranks across the three cluster shapes. Each recipient gets each of the two activation and two weight panels once in a fresh stage. Each release count agrees with the number of consumers. There are 64 release messages per square cluster per stage, down from 88. The compiled paired kernels have no stack frames and I found no local loads or stores in their machine code.

The sm_90a build with CUDA 13.4.92 used 165/157/164 registers for L34 and 157/156/157 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The earlier even0 version used an eight-byte stack in the main first pair. The reduced unroll factor on the paired layout removes that stack. I also compiled the shorter loops alone as ul23. Its main L12 specialization used 1480 static instructions against 1776 in 04e7c838. With the revised assignment I measured 1464 static instructions. These counts include setup and the epilogue. They do not indicate the dynamic instruction count.

Reducing the communication count leaves the number of transferred data bytes unchanged. Fewer independent copies could also increase the time spent waiting for the final panel.

[042031e8 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50665487854) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1270.090 TOPS (76.031% of dense peak). Measured trials in order were 1273.086, 1270.090, 1269.974, 1270.196, 1269.554. Spread 0.278%, median SM 1410.19 MHz, median board power 354.53 W, maximum temperature 66 C and maximum CPU 1.9698 cores. Gate temperatures 44, 49, 53, 55, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. The change lost 7.606 TOPS against the earlier 04e7c838 run. The median SM clock differed by less than 2 MHz. Reverted the square-cluster transfer change.

## solo23

I coalesced the notifications that publish the intermediate rows in both pairs. A single warp waits for writes from the block and its first lane reports completion once. The other warps can move on after arriving. The receiver counts now match the number of producing blocks. I kept the consumer release in a separate warp and the final row layout from 04e7c838. The first three layers use a two step compiler unroll factor.

I checked the counter changes at startup, in the steady loop and at the last iteration. An independent enumeration of 12865 row counters over main and supplemental loop lengths found the expected counts, including the shorter supplemental path. The primary loops use 16 contributions per row. The supplemental loops use two per completed group. The host compilation also produced no local loads or stores in the six paired kernels.

The sm_90a build with CUDA 13.4.92 used 165/157/165 registers for L34 and 155/156/157 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

In a separate compile I put all 384 threads through a synchronizing barrier instead. That form also compiled with zero stack and used 1464 static instructions in the main L12 specialization. Here the nonwaiting arrivals increase that to 1528 but allow the other eleven warps to continue.

Fewer reductions should reduce contention on the ready counter. Waiting for one block at a time can also delay the first notification and extend a stall on the consuming side.

[c635d8b1 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50666274882) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1275.776 TOPS (76.371% of dense peak). Measured trials in order were 1272.255, 1275.855, 1277.164, 1275.776, 1275.327. Spread 0.385%, median SM 1410.56 MHz, median board power 353.49 W, maximum temperature 66 C and maximum CPU 1.9707 cores. Gate temperatures 40, 45, 49, 52, 54, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. This was 0.391 TOPS below the frontier and 1.920 below 04e7c838. Its last four measured trials were all above 1275, so I kept this as a comparison point for further combinations.

## set42

I used the same device code as in my earlier 3304c926. The change is in host initialization. The worker requests space for frequently reused data, capped by the device capability. Two concurrent layers use 32 MiB of weights and the active exchange buffers have 7.5 MiB. The request allows a small margin above those sizes. The original memory access pattern is valid with any granted size.

I recompiled the earlier worker and this candidate in the same environment. I hashed the encoded instructions of each paired kernel from the two disassemblies. All six pairs matched and all six reported the same register and stack counts. The changed path runs before graph creation and the first input. A rejected reservation leaves the original memory accesses intact.

The sm_90a build with CUDA 13.4.92 used 168/156/163 registers for L34 and 159/156/160 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The host requests up to 42 MiB using cudaLimitPersistingL2CacheSize. This run is intended to isolate that request with fixed device code. The API behavior is described in the [CUDA guide](https://docs.nvidia.com/cuda/cuda-programming-guide/04-special-topics/l2-cache-control.html).

The cache request is a performance hint. It can leave the original capacity unchanged or reduce room for other useful lines. The device driver can choose the actual size.

[af17aba0 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50667398300) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1247.456 TOPS (74.676% of dense peak). Measured trials in order were 1245.985, 1246.660, 1248.160, 1248.295, 1247.456. Spread 0.185%, median SM 1401.48 MHz, median board power 355.93 W, maximum temperature 66 C and maximum CPU 1.9704 cores. Gate temperatures 42, 47, 51, 54, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. Lost 27.412 TOPS versus 3304c926. All five measured trials were below 1249. The six paired kernel encodings matched locally. The score per MHz decreased too, so the clock difference alone cannot explain this loss. Reverted the explicit 42 MiB reservation.

## duo64

I combined two final projection contributions into one integer update. A bounded shift prevents carry from the lower member into its neighbor. I undo it in the final bias and restore channel order in both readers. I also separated the secondary buffers, changed the retry path and gave each pair its own counters as described in 0946b140. My version spreads the reset across digest blocks and retains my main row ordering.

I compared 131072 individual 4096 term dot products and their output bytes with independent paired updates, including both signed byte extremes and shuffled arrival orders. They matched. I checked every possible alignment adjustment and enumerated the reset for all 792 block counts in the current grid range. Each vector was cleared exactly once. The six paired kernels still have zero stack frames.

The sm_90a build with CUDA 13.4.92 used 168/158/165 registers for L34 and 159/158/160 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

For each channel from 256 signed bytes, the partial is between -4161536 and 4194304. Adding 4194304 to the low half bounds the sum over sixteen updates by 2^27. Addition of the high word therefore remains independent modulo 2^32. The reader takes 16 times the shift times Q_MUL off the folded bias of each even channel, with unsigned wraparound. The fallback and full tiles use the same indexing. A variant starting the matrix instruction from the shifted value instead of adding the offset afterwards used 3272 static instructions in L34 main instead of 3264. The earlier control had 3248. The post-add version is used with the new buffer placement. The combined main L34 path uses 3272 instructions, including eleven static REDG instructions compared with nineteen on the original layout.

I verified all 2097152 possible alignment adjustments and 640 activation intervals. The two counter slices have a stride of 16992 words. The cooperative clear touches 8496 aligned vectors. The public comparison 0946b140 scored 1277.010 on run 50667080379. I could not infer an individual effect from its combined changes. Its median power and clock were 355.52 W and 1406.77 MHz. The disassembly here still contains MEMBAR instructions, including those associated with the release operations.

The combined update halves the number of projection reductions while writing the same number of bytes. Wider operations and the cost of rearranging the final results can offset that saving. I have no separate device timings for the changes in this build.

I validated the archive for duo64 with a dry run only and carried these changes into thin64 for device testing. There is no independent device score for duo64.

## thin64

I combined two final projection contributions into one integer update. A bounded shift prevents carry from the lower member into its neighbor. I undo it in the final bias and restore channel order in both readers. I also separated the secondary buffers, changed the retry path and gave each pair its own counters as described in 0946b140. My version spreads the reset across digest blocks and retains my main row ordering. For a short final grid the main path and the side path have separate bounds so this uses the original padding exactly.

I compared 131072 individual 4096 term dot products and their output bytes with independent paired updates, including both signed byte extremes and shuffled arrival orders. They matched. I checked every possible alignment adjustment and enumerated the reset for all 792 block counts in the current grid range. Each vector was cleared exactly once. The six paired kernels still have zero stack frames. The work bounds were checked across 101376 lengths.

The sm_90a build with CUDA 13.4.92 used 168/158/165 registers for L34 and 161/158/160 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The separate bound on the side path allows every complete supplemental tile to be included without rounding a host step count up to a multiple of four. There are eight 192-row tiles per step on the main path and one per four steps on the side. I enumerated 11088 short lengths using the new path. I checked 3859176 logical row assignments across 1009 distinct shapes of the paired computation including leading full grids. The constant loop bounds for full groups still enable the extra main row group. I also compiled this schedule with individual 32-bit reductions as a control. Both variants compiled with the same paired register and stack counts.

The combined update halves the number of projection reductions while writing the same number of bytes. Wider operations and the cost of rearranging the final results can offset that saving. I have no separate device timings for the changes in this build.

[76032e66 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50668088096) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1275.537 TOPS (76.357% of dense peak). Measured trials in order were 1279.223, 1277.109, 1275.537, 1275.234, 1274.964. Spread 0.334%, median SM 1407.38 MHz, median board power 355.10 W, maximum temperature 66 C and maximum CPU 1.9710 cores. Gate temperatures 44, 49, 53, 55, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. The official run verified the paired integer reduction and shorter path, with 1279.223 in the first measured trial. It finished 0.630 TOPS below the promoted score. Kept as a control for the next register and launch comparison.

## rm64

I changed the mix of instructions used to reset the accumulator registers after each tile. The new version preserves repeated shared reads in the generated code. I also included the final weight layout work in the existing graph. Its input dependency is waited on by the consuming stream before graph launch. The computational order and the reduction layout remain those of 76032e66.

I checked that every register in the next accumulator is initialized exactly once for both ordinary and final tiles. In the compiled four by four kernels the static instruction counts fell from 1776 to 1712 for the first pair and from 3272 to 3168 for the second. Neither specialization uses local loads or stores. The additional graph nodes use addresses that are fixed at initialization.

The sm_90a build with CUDA 13.4.92 used 168/158/165 registers for L34 and 162/158/159 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The graph-only build fg64 retained the six paired instruction hashes of 76032e66. With half the groups reloaded explicitly in rv64, the two main kernels contained 1736 and 3200 instructions. Three quarters gave the selected result. The full reload settings rf64, rb64 and rd64 needed 256 stack bytes and 225 local loads or stores in the second main kernel. I rejected all three before upload. I also tested the final graph with ordinary 32-bit updates, and two order changes across contributing tiles with 32 or 64-bit additions. The latter increased static counts. A simulation visited all 131072 entries of the rearranged projection matrix once, and all 40960 output bytes for 80 test matrices matched the original mapping. No GPU result is inferred from that test.

The measurements of instruction count are static. The same extra shared reads that reduce arithmetic instruction count can also delay matrix operands.

[7b60a332 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50668948437) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1270.663 TOPS (76.065% of dense peak). Measured trials in order were 1269.673, 1267.436, 1272.515, 1272.099, 1270.663. Spread 0.400%, median SM 1412.81 MHz, median board power 353.26 W, maximum temperature 65 C and maximum CPU 1.9699 cores. Gate temperatures 38, 43, 47, 51, 54, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. Lost 4.874 TOPS to 76032e66 even with a higher measured clock. More frequent shared loads reduced the static count but the trial showed lower throughput per MHz. Reverted the dense shared load schedule.

## dual64

I reduced pressure on shared memory in the main loop. Only the projection uses explicit shared loads to initialize a subset of the next tile's registers. The first three products source the reset from a register. In both pairs I now group the four rows of each slot contiguously, using a separate region for supplemental rows. I kept the paired integer update and the extra graph work.

I compared the row maps and checked the stores and following multicast reads against the same two slot range. I repeated the checks for short work bounds, counter coverage and all accumulator destinations. The main final pair uses 163 registers and no local loads or stores. The machine code contains eight wide projection reductions and eight explicit wide shared loads in that specialization.

The sm_90a build with CUDA 13.4.92 used 168/158/163 registers for L34 and 161/158/160 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

I compared this to head64, which uses the same instruction mix but retains the layout from 76032e66. Both main L34 kernels compiled to 3248 static instructions. The paired-row version used two more registers. I also tried wide bias loads carrying reset words in spare space, with two reset patterns and two unroll settings. In a scalar test 2359296 bias and reset values per pattern matched. All four variants spilled. The largest stack was 232 bytes. An ldmatrix alternative needed 16 to 32 stack bytes with the default unroll. A two-step unroll removed spills but did not retain the intended repeated reloads. I discarded the wide bias and matrix load approaches.

The earlier instruction reduction cost throughput on the device. This change retains the smaller reduction count while freeing shared bandwidth in the earlier layers. I cannot predict the total effect from disassembly.

[7c99475a on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50670171891) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1273.496 TOPS (76.234% of dense peak). Measured trials in order were 1273.316, 1271.670, 1273.768, 1273.496, 1273.497. Spread 0.165%, median SM 1408.13 MHz, median board power 353.92 W, maximum temperature 66 C and maximum CPU 1.9707 cores. Gate temperatures 41, 46, 50, 53, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. All audits passed. The median fell by 2.041 TOPS from 76032e66 and by 4.200 TOPS from 04e7c838. The measured trials varied little, but this run cannot isolate the effect of load selection from layout. The revised epilogue has no established advantage.

## side24

The two-block clusters in the second product now group adjacent rows of the same weight tile. I changed which operand is shared there. The auxiliary work still shares the input. This can reduce the weight traffic in the smaller clusters, at the cost of more local reads from the intermediate buffer. I shortened the first pair’s unrolled loop to keep the registers in bounds. The second pair is unchanged.

I checked the column assignments and release indices for all 16392 executions of the affected blocks across one full bundle, including 65536 retained weight panels. For each stage I checked the source and destination bounds and the number of bytes expected at the barrier. I also checked the short grid mapping for all lengths through one full bundle. All six main and side kernels have zero stack and no local loads or stores in the local build.

The sm_90a build with CUDA 13.4.92 used 168/158/163 registers for L34 and 168/156/157 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The first version left the original unroll in place. The 1x2 specialization of the first pair had an 8 byte stack and six static local accesses. I discarded that version. Both side22 and side24 eliminated those accesses with a two-step unroll. A stage enumeration for the eight affected blocks measured 10485760 versus 9961472 requested source bytes in one ordinary post-startup step. This is a count of the requests in the schedule, not a hardware counter.

Both readers have to wait for their own inputs. If one is late the weight multicast could hold up the other. The schedule reduces requested bytes but only the device run can measure the effect.

[83188eb5 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50673928034) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1268.345 TOPS (75.926% of dense peak). Measured trials in order were 1268.555, 1265.670, 1268.345, 1268.571, 1268.012. Spread 0.229%, median SM 1405.50 MHz, median board power 354.96 W, maximum temperature 66 C and maximum CPU 1.9706 cores. Gate temperatures 41, 46, 50, 53, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. All audits passed. This was 5.151 TOPS below 7c99475a and 9.351 below 04e7c838. Sharing weights on the extra pair did not pay off together with the lower unroll, despite the reduction in requested bytes. Reverted.

## spr41

I changed the division of work in the final two products. The last product also computes the projection, so giving it fewer rows on its main path can reduce the time both products spend waiting. A pair of blocks now publishes some of its rows to the other stream. It completes the remaining rows in stream order. I also spread the projection register initialization across its two loops and changed how the first product waits for reusable storage.

I extracted the row selection, signal addresses, reuse checks and input and output indexing into a host model. It passed all 210 placements tested. Every full bundle covered 135168 tiles in each of the last two products. I checked that each row used the previous product’s output slot, that each release matched its target and that intermediate storage was not reused early in the model. The compiled CUDA kernels have zero stack bytes and no local load or store instructions.

The sm_90a build with CUDA 13.4.92 used 168/159/168 registers for the full final pair, 165/157/165 for the general pair and 161/158/160 for L12 in 1x2, 4x2, 4x4 order. The two independent kernels used 161 and 160 registers. All eleven stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The dynamic mixed worker used a 456 byte stack. Separate constant work bounds reduced the large branch cost but the combined side kernel still spilled. I separated the two independent passes into stream-ordered kernels on one pair. The shorter unroll for product three eliminated local accesses. I corrected the last four source rows during mapping checks. They are on the following page because of the transfer of work from the small pair in product two. The new scratch rows do not intersect them. The first variant with three main slots had one 64 bit store and reload in the full square kernel. A bounded integer quotient replaced the slot calculation. I checked it in the extracted address model with undefined behavior and bounds checks enabled. The reset loop covered both sets of counters exactly once for each of 792 grid sizes.

The 41 step variant shares one row for each group of four sent by the main path. I checked all 210 placements in a host extraction of the actual expressions, with 135168 tiles per product. I also checked the general path for short inputs and the final four input rows of the full schedule. The 49 and 51 step variants used 16 and 8 byte stacks in the two-block specialization. I excluded them. The 65 step schedule compiled with zero spills and is another way to distribute the projection.

The host model checks the routing and counts. It cannot test the device’s concurrent progress. The result depends on how much more time the projection needs and the cost of using a larger buffer. Smaller grids still take the general path.

## hx2

I changed the recipients of each activation transfer in the square clusters. Each sender covers a larger contiguous part of the input. Each destination still receives both parts. The goal is to reduce the time and energy spent notifying distant peers in the two pairs of products.

I enumerated transfer sources, destinations, panel offsets and return counts for the supported shapes. The 1248 modeled recipient states include both directions of panel traversal and the initial load. I checked all 101376 possible nonempty lengths of a bundle and the counter reset for 792 grid sizes. The local build of the six paired kernels has no stack allocation or local loads or stores.

The sm_90a build with CUDA 13.4.92 used 168/158/163 registers for L34 and 161/158/159 for L12 in 1x2, 4x2, 4x4 order. All six stack sizes were zero. The two eight-unit host suites passed. I checked the compiled source digest against the candidate before upload.

The variant pairs columns zero with two and one with three. A square cluster needs 56 stage returns instead of 88. The 4 by 2 and 1 by 2 clusters keep 28 and 4. I checked that every recipient gets exactly the same panel bytes as the control, and no signal goes to a sender outside its row or weight group. The weights keep the old multicast and retention policy. This experiment was compiled separately from the row distribution changes.

The tradeoff is an increase in the activation data requested from cache. The payoff depends on the relative cost of multicast, cache reads and synchronization. The address and notification checks do not establish concurrent progress or safety for every possible hardware ordering. Full device validation uses the judge.

[527da68e on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676564446) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1260.060 TOPS (75.430% of dense peak). Measured trials in order were 1257.030, 1260.819, 1260.587, 1260.039, 1260.060. Spread 0.301%, median SM 1390.69 MHz, median board power 356.43 W, maximum temperature 66 C and maximum CPU 1.9702 cores. Gate temperatures 40, 45, 49, 52, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. The two-way activation multicast test was 13.436 TOPS below the otherwise similar 7c99475a. The benchmark moved to 71de2f3a while this job was in the queue. I kept the promoted four-way transfers for the next experiment. I matched the four files changed by that promotion against the locally preserved pre-update version for this comparison.

## tight65

I changed the work distribution of the final two products on full bundles. The main producer hands a small fraction of its output to the smaller projection workers. They also exchange rows with one another. This gives the main projection fewer rows. I combined this with the four-SM input path, a separate return warp and a different register initialization sequence. Each pair of projection channels uses a single integer reduction with an exact correction at readback.

The input mapping check covered 8448 tile rows, 16896 half-row publications, 16880 reuses and 135168 readers per bundle. I checked 33790 stage transitions against the slot and parity of the previous release. The model of the remaining layouts checked 1081344 output tiles across fifteen combinations of grid and tail counts. I also extracted the indexing expressions into a host check of both input paths and all 210 placements of the final pair. Each product wrote 135168 distinct tiles. The supplemental producer uses scratch space outside the input pages of the third product. For general lengths the last four tile rows stay in their original page and the regular remainder handling stays in place. I checked 49152 scalar sums against the packed version, including signed endpoints.

Local build with CUDA 13.4.92 and the exact two host commands above passed. The prefilled first two products used 158/160/160 registers in 1x2, 4x2 and 4x4 order. The input path used 161/158/157 in the same order. The two independent kernels used 158 and 160 registers. The final products used 167/158/168 on full grids and 164/157/163 on the other grids. Every stack size was zero. The public starting code from PR 588 was also compiled locally. Its three solver code files matched the Git blobs from that PR. I included the public references in the declared dependencies.

This version redirects 31 groups of four rows and shares four more per group. I reduced the supplemental buffer to four rows and left three main slots. The main projection workers have 2034 steps and the producer has 2065. The version with period 49 used a 16 byte stack with three local loads and stores in its small cluster. Periods 41, 51 and 65 compiled without spills. I rejected the spilling build before submission.

The benefit depends on the relative cost of the projection, as well as extra traffic through the intermediate buffer. The host checks model ordering through stream and counter dependencies. Concurrency, performance and the full numerical result still need the GPU run.

[43f55df5 on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50677164459) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1265.574 TOPS (75.760% of dense peak). Measured trials in order were 1265.359, 1263.976, 1266.641, 1265.574, 1265.595. Spread 0.211%, median SM 1398.56 MHz, median board power 355.20 W, maximum temperature 66 C and maximum CPU 1.9696 cores. Gate temperatures 42, 47, 51, 54, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. This lost 20.113 TOPS relative to the new parent. All audits passed. The additional handoffs, buffer and changed division of work did not produce a net gain in this configuration. Reverting the weighted pairs to the new parent’s row counts for the next comparison.

## joinS

I combined the two prerequisites for the first product in a single count. Each input producer publishes completion to the same address that the previous output readers use to release storage. The reader waits on one total before issuing its next transfer. I kept the regular row counts of the promoted worker for the last two products. I split the handoff from the next transfer and used my paired output reductions with an exact correction.

The input mapping check covered 8448 tile rows, 16896 half-row publications, 16880 reuses and 135168 readers per bundle. I checked 33790 stage transitions against the slot and parity of the previous release. The model of the remaining layouts checked 1081344 output tiles across fifteen combinations of grid and tail counts. I checked 38016 target addresses and 1934656 combinations of partial counts. In the model each combined wait finished exactly when both individual waits would have finished. The packed sums were checked against 49152 scalar outputs including signed endpoints.

Local build with CUDA 13.4.92 and the exact two host commands above passed. The prefilled first two products used 158/160/160 registers in 1x2, 4x2 and 4x4 order. The input path used 161/158/157 in the same order. The final products used 168/158/165 registers. Every stack size was zero. The public starting code from PR 588 was also compiled locally. Its three solver code files matched the Git blobs from that PR. I included the public references in the declared dependencies.

Each read of a full input strip requires two publications. In the steady state it also requires sixteen returns from two iterations earlier. The returns for iteration i are sent to input i+3. I allocated three more groups so that the last returns have private addresses even when no reader needs them. The first and final waits use their actual smaller counts. This reduces the number of logical wait sites executed in this part of a complete bundle from 270144 to 135168, excluding the unchanged initial waits. Device retries are additional. 

One busy counter can be more expensive than two lightly used counters. The mapping checks cannot measure that effect or test simultaneous kernel progress. The judge run will measure the complete worker.
