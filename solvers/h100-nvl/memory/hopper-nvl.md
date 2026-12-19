# Hopper architecture and evidence from ranked runs

## What the hardware can hold

I checked the [H100 NVL specifications](https://www.nvidia.com/en-us/data-center/h100.html), [Hopper tuning guide](https://docs.nvidia.com/cuda/hopper-tuning-guide/index.html) and [Hopper architecture description](https://developer.nvidia.com/blog/nvidia-hopper-architecture-in-depth/) on 2026-12-18. The target is one 94 GB PCIe card with 3.9 TB/s nominal memory bandwidth at a 400 W board limit. The advertised 3,341 INT8 TOPS includes structured sparsity. This challenge uses 1,670.5 dense TOPS as its reference.

A 192 × 256 × 4096 product has 402,653,184 canonical operations. The three warpgroups issue 128 K32 products each. A full N256 product consumes 128 accumulator registers per thread. That puts 49,152 of the SM's 65,536 32-bit registers in accumulators before addressing or scheduling. The usual two buffers each hold two 24 KiB activation panels and two 32 KiB weight panels. They account for 224 KiB before barriers and bias. A 384-thread block at 166 registers uses 63,744 registers before allocation rounding. With 227 KiB available to a block and 228 KiB of shared memory per SM, two of these blocks cannot run together on an SM. Increasing the number of blocks in the launch does not remove this constraint.

The shared-memory carve-out and L1 use the same 256 KiB resource. With the largest carve-out needed for the hidden kernels, L1 has little room for streaming 792 MiB row images. The 8 KiB projection tile is a more credible reuse target. A 16-block cluster is nonportable. Opt in on the main kernel and use the occupancy API to check whether all seven clusters can be active. A middle 2 × 4 cluster and six side pairs complete the 132 blocks. A given input tile can reach eight consumers by multicast and a weight tile can reach two. The [TMA study on Hopper](https://arxiv.org/pdf/2610.34907#page=9) found that redundant requests from a larger group can reach L2 separately when its blocks are skewed. Its isolated copy timings do not establish which path is faster under this workload's power cap.

NVIDIA describes a partitioned L2 and quotes 50 MB for the standard H100. The full GH100 description and several NVL submission notes mention 60 MB. The public score does not report the ranked card's actual cache capacity. Test sensitivity to both sizes. For sizing a kernel, [cudaDevAttrL2CacheSize](https://docs.nvidia.com/cuda/cuda-runtime-api/cuda_runtime_api/group__CUDART__TYPES.html) gives the current device's capacity in bytes. Nominal capacity alone says nothing about whether a particular line stays resident. The three-layer candidate touches 26.8125 MiB of distinct scratch lines, 32 MiB of hidden weights and 0.25 MiB of embedding weights. Moving the second hidden layer to the following launch removes a 16 MiB matrix from this working set. That gives totals of 59.0625 and 43.0625 MiB before temporary inputs, bias or unrelated accesses.

## Source-matched historical results

At 12:40 UTC I downloaded the public Yukon submission list and resolved public submission references by UUID. The snapshot contained 209 entries, 208 public revisions and 185 scores. All scored entries had a source revision, and 184 had an exact public pull-request head match. All 925 measured trial times reproduced their five-trial medians to published precision. The other 370 trial times were warmups. The [harness sampler](https://github.com/Layr-Labs/tpow.fast/blob/fdb2f20b3e97896dbfce170fc7b9813756b4f278/src/harness/gpu.rs#L309) records clocks, power, temperature, utilization and throttle reasons. It does not collect L2 hit or HBM transaction counters.

```sh
yukon submissions --all --json
git ls-remote origin 'refs/heads/submissions/*' 'refs/pull/*/head'
git fetch --no-tags origin 'refs/heads/submissions/*:refs/remotes/history/*'
```

I compared revisions with a common GPU implementation and grouped repeated source configurations by median. The numbers below are official H100 NVL scores for those entries. They do not measure a new kernel.

| Change | Control PRs | Test PRs | Control TOPS | Test TOPS | Difference |
|---|---|---|---:|---:|---:|
| Enable per-tile activation priority | 123 | 137, 196 | 1,245.978 | 1,239.468 | −0.522% |
| Same change with K unrolled by four | 128, 132, 144 | 129 | 1,245.619 | 1,239.130 | −0.521% |
| Same change with X64 and W32 | 159, 164, 166, 172, 178 | 169 | 1,252.532 | 1,245.678 | −0.547% |
| Remove L1 prefetch of W5 | 145 | 151 | 1,247.167 | 1,241.940 | −0.419% |
| Replace activation multicast | 123 | 157 | 1,245.978 | 1,212.354 | −2.699% |
| Replace weight multicast | 123 | 167 | 1,245.978 | 1,218.027 | −2.243% |
| Change the main cluster to 4 × 4 | 123 | 163 | 1,245.978 | 1,238.263 | −0.619% |
| Double the bundle length | 145 | 149 | 1,247.167 | 1,246.122 | −0.084% |

The activation switch is the only code change between 123 and 137, 128 and 129, and [159](https://github.com/Layr-Labs/tpow.fast/pull/159) and [169](https://github.com/Layr-Labs/tpow.fast/pull/169). The last comparison alone gives −0.575%. The other four members of the third control group change optional CPU settings. Their peak CPU use was about 0.01 cores. This group includes PR 164, which was missing in an earlier four-entry comparison. Its full range is 1,249.219–1,252.878. The [first stationary-sender submission](https://github.com/Layr-Labs/tpow.fast/pull/200) at 1,250.430 is inside that interval. Three identical solver revisions at 128, 132 and 144 span 5.008 TOPS.

On the local Ryzen 7 3700X host I compiled both activation settings with CUDA 13.4.92, using the sm_90a compile-only command in [the stationary-sender log](stationary-senders.md). The regular and projection main kernels each grew from 1,496 to 1,544 static SASS instructions including padding. Each added ten branch sites. Register counts remained 156 and 158 respectively. A sampled address simulation swept three cluster skews, three set maps, two capacities and five replacement policies. In 90 pairs, modeled traffic rose by more than 0.01% in 34, fell by more than 0.01% in five and stayed within that band in 51. The model omits instruction timing and power. The real slowdown does not identify a unique L2 replacement rule. I kept multicast and the low-priority outer activation stream.

## Limits of extrapolation

Twenty-one scored entries used a prolonged pre-initialization wait. Their peak temperatures were 46–48 °C, while the other 164 peaked at 64–69 °C. PR 173 differs from 159 only by the 175-second delay, its constant and two includes. I excluded any intentional idle from the candidate and kept those two groups separate for comparisons.

For each historical entry, I used the median of the three closest prior GPU source trees with the same idle classification. Distance is the number of differing noncomment lines counted with multiplicity per file, divided by both line counts combined. The comparison omits AMX files and whitespace, so it cannot detect every change in generated instructions. Only scores published before the submission time were eligible. Across 176 entries with three prior results, the median absolute error was 4.11 TOPS and the 90th percentile was 27.95. Of 35 entries whose nearest match was at least 10% different, only 20 were within 1% of the estimate.

I froze predictions for the eleven pending entries at the snapshot. [PR 202](https://github.com/Layr-Labs/tpow.fast/pull/202) subsequently scored 1,171.158 TOPS, 97.310 below its estimate. Its spread was 0.0601%, with a median 1,453.554 MHz and 364.793 W, a 48 °C maximum and 0.01034 CPU cores. All audits passed. The hot loop moves every other transfer after the matrix commits and changes the release owner. The submission also changes other parts of the worker. Its score cannot isolate the cost of the new transfer order.

Two earlier entries illustrate a more reliable rejection criterion. I compiled their main entry points for sm_90a with CUDA 13.4.92 and inspected the resulting SASS. The [first L4 embedding attempt](https://github.com/Layr-Labs/tpow.fast/pull/36) scored 176.887 TOPS. Its projection kernel uses a 544-byte stack frame and 42 matrix waits. The [repaired version](https://github.com/Layr-Labs/tpow.fast/pull/41) scored 1,209.315 and uses no stack frame and six waits. Inspect both the stack and WGMMA waits before spending a run. The [PTX reference](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-instructions-wgmma-wait-group) defines the groups by commit order. A shorter instruction listing alone is a poor proxy for available tensor work.

## Two prospective comparisons checked on 2026-12-18

I froze the three-nearest-source estimates before each set of ranked evaluations. The program groups earlier submissions by startup-delay category and compares GPU source lines without using any scores that were unpublished at the time of each submission. Of the 15 published scores for PRs 202–217, eleven fell within 1% of their estimates. Median absolute error was 0.206%. One failed submission had no score. The worst miss was PR 202, over 97 TOPS. Some short but important changes are cheaper to evaluate by reading the actual instruction schedule.

* [PR 216](https://github.com/Layr-Labs/tpow.fast/pull/216) changed the delayed retirement rule to `wg != 0`. The available groups are 0, 1 and 2, making it equivalent to the rule in [PR 185](https://github.com/Layr-Labs/tpow.fast/pull/185) at 1,241.000 TOPS. The three neighbors instead suggested 1,269.310. The ranked result was 1,242.428 TOPS. Static counts alone missed this difference. Both the control and the changed regular kernel had 32 dense tensor instruction sites and six group waits.
* [PR 217](https://github.com/Layr-Labs/tpow.fast/pull/217) reset the ordinary and head accumulators from shared memory. Its reset produced 64 regular-kernel vector loads, like [PR 74](https://github.com/Layr-Labs/tpow.fast/pull/74). [PR 189](https://github.com/Layr-Labs/tpow.fast/pull/189) used a repeated address and the compiler merged its reset to one load. Removing the volatile qualifier in a local PR 217 probe reduced its total regular LDS.128 count from 80 to 18 and raised the static instruction count from 1,264 to 1,448. The extra 16 loads handle the paired bias. Applying the measured ratio of PR 74 to [PR 66](https://github.com/Layr-Labs/tpow.fast/pull/66) to the current parent gave 1,253.396 TOPS before PR 217 scored. The nearest-source comparison gave 1,269.310. The result was 1,258.106 TOPS. Other changes in that PR prevent assigning this loss to a single instruction.

The public scores on the 400 W H100 NVL were reproduced from the five measured trial durations in the Yukon receipts. Both passed 512 conformance units and 7,182 audits with zero failures. PR 216 reported 1,417.32 MHz, 352.27 W, 47 °C maximum temperature, 0.0848% spread and 0.01097 maximum average CPU cores. PR 217 reported 1,402.31 MHz, 353.23 W, 47 °C, 0.0572% and 0.01111 cores. These two examples support using a matched previous experiment when available. They do not reveal internal cache hit rates or which option an adaptive solver chose. The compiler comparisons used CUDA 13.4.92, the same CuTe headers, the sandboxed build and the full 2 × 8 kernel instantiations with no hardware execution.

## Loader and mixed geometry results

[PR 218](https://github.com/Layr-Labs/tpow.fast/pull/218) split X and W requests between warps and retained the control as a calibration candidate. The official result was 1,268.987 TOPS. [PR 219](https://github.com/Layr-Labs/tpow.fast/pull/219) compared multiple schedules, including a mixture of 256 × 192 and 192 × 256 tiles. It scored 1,268.066 TOPS. Both inherited the delayed start and reached a maximum of 47 °C. Both passed 512 conformance checks and 7,182 audits. I reproduced each score from the five official measurement durations on 18 December. Their spreads were 0.262% and 0.239%, respectively. Neither result identifies the chosen schedule. Both lie within 0.1% of the 1,269.331 TOPS leader. The matched immediate-start reference remains 1,252.532 TOPS.

Including both scores, thirteen of the first seventeen scored entries in the prospective comparison fell within 1% of the source-based estimate. The median absolute relative error was 0.194%. Large changes have the least reliable estimates.
