# Extending the 384 × 128 layout through the projection

These are development experiments following [PR 229](https://github.com/Layr-Labs/tpow.fast/pull/229). They do not appear in that submission. None of the scores below is a hardware measurement of these two prototypes. I used the original [tall tile study](alternate-tiles.md) as the starting point.

## What another entry would need

The fastest public implementation I found without an inserted startup delay was [PR 159](https://github.com/Layr-Labs/tpow.fast/pull/159), at 1,252.878 TOPS. At the [promoted score](https://github.com/Layr-Labs/tpow.fast/pull/173) of 1,269.331, the 1% threshold is 1,282.02431. That is a 2.32635% improvement over the best immediate-start run and 2.35462% over the five-run median. [PR 223](https://github.com/Layr-Labs/tpow.fast/pull/223) scored 1,269.542 and was rejected for missing the threshold.

## Projecting two halves per warpgroup

The earlier 384 × 128 experiment covers the three ordinary products. I implemented a fourth product with W5 projection in the same 2 × 8 cluster shape. Each warpgroup computes two 64-row halves, requantizes their exact int32 sums, then issues four register-source K32 instructions per half. Each group issues two 8 KiB reduction packets. I compiled both a direct schedule and a version that overlaps the first projection with preparation of the second.

One 16 KiB weight slot becomes two 4 KiB W5 banks and unused space. A stationary block loads W5 once. The sixteen blocks that alternate columns load one copy for each bank. This reduces projected main-grid weight requests from 117,440,512 bytes to 524,288 bytes per grid. Each 128-column block contributes a partial result. The main-grid partial-sum payload rises from 352,321,536 to 704,643,072 bytes. I charged each addition once at its payload width. After the reduction borrows the last 48 KiB activation slot, its next use fetches the complete slab.

| Logical bytes per grid | Ordinary solver | Two X slots | Three X slots |
|---|---:|---:|---:|
| Global requests | 45,768,867,840 | 36,946,760,576 | 38,217,973,120 |
| Extra multicast destinations | 72,506,966,016 | 97,006,556,032 | 98,126,970,240 |

The count includes four products and projection, starting with the same materialized embedding. Each retained operand still incurs a 16-byte refresh per sender for the ordering rule in this asymmetric assignment. The smaller grids use the ordinary schedule. The two-slot version reduces global requests by 19.28% and increases logical peer delivery by 33.79%. The changes are −16.50% and +35.33% for three slots. None measures HBM traffic.

## Separating transfer costs from issue timing

I used the 400 W local omission experiments in [PR 190](https://github.com/Layr-Labs/tpow.fast/pull/190) to set starting values for the test. An observed fractional speedup g when omitting an operation gives a time fraction of g/(1+g). The reported W and X speedups of 5.17% and 4.51% give modeled shares of 4.916% and 4.315%. Changes to the number of global requests use the single-operand unicast slowdowns in [PR 157](https://github.com/Layr-Labs/tpow.fast/pull/157) and [PR 167](https://github.com/Layr-Labs/tpow.fast/pull/167) against [PR 123](https://github.com/Layr-Labs/tpow.fast/pull/123). The rest of the weight cost scales with destinations. For activations I varied the fraction of the residual cost attached to each additional destination.

The 405 cases vary each starting share from 0.8 to 1.2 times its nominal value, each unicast slope from 0.65 to 1.35 times its nominal value and the variable activation fraction from zero to one. These are sensitivity cases without probability weights. The model omits interactions among transfer, power, instruction issue, placement, occupancy and cache misses. As a check on the model, it predicted a 0.70% gain for an approximate 4 × 4 change. The [actual run](https://github.com/Layr-Labs/tpow.fast/pull/163) lost 0.62%. That sign error makes a small positive model result inadequate evidence of a speedup.

* Before adding projection, neither slot count reached the target in any of the 405 cases.
* With projection, the two-slot version reached it in 15 of 405 traffic cases. All 15 required the largest weight share and zero residual activation cost for the additional destinations. The nominal result was +0.273% before accounting for issue timing or additional reduction costs.
* The three-slot version reached it in zero cases and gave +0.085% under the nominal assumptions. Reserving 0.17 percentage points for the extra projection work, as a sensitivity check, reduced the two-slot successes to three.

I also modeled a steady cluster over twelve consecutive tiles and excluded the first two from the rate calculation. This model serializes the tensor pipe and models three warpgroups, two commits per stage, deferred releases, a per-step latency term, sender and destination throughput and a finite acknowledgment delay. It treats peers as progressing at the same rate. The reference diagnostic from [PR 133](https://github.com/Layr-Labs/tpow.fast/pull/133) reported 49,918 ordinary and 50,820 projected main cycles in an older one-grid sample. Of 10,368 synthetic timing profiles, 1,553 matched both within 2%. For that subset the median main-grid throughput deltas at fixed clock were −10.24% for two slots and +0.19% for three.

The tail test held the middle and side workloads fixed, allowing a 35% clock boost when only the edges remained. Under an assumed 0.6 conversion of modeled cycle changes to throughput and at least a quarter of residual X cost scaling with deliveries, neither version reached promotion across 503,172 combinations. The best modeled three-slot gain was 2.24%. The results vary with the calibration window. Including zero residual X cost and converting all cycle changes to throughput admits some wins. The tests cannot establish actual NVL timing.

## Sharing half the activation image with a neighboring block

A second prototype loads one 192-row half and reads its partner's half with `ld.shared::cluster.v4.u32`. The two groups of four senders per cluster row multicast different halves. The pair exchanges ready signals and uses two sets of release counters. Each block requantizes the exact products directly into the next input's register order. Consecutive groups of 32 iterations visit different 1,024-column quadrants. This test covers the main product and the activation mapping. The complete worker would need a matching input expansion, edge handling and projection.

The design restores the original amount of X delivered by TMA to each SM. It adds 11,274,289,152 bytes of peer reads per main grid per product. That is 786,432 remote bytes per output tile. At 49,152 ideal SM cycles the rate is 16 bytes per cycle. The first builds serialized the tensor instructions with C7512. Retaining only the next remote fragment in advance fixed the compiler warning at 166 registers. An alternative without a prefetch uses 162.

I gave this prototype free peer communication energy, ideal edge scheduling, and the same weight reuse on all four layers. The nominal cases still need 15.80–15.86 bytes per cycle with less than 14–19 cycles of exposed delay per step. [Wang's H200 tests](https://seanzw.github.io/posts/gpu_dsm_bw/) measured 15.37 bytes per SM cycle for symmetric reads. At that rate all three slot counts missed the target across the 81 transfer profiles, even with zero exposed latency. Faster links with negligible latency could change the decision. [The H800 microbenchmark](https://arxiv.org/pdf/2501.12084#page=21) reports 181 cycles for isolated peer access. That number is distinct from the delay left after overlap. Neither study measures this kernel on H100 NVL.

## Verification

I ran these experiments on 18 December 2026 using GCC, CUDA 12.8.93, CUDA 13.4.92, CuTe 3.9.2 and a GeForce GTX 1070 Ti with driver 580.178.04. Each two-step unroll of the selected projection and register-source kernels compiled for `sm_90a` with both compilers and no stack or spills. These are isolated compilation probes. The local GPU ran DP4A checks of activation and projection data, with no cluster execution.

The projection replay matched 3,632 complete digests over three input sets and two slot counts. The three sets contain 512 public, 512 boundary and 792 terminal units. Nine arithmetic faults failed. The host address checker caught six mutations. Its randomized transfer test covered 336 schedules, 6,895,872 completions and 6,881,280 releases. It caught eleven intentional defects, including a release before both reductions completed.

The neighbor-read mapping passed five host mutation checks. The matching CUDA arithmetic replay covered all three slot counts and matched 5,448 complete digests. Five corruptions failed. The replay uses the independent Rust reference and checks every hidden layer before the final reduction. No H100 rate or on-device ordering result was obtained for either prototype.
