# Exact sparse corrections to alternating weights

This follow-up to [grouped weight shifts](unsigned-blocks.md) is a separate development experiment from 2026-12-18. It preserves all dense products. The only structured sparse operand is a correction matrix made from the current seed. This version is **excluded from the ranked worker**. The hypothesis was that limiting the correction to two positions per four K channels could keep most of the reduction in bit changes while halving its tensor work.

## Encoding

Divide consecutive outputs into groups of G. For one group g and input index k, select a signed displacement d[g,k]. Add it to the odd columns within that group. The allowable displacement interval is the intersection of [−127,127] with [−128 − w, 127 − w] for every affected weight w. Zero always fits. Score candidates using the 64, 54, 64 weighting of consecutive transitions within each quartet from the earlier experiment. Prefer the largest reduction in weighted XOR popcount, then the smallest absolute shift. For each four consecutive k, keep the best two reductions and reset the other displacements to zero. Ties in position prefer the smaller k.

The physical sparse record stores two values and two distinct ordered two-bit indices, including positions where the best displacement happens to be zero. The [PTX description of sparse integer matrix multiplication](https://docs.nvidia.com/cuda/parallel-thread-execution/#sparse-matrix-storage) specifies the valid index layout. The [warpgroup variant](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-sparse-matrix-storage) uses the same two-of-four granularity for this type.

For the original activation row x the transformed product on an odd output j is

~~~
sum_k x[k] (w[j,k] + d[g,k]) = c[j] + sum_k x[k] d[g,k].
~~~

Subtract the single correction dot per group to recover c before applying the original folded bias and q. This also works when a negative displacement and a negative input make a positive product. The shifted weights remain signed bytes, so all dense prefixes including the fixed offset lie inside int32. Each correction contains at most 2,048 products of absolute value at most 16,256. Its partial sums fit int32. Even bounding the dense sum and the correction independently leaves the subtraction within range.

## Measured bit changes and work counts

I used all four packed hidden matrices of each of the two seeds in the [block compression study](block-compression.md). Each row in the table covers 134,217,728 weight bytes. The two middle columns measure a weighted bit-change proxy on those matrices. The right column is the extra arithmetic at ideal dense-to-sparse throughput, before accounting for issue, memory and synchronization.

| G | Dense correction | Sparse correction | Extra tensor work |
|---:|---:|---:|---:|
| 8 | 29.043% | 19.781% | 6.250% |
| 16 | 17.778% | 12.444% | 3.125% |
| 32 | 10.307% | 7.513% | 1.563% |
| 64 | 5.587% | 4.313% | 0.781% |
| 128 | 2.732% | 2.280% | 0.391% |
| 256 | 1.128% | 1.029% | 0.195% |

The 16-column alternative uses a 640-byte correction packet per 256 output columns and K64 step. There are 512 bytes of values and 128 of metadata per packet. The four matrices need a further 2,621,440 bytes. This representation spends extra storage to try to lower switching in the dominant weight operand.

## Implementation and tests

The probes were developed separately from the solver using the public [PR 159](https://github.com/Layr-Labs/tpow.fast/pull/159) stationary 2 × 8 kernel as the starting point. The CPU and GPU packers select the same shifts independently. The GPU packer divides each warp into eight groups of four lanes. It uses shuffles for the score comparisons and a ballot to construct ordered indices.

The first version attempted a 64 × 24 sparse RS warpgroup operation. One warpgroup per block took an eight-row slice from each of three SW64 input panels. Each of the eight column ranks computed the correction for its own rows and all the ranks' columns. That arrangement needed a cluster exchange before applying q. The other version had all three warpgroups issue 64 × 8 sparse operations. Both produced C7519 and local spills with CUDA 13.4.92. Splitting the issuer and trying a larger register budget also produced serialization warnings.

For G = 16 each warp can instead compute all corrections for its own 16 rows. Two `mma.sp::ordered_metadata` instructions of shape 16 × 8 × 64 use one A packet and two activation fragments. A 1 KiB transpose per warp in the retired activation slot restores the row order of the ordinary WGMMA accumulator. The block synchronizes before the transpose and again before releasing the slot. An earlier compile-only draft omitted that second synchronization. The first warp could have signaled reuse while another still read its slice. The two retained probes have both barriers.

I tried a default unroll, one and two iterations, explicit operand reads, and two positions for the correction. The first default build had 296 bytes of stack per lane. The assembler rejected a simultaneous `.ca` and `.L1::evict_last` request. The final probes use just `ld.global.L1::evict_last`. An unroll of two, recomputing the thread index and reading the bias at retirement, produced two spill-free builds. One executes the warp operations before the K256 dense groups, the other after each K128 commit. Both compiled to 168 registers per thread, zero stack and no spills on CUDA 12.8.93 and 13.4.92. The regular kernel has 16 static dense IGMMA and 16 IMMA.SP sites for the two unrolled iterations.

The local card was a GeForce GTX 1070 Ti with driver 580.178.04. A CUDA 12.8.93 DP4A replay rebuilt the sparse fragment mapping with warp shuffles. It matched the CPU encoder for all 134,217,728 shifted bytes and 5,242,880 correction-record bytes. The dense and corrected paths agreed on 30,146,560 length-4,096 signed dots and every full modular q numerator on the captured activation rows. Three host and five device faults were caught. These are component tests. Neither the sparse Hopper tensor instructions nor the complete benchmark ran locally.

## Traffic and verdict

Every warp requests the same 40 KiB of correction data per tile. The twelve warps together request 480 KiB, and read a further 768 KiB of X already in shared memory. The extra loads are substantial even if many hit L1. I modeled a 16–40 KiB effective cache with 128-byte lines, two associativities, three indexing policies, four warp skews and three K orders. At 28 KiB, the existing alternating K order gave a median 13.305 KiB of modeled L1 misses per tile. The range was 12.219 to 17.413 KiB. A strictly forward order raised the median to 40 KiB and reversing the entire K sequence lowered it to 12.343 KiB. The model omits sector and issue timing and cannot determine the hit rate on the runner.

With a 3.125% extra tensor cost, the 12.444% reduction in weighted transitions would have to yield roughly 0.251% higher issue rate per 1% fewer bit changes merely to break even in a proportional model. The correction work, transpose, new loads and preparation have real cost. Previous ordering measurements do not establish that the required response will extend to this change. The two kernels are useful for a controlled hardware test. I kept the ordinary signed layout in the main candidate.

The external kit uses the following commands at the repository root. The host scope regenerates and checks the arithmetic using the recorded input format. The GPU scope uses the Pascal component replay. The Hopper scope compiles and inspects a regular kernel in isolation.

~~~sh
"$KIT/run.sh" capture
"$KIT/run.sh" host
NVCC=/path/to/cuda-12.8/bin/nvcc GPU_ARCH=sm_61 "$KIT/run.sh" gpu
NVCC=/path/to/cuda-13.4/bin/nvcc CUOBJDUMP=/path/to/cuda-13.4/bin/cuobjdump "$KIT/run.sh" hopper
~~~
