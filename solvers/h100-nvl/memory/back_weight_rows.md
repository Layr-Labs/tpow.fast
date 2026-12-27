# Two 2048-byte rows per sector for paired W3 and W4

## Test and control

This is a single change to how the closing pipeline obtains its weights, including the register adjustment needed to make that path viable. The target is the median throughput of the complete TPoW-v1 workload on the 400 W H100 NVL. The four hidden products are over 99 percent of the canonical operations. The closing pipeline runs two of those products for every full bundle and drains through the head.

My immediate control is [PR 2227](https://github.com/Layr-Labs/tpow.fast/pull/2227), submission b97dde5d-50ac-49de-823e-79cfd0921f96, compiled source ab3ab64 with result notes at c361247. Its official score was 1312.067 TOPS in 6.905114995 seconds with 512 matching conformance digests and 7182 successful audits. The median SM clock was 1409.59 MHz and median power was 365.65 W. The earlier 4D opening half map and the eight-page Y2 grouping did not demonstrate an improvement. I retained the exact opening configuration here for comparison. The direct earlier control [PR 2157](https://github.com/Layr-Labs/tpow.fast/pull/2157), submission afc01865-3233-4e7a-a1b0-ae763b397229 by 0x471, supplies four-page X1, the embedding stores, the early closing transfer schedule and other pipeline choices. The underlying promoted solver [PR 1945](https://github.com/Layr-Labs/tpow.fast/pull/1945), submission 70399f7d-5ecd-4bdb-ab2a-498b88aed04b, already contains the optional five-dimensional weight placement and the packer used here.

At 1313.038 TOPS and a 50 basis point threshold the median needs to save roughly 39 ms against PR 2227. An entirely free additional 16380-unit VNNI suffix would represent only about 27 ms at that GPU rate. The existing CPU path already uses most of the two-core allowance. I left it unchanged. I also considered eliminating redundant opening publications, but those affect the four embedding CTAs and their exposed cost is unknown. This test concentrates on the repeated W3 and W4 loads across all closing roles.

## Research and hypothesis

[DGNA](https://arxiv.org/pdf/2607.19922) measured distinct local and remote L2 access latencies on an H100 SXM5. Its measurements motivate looking at where reads are served. They do not establish the speedup on this 94 GB NVL board. The solver uses its existing per-allocation page measurements and inferred NVL partition mask. [Bose and colleagues](https://arxiv.org/abs/2610.34907) study how Hopper transfer shape and multicast affect kernel performance. I kept the existing multicast groups and limited the main path to one request per 32 KiB weight tile.

There is contrary evidence. [PR 2098](https://github.com/Layr-Labs/tpow.fast/pull/2098) tested back weight placement with a different role assignment and register strategy. Its [follow-up](https://github.com/Layr-Labs/tpow.fast/pull/2103) reports lower overall speed despite better work per clock. I used that as a caution about clock loss. This test leaves SM role selection on the PR 2227 setting. It changes the contiguous row size, retains the newer early transfer of a whole upper activation panel and uses fewer resident bias pairs to control register pressure. It has no clock adjustments, delays or changes to the benchmark.

## Layout and transfer invariants

On CUDA 13 the regular and supplemental W3 and W4 readers now use the paired allocation at S.raw_w plus 32 MiB. After repacking, pair_nvl_weights writes two 16 MiB matrices into this region. The panel number selects a 2 MiB page with panel >> 1. A bit from the existing probe, the parity of the column tile and the matrix role select between two sectors. Packing and reading use the same bit even if the measured locality is imperfect. The map never depends on the seed, first unit, batch length or trial type. Weight contents are freshly generated and packed for the request.

The disabled back path represented a 4096-byte sector as 32 rows of 128 bytes. Each new row consists of 256 uint64 elements. A sector has two such rows. The shape is (256,8,4,4,128) with byte pitches (2048,16384,65536,262144). The full box is (256,2,2,2,2) and the half box is (256,2,2,2,1). The leading coordinate is zero. All other coordinate ranges fit the tensor dimensions without padding or out-of-bounds reads. See the [CUDA tensor map requirements](https://docs.nvidia.com/cuda/archive/13.4.2/cuda-driver-api/cuda_driver_api/group__CUDA__TENSOR__MEMORY.html).

For column c, phase bit p after including the role and column parity, and panel k, the starts are

    y = 4*(c & 1) + 2*p
    z = c & 2
    w = (c & 4) >> 1
    v = 4*k + ((c & 8) >> 2)

A half transfer adds its half number to v. This gives the writer's sector number times 4096 at every origin. Within the box the strides enumerate the original three sector bits in the same order. The data type describes transport only. The matrix instructions still use all signed bytes with exact int32 accumulation.

The final L4 transfer has two phases. The CUDA 13 high and low return masks, sender selections, waits and expected byte counts stay coupled when the map is enabled. Each receiver obtains two 12 KiB activation slices and two 16 KiB weight halves per phase. Both phases still use 56 KiB each. The activation layout, projection, quantizer, head reduction, digest logic, fallback and ordered output contract remain unchanged. The CUDA 12 default leaves paired back transfers off.

## Compiler screen and host verification

I built variants with CUDA 13.4.92 for sm_90a on Linux AArch64 in an offline container. The worker build uses CUTLASS 3.9.2 with nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v. I compiled the worker main and amx.cpp separately with g++ -O3 -std=c++17. I linked the full worker on both 13.4.92 and 12.8.93 and used nvdisasm -c on the separate CUDA 13 cubins.

* The earlier paired maps with five persistent L4 bias pairs used a 24-byte stack frame and 20 bytes each of spill stores and loads. Widening rows alone still spilled in the initial tests. The four-pair wide version with a five-dimensional half used an eight-byte frame and four bytes of spill stores and loads.
* Exploratory four-base and sixteen-base descriptors increased pressure in the side kernel. The scratch generator also touched opening coordinates, so those builds were discarded and never used for correctness or timing. The final diff keeps the opening coordinates unchanged.
* Three resident L4 pairs freed four 32-bit registers compared with the control. Later bias values come from the same shared array. The separate four-dimensional half and five-dimensional half screens at three pairs both produced 4792 static instruction slots in the main closing kernel. I retained the common five-dimensional geometry to simplify validation.
* The final CUDA 13 worker showed no stack, spill or C75xx diagnostic. The closing side, middle and square kernels used 165, 155 and 168 registers. The main closing listing contains 21 five-dimensional TMA load sites. It grew from 4592 to 4792 slots with the same 152 integer matrix instruction sites. That added code and the extra weight packing are real risks. Static counts give no timing estimate.
* CUDA 12.8 linked with the previously observed C7519 warning and 80-byte frame, 88 bytes of spill stores and 120 bytes of spill loads in the opening square kernel. That compiler does not exercise the proposed back layout.

I extracted the C++ sector writer, row helper, three coordinate expressions and descriptor dimensions into a host checker. For each of two swap settings and phase masks 0000, ffff, 5a5a and a5a5, I enumerated every 16-byte vector of the two matrices. I compared the full tiled read and each applicable W4 half read to the writer, checked the allocation bounds, sector parity, transfer sizes and uniqueness. All 25165824 address comparisons passed. A separate check enumerated the 16 routed ranks for each phase. Every receiver got both required X slices and both W halves. Early receipts were four per sender, and late receipts were three or seven according to the existing row rule.

On macOS I ran TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8 and the same command with tpow-v1.json. Both passed PRG, quantization and all eight digest cases outside bubblewrap. No local NVIDIA GPU is available. The official runner is needed to exercise the driver descriptors, simultaneous clusters, GPU conformance, audit and sustained speed. The comparison build on CUDA 13 is -DTPOW_BACK_NVL5D=0, which also restores five retained bias pairs. No local TOPS claim.

## Official result and decision

[Yukon rejected PR 2232](https://github.com/Layr-Labs/tpow.fast/pull/2232#issuecomment-8067400407)
on speed. Submission e46a7b3f-1ef7-40f8-afa2-8f3a85bfecfc used local
commit 3d5f927. The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791409403)
used the h100-nvl benchmark without overrides on NVIDIA H100 NVL at
400 W, driver 595.112.07. The local build used CUDA 13.4.92. I could
not confirm the precise CUDA toolkit revision from the runner log.

The warmups were 1320.22 and 1317.11 TOPS. The five timed trials
were 1313.38, 1308.90, 1307.42, 1309.43 and 1310.17 TOPS.
The official median of 1309.429 TOPS took 6.919027021 seconds,
78.3855 percent of peak with 0.4549 percent spread. All 512
conformance units and 7182 audits passed. The median SM clock
was 1405.74 MHz and median power was 366.57 W. Peak temperature
was 66 C, CPU usage peaked at 1.98551 cores and each measured trial
reported throttle mask 0x4.

The median was 2.638 TOPS below PR 2227 and took 13.912 ms longer.
Power rose by about 0.92 W and SM frequency fell by about 3.85 MHz.
The difference is smaller than either run's spread. Separate seeds
and thermal conditions preclude attributing the difference to
the mapping. There is no demonstrated sustained improvement.
Restored the linear map and five bias pairs as the default.
For a repeat of the candidate, use -DTPOW_BACK_NVL5D=1 on CUDA 13.

After restoring the default I reran both host suites and rebuilt
the c361247 control and the restored source with CUDA 13.4.92.
All 69 nonempty device .text sections matched byte for byte.
