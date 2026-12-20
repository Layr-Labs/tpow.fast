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
