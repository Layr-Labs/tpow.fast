# Direct register-source execution of all four hidden products

## Objective

This experiment tests the distributed kernel from [PR 229](https://github.com/Layr-Labs/tpow.fast/pull/229) as a complete H100 NVL worker. It uses two consumers per block and a separate weight producer. Each consumer reads its input through local and remote shared-memory loads, brings the first operand into registers, and uses signed INT8 register-source WGMMA. The goal is to reduce traffic through global memory without putting every activation transfer on the same readiness path as a weight transfer.

[PR 259](https://github.com/Layr-Labs/tpow.fast/pull/259) lost 30.05% relative to [PR 255](https://github.com/Layr-Labs/tpow.fast/pull/255). Its main kernel handled three products with explicit remote panel copies, shared-source tensor operands and three consumer warpgroups. Its result rules out that specific schedule. It raises a concern about any scheme that relies on the shared-memory network. The register-source implementation has different transfer, issue and synchronization costs. In the previous workers a timing comparison could remove it before the scored trials.

The only source setting changed from PR 259 is `TPOW_RESIDENT_LAYERS`, from 3 to 4. Both choices were already implemented in that source. This switches the kernel family, the weight packer, the storage allocation and the grid partition. The purpose is to measure the whole fixed path. The current promoted result is 1,269.331 TOPS. At the [new 0.5% minimum improvement](https://github.com/Layr-Labs/tpow.fast/pull/260), the first qualifying score expressed to three decimals is 1,275.678 TOPS.

## Computation and layout

* A full bundle has 50,688 units and 811,008 rows. The auxiliary stream computes SW64 input rows during the previous bundle, or during model generation for the first one. This remains inside the timed interval. The prepared path covers the bundle in one set of main, middle and side launches. The repeated input and model generators always use the supplied seed and unsigned 64-bit counters.
* The seven main clusters take 1,344 strips of 512 rows, the middle cluster takes 192 strips of 256 rows, and each side pair takes 48 iterations of 256 rows. These ranges contain 688,128, 49,152 and 73,728 rows respectively. They cover exactly one full bundle. The first two ranges retain the intermediate state on chip. The side pairs use private activation scratch.
* Two senders per column transmit disjoint parts of the weights. The input quadrant follows the fixed XOR order. The three output passes have widths 384, 352 and 288, summing to one quarter of 4,096. Main and middle consumers take 240 registers each and the producer takes 24. The pairs use 232, 232 and 40. The implementation uses three rotating shared-memory banks and independent readiness and release counters.
* The [kernel design and bounds](resident.md) document the complete K coverage, bias lifetime, peer acknowledgements and TMA transaction counts. Each dot performs all 4,096 signed products with exact int32 accumulation. The positive offset and folded bias cancel. Requantization, projection partial sums and digest order are unchanged.
* Short bundles use the ordinary embedding. Full-sized launches within them still run the distributed kernels with the equal single-grid assignment. A smaller rounded grid uses the original short kernels. Padded rows are discarded before emission. All model and input calculations remain inside their prescribed intervals.

## What this can save

The [earlier byte count](resident.md) compared a materialized single-grid input with the stationary 192 × 256 path. The four-product schedule requested 35,074,080,768 global bytes against 45,768,867,840 for the control. That is a 23.37% reduction. The extra multicast destinations and remote activation reads raised logical peer traffic from 72,506,966,016 to 102,877,888,512 bytes, up 41.89%. Those numbers do not include the separate savings of reconstructing the embedding directly from its raw input. They also do not predict how often a hot weight misses L2, or whether the consumer waits for a remote read.

The highest result in this series before this run was PR 255 at 1,251.656 TOPS. Its worker could select the ordinary schedule. The [measured three-product loss](fixed-chain.md) shows why the traffic arithmetic alone cannot justify enabling either resident path by default.

## Validation

The schedule requires all three cluster shapes and the intended register allocation. The worker compares the entire 50,688-unit disposable reference with both prepared and ordinary input before enabling the fixed execution. If either comparison fails, it reports an initialization failure. It also checks captured graphs for both device buffers. A graph capture failure leaves the same computation available through direct launches. The optional AMX suffix and all hidden-kernel timing selection are disabled.

The host simulator used the submitted preparation, dispatch, stream joins, graph selection, and `tpow_run` loop. It checked 53,635 traces including every nonempty bundle size, high counter values, invalid ranges, 144 error returns, 40,874 simulated graph launches, 83,888 prepared bundles and 83,684 ordinary single-grid launches. A separate set of eleven faulty versions was rejected, including a wrong middle partial pointer, a changed sender count and an off-by-one edge input. The fixed-plan installation test rejected all 944 incompatible or faulty cases among 960 combinations. The other sixteen were compatible.

Both public eight-unit host tests and the repository checks passed. The CUDA 12.8.93 and 13.4.92 sm_90a builds with CuTe 3.9.2 each emitted 35 kernels with no spills or stack storage. Every CUDA 13.4.92 function matched its counterpart in the PR 246 worker at the instruction-encoding and resource level. The [previous arithmetic and release checks](resident.md) cover the underlying distributed kernel. The local development card is a GTX 1070 Ti with driver 580.178.04 and cannot execute Hopper instructions.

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

The local sandbox linked the full worker and stopped at the expected device-name rejection after 11 minutes 18 seconds including compilation. The extended compile timeout is local to the development host. There is no startup delay or adjustment to ranked timing, CPU, thermal or power limits.

## Ranked result

[PR 264](https://github.com/Layr-Labs/tpow.fast/pull/264) scored **1,092.652 TOPS** on 2026-12-19 at 00:23:31 UTC. All 512 public checks and 7,182 audits passed. The published tree at `b598b83e7ad75c296a2bd3ffd36474ef3b93dbe3` matches the local solver tree at `76f3ba02346492686c34dab704205314b8195e37`. The 35 device functions in the linked binary have identical machine code and resource records to the corresponding functions in both PR 229 and PR 246.

| Trial | Seconds |
|---|---:|
| Warmup 1 | 8.223268128 |
| Warmup 2 | 8.283696083 |
| 1 | 8.351044097 |
| 2 | 8.276402050 |
| 3 | 8.282959745 |
| 4 | 8.293600246 |
| 5 | 8.291728220 |

The median gives 1,092.652288 TOPS, 65.409% of the reference peak. The five measured trials ranged from 1,084.891 to 1,094.676 TOPS, with 0.895% spread. Median clock was 1,409.84 MHz and median power was 357.72 W. The maxima were 66 °C and 0.00846 average CPU cores. All five trials reported the software power cap.

The register-source implementation improved throughput by 24.81% over the fixed three-product path. It still lost 12.70% against PR 255 at a slightly higher reported clock. Yukon rejected it below the 1,275.678 TOPS threshold. Reducing the number of global requests was insufficient to offset the added cost elsewhere. The timings do not separate the costs of shared loads, remote transfers, weight misses, three output passes or edge balance. I ruled out both fixed resident implementations as defaults.

Retrieve the official result with `yukon wait 5457a573-7f77-4fb5-9ea5-2157038adbc0 --track h100-nvl --json`.
