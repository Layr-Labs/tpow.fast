# Two further Hopper tile experiments

These are development probes completed on 18 December 2026. Neither changes the set of plans in the submitted solver. The two designs each reduce one class of traffic while increasing another. I used the same coverage, communication and arithmetic checks on both where applicable. The runs used a GeForce GTX 1070 Ti, compute capability 6.1, driver 580.178.04, for DP4A component checks. The local device cannot run Hopper clusters. No H100 throughput, clock, temperature or power figures were obtained for these probes.

## Eight columns of 256 × 512 blocks

I doubled the row count of a block in [the four-layer experiment](resident.md) and halved its local output width. The main and middle clusters still cover 512 and 256 rows per strip. Four consumer warpgroups share the loader tasks. At 512 threads, the register limit is 128 per thread. An early split of the output into 192, 192 and 128 columns spilled. The split 176, 176 and 160 compiled with 127 or 128 registers and zero stack or spills for CUDA 12.8.93 and 13.4.92. Two passes write disjoint eight-byte halves of the same 32-column panel. One 16-byte result per thread stays in registers across the last pass.

Keeping all activations on the cluster would require 21 remote bytes per useful SM cycle in this schedule. I instead kept ten of sixteen panels locally. A row-private buffer holds six panels per block. Its total span over both primary grids is 5.625 MiB. Three of eight K64 steps multicast from this buffer. The others use direct peer reads with a cyclic or reflected order. That lowers the required remote read rate to 13.125 bytes per useful cycle. The [published H200 experiment](https://seanzw.github.io/posts/gpu_dsm_bw/) supplies a sensitivity point of 15.37 bytes per SM cycle for symmetric reads. H100 NVL may differ.

The counts below include four products and projection on 202,752 rows, starting after a materialized embedding. They use the 336 / 48 / 12 work split and leave the existing side path in place for accounting. Each multicast counts once in the global column. Additional destinations and explicit remote activation reads count in the peer column.

| Schedule | Global bytes | Peer bytes | Delivered hidden weight bytes |
|---|---:|---:|---:|
| Ordinary | 45,768,867,840 | 72,506,966,016 | 62,084,087,808 |
| Four products with 128 rows | 35,074,080,768 | 102,877,888,512 | 106,300,440,576 |
| Four products with 256 rows | 39,603,929,088 | 90,798,292,992 | 57,982,058,496 |

The taller geometry cuts weight delivery by 45.45% relative to the 128-row version. It needs 12.92% more global bytes. A fixed-frequency model of the main K loop varied remote service rate, latency, multicast source and destination rates, first-byte delay, release delay, tensor scheduling quantum and peer order. The implemented issue order lost in all 4,860 synthetic cases against the 128-row schedule. The median difference was −0.91%, falling to −14.15% at 12 bytes per SM cycle. Moving the activation request ahead by one more stage did not change the median. A separate three-consumer 192 × 512 schedule won 0.25% at the median but lost over 13% at the lowest rate. The model omits power feedback, the layer epilogues and launch overlap. I kept both out of calibration.

The arithmetic replay passed 7,264 digests over both input routes and both peer orders. It caught all six intentional errors, including the split-panel alias. In the queue model 128 traces over 1,024 layers covered 9,437,184 group steps and 44,040,192 releases. The first checker erroneously sent a second copy of the prologue while waiting for an input. Recording the prologue transition separately fixed the checker. All nine introduced protocol errors failed.

## Main tiles of 384 × 128

The ordinary activation layout already uses 384-row strips. Changing only the main grid's three non-projecting products would let the same weight tile serve twice as many rows. Six 2 × 8 clusters keep their weights stationary. The seventh traverses the upper 2,048 output columns on two successive strips, reusing X then W on alternating turns. The existing middle and side shapes cover the remaining grid.

I tried a pair of 48 KiB activation slots with eight rolling 16 KiB weight slots, and three activation slots with five weight slots. The two-slot version reduces logical global requests across the full four products and projection by 15.04% at the cost of 25.18% more logical peer delivery. For three slots the changes are −12.95% and +26.34%. These counts cannot determine HBM traffic.

The original 256-channel weight packing requires two 4 KiB copies per rank and K128 step. The two-slot schedule increases the bulk copy instruction count per full grid from 2,180,908 to 4,382,092. Packing the 128-channel halves separately reduces that to 3,322,636. The three-slot counts are 4,616,620 and 3,438,364. The ordinary and repacked cases each passed 3,632 DP4A digest checks and rejected six injected defects. For each slot count the host checker covered 14,336 main assignments, 33,792 output regions with the edges included, 458,752 panel steps, 1,048,576 packed weight vectors and 49,152 epilogue bytes. Nine errors failed. At unroll 2 the ordinary pair compiled with 162 and 163 registers on both toolchains. Unroll 1 triggered C7518. The six- and eight-step versions hit stack storage in one or both kernels.

A more aggressive split gives every block one responsibility. Four senders each move 12 KiB of X per row, and one sends 16 KiB of W per column. Each receiver acknowledges five senders. These sets are asymmetric. In a randomized two-slot schedule a release from rank 0 reached rank 1 at step 100 before rank 1 had observed the prior completion. This exposed the [phase-order issue](release-order.md). In this prototype I restored a mandatory 16-byte refresh per retained segment. It overwrites the same 16 bytes with the correct data after waiting for the earlier readers. The fixed version compiled at 160 and 162 registers with no stack or local memory on CUDA 13.4.92. It passed 336 simulated schedules with 6,889,728 completions and caught all eight faults. The asymmetric scheme would still need validation on the GPU. Its code remains outside the solver.

## Reproduction

The external tile checks use the source snapshots that precede the counter change. The compile probes use nvcc with `-std=c++17 -O3 -lineinfo -gencode arch=compute_90a,code=sm_90a --expt-relaxed-constexpr -Xptxas=-v,--warn-on-spills` and CUTLASS 3.9.2. The address, traffic, queue and timing programs use `g++ -std=c++17 -O3 -march=native`. Device checks use CUDA 12.8.93 with `-arch=sm_61` and the independent Rust reference vectors. The final ranked package contains no probes or benchmark overrides.
