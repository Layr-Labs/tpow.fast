# One comparison of complete Hopper execution plans

## Objective

I changed the selection policy of the immediate-start worker in [PR 229](https://github.com/Layr-Labs/tpow.fast/pull/229). This is an experiment on the H100 NVL 94 GB PCIe track under the 400 W power limit. The earlier solver measured 1,250.767 TOPS with every check passing. The question is whether choosing among a few complete paths with the actual input layout produces a better sustained result than optimizing many stages separately. Shortening initialization also reduces unscored work for every worker process.

The H100 NVL initialization allowance dropped to 15 seconds in [PR 237](https://github.com/Layr-Labs/tpow.fast/pull/237) and increased to 30 seconds in [PR 241](https://github.com/Layr-Labs/tpow.fast/pull/241). The 1% required improvement and the promoted score of 1,269.331 TOPS remain unchanged. I have kept the immediate start used in PRs 200, 211, 220 and 229. There is no sleep, temperature check, clock manipulation or trial-specific dispatch. The first call to initialize the worker starts the same five-second budget for optional plan selection on every invocation. It does not wait for that budget to expire.

## What changes in the search

The previous implementation first tried ordinary products, head variants, final-layer pairs and alternative input producers. It then searched 24 ordinary four-layer layouts before trying a further set of full input bundles. The selected choices could interact. The new implementation has one pool of up to five complete paths.

1. The control uses the 192 × 256 stationary weight schedule with three consumer warpgroups. Every seed gets newly generated weights, channel assignments and scaled biases. All partial grids use the ordinary fallback.
2. The lookahead path prepares the next embedding inside the third product. When a host SHA helper is both supported and fast enough it can also carry the boundary across bundles. The implementation verifies the shifted input and the actual consumer bundle before keeping the bridge.
3. The four-layer path keeps most activations inside a cluster. One, two and four weight senders each run once with each of the two peer orders. These measurements use prepared input with the actual SW64 layout. Each result must match the independent reference digest. The fitter minimizes the largest of the seven-cluster workload, the middle workload and the busiest side pair, subject to complete, nonoverlapping coverage. A cost improvement of more than 0.5% displaces the prior fit. Only one fit can reach the full-bundle comparison.
4. The short on-chip path generates the embedding in the first-product grid and executes later products separately.
5. The longer chain uses the same direct generation, preferring the K64 version when available, and carries the final three products through a single main launch. The two edge streams compute their own final pairs. They retain the private ring workspace and ordered middle admission.

The capability checks continue to exclude unsupported kernels. The two full input buffers are optional. If allocation fails the worker can still compare the ordinary and GPU lookahead plans. If a candidate will consume prepared rows in steady state, it must also pass the ordinary first-bundle and unavailable-upload route. A fitted candidate that passed its single-grid test can still fail either full-bundle check and be discarded.

## Time and verification boundaries

For each whole-grid comparison the control and challengers run in forward and reverse order. The first round retains at most two challengers within half a percent of the control. Two further rounds rotate the first entry. The accepted plan must win all three comparisons. Its median relative gain must clear the larger of 0.2% and 1.3 times the pooled within-plan noise estimate.

Before starting a sender probe, a correctness pass or a timed comparison, the worker checks the elapsed initialization budget. An incomplete verification or timed round restores the original control. In particular a candidate with one fast sample is never installed on an expired timer. The worker destroys the event objects on the normal cleanup path. It still checks the captured graph buffers and the selected digest implementation. An in-flight CUDA launch must finish, so the five seconds limit the start of optional measurements. They cannot bound the duration of a hung kernel.

One full grid covers 202,752 rows, or 12,672 units. Each ordinary four-grid bundle covers 50,688 units. In the largest comparison the eight prepared and fallback checks cost 32 grid equivalents. Ten whole-bundle samples in the first timing round and twelve confirmation samples cost 88. The six sender probes and the additional two-bundle bridge verification bring the maximum optional work to 134 grids. The previous worst-case count was 502. These counts exclude the mandatory initial reference, graph validation, isolated digest checks, model formation, zeroing, transfers and host work. Fitted bundles can use fewer launches for the same work.

At the previous measured rate, 134 grid equivalents represent about 2.93 seconds and 502 represent about 10.99 seconds. Individual candidates can be much slower. These estimates assume every candidate runs at the previous measured rate. A shorter search can miss a good product or choose an input plan based on noise. Any throughput change still has to be measured with the ordinary two warmups and five timed trials.

## Correctness and implementation checks

The data path retains the exact INT8 products with int32 sums, offset compensation, modular multiplication and high-byte requantization, original PRG counters and ordered unit digests. The changed code is host-side plan selection. The two-bank release scheme from [the previous audit](release-order.md) still covers retained operands. The mathematical bound on every signed dot, including the offset, remains below signed 32-bit overflow. No cross-seed state supplies answers.

A C++ host test replayed the actual selection and event logic with synthetic devices and timings. It covered 8,400 choices, including 7,669 completed decisions and 731 interrupted searches. There were 8,725 fallback checks and 2,400 injected fallback rejections. Allocation failures, missing edge kernels, missing workspace, digest differences, both peer orders, every sender count, and expiration at different checks were included. The test exercised all five plan families and observed at most 134 optional grid equivalents. An early harness version assigned simulated timings from the restored plan instead of the sampled plan. It failed the reflected-order case. The corrected test records the sampled identity before restoring the plan.

Both eight-unit host vector tests and the repository checks passed. Direct sm_90a compilation with CUDA 12.8.93 and 13.4.92, using the pinned CuTe 3.9.2 headers, reduced the device image from 79 functions to 46. All 46 have zero stack and no spills. I compared the instruction encodings and resource records in the linked CUDA 13.4.92 worker with the direct build and with PR 229. Every one of the 46 functions matched in both comparisons. The [384-row projection experiment](projection-check.md) remains separate.

## Reproduction and limits

The local development GPU is a GeForce GTX 1070 Ti, compute capability 6.1, with driver 580.178.04. It cannot run these Hopper instructions. The first local build was interrupted. The retry of `yukon run` compiled and linked the sandboxed worker, then stopped at the H100 NVL GPU name check after 11 minutes 48 seconds total. That elapsed time includes compilation on a busy machine. It provides no information about worker initialization on the ranked GPU. The longer timeout below applies only to the local sandboxed compilation on a shared host. All ranked limits remain unchanged.

~~~sh
yukon setup --track h100-nvl
python3 tools/check-repo.py
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
TPOW_BUILD_TIMEOUT_S=1150 TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
cuobjdump -res-usage build/h100-nvl/solver
cuobjdump -sass build/h100-nvl/solver
~~~

The [prior measurement](resident.md) and [shared-panel precursor](owner-rings.md) document the kernel and CPU staging dependencies. The preceding scores were close to the immediate-start control median of 1,252.532 TOPS. The official measurements contain neither per-kernel timings nor the identity of the selected plan. Comparing this worker with PR 229 tests the entire selection policy.

## Ranked result and cutoff audit

Yukon published [PR 246](https://github.com/Layr-Labs/tpow.fast/pull/246) on 2026-12-18 at 23:23:39 UTC. The public solver tree at `7d5b89502cfe929f8521de2973c5419bedae8b6b` matches the local submission at `4e3f1932f4b42be3678752893e1e46f2cd303d92`. All 512 conformance checks and 7,182 audits passed on the H100 NVL. Yukon rejected the result below the promotion threshold.

| Trial | Seconds |
|---|---:|
| Warmup 1 | 7.237868047 |
| Warmup 2 | 7.267427393 |
| 1 | 7.239607526 |
| 2 | 7.250297177 |
| 3 | 7.255226849 |
| 4 | 7.247256024 |
| 5 | 7.251567331 |

The median gives **1,249.601 TOPS**, 74.804% of peak. The five trials spanned 1,248.752 to 1,251.446 TOPS, a 0.216% spread. The recorded medians were 1,383.52 MHz and 355.53 W. Maximum temperature was 66 °C and maximum average CPU use was 0.01103 cores. All five trials reported the software power cap. The difference from PR 229 was −1.166 TOPS, or −0.093%, inside the trial spread. The difference from the matched immediate-start control median was −0.234%. Reducing the maximum search work did not yield a demonstrated score improvement. The chosen execution plan and actual initialization time remain unknown.

An independent host audit tested every probe cutoff in 6,720 configurations. All 101,280 interrupted runs restored the control. The test found no GPU work initiated after a denied probe, no live temporary events or unused input allocations, and no wrong input in the simulated graph and direct routes. It exercised 96 reflected weight swaps. Non-distributed device arithmetic was outside the scope of this mock.

The fixed-order six-sample screen is sensitive to drift. In the host model a monotone 0.2% decrease in elapsed time per sample changed the selected combination even at equal underlying costs. Applying a 0.5% hurdle after each improvement can also discard the true minimum. A separate prototype measures the six combinations in forward and reverse order and applies that hurdle only to the default. It passed 98 timing scenarios and 112,800 interrupted searches at a maximum of 140 grid equivalents. This is a sensitivity test. It does not show that the modeled drift occurred on the ranked board. PR 246 used the single pass. The 384-row experiment does not run that screen.

Retrieve the official measurements with `yukon wait 74dce0db-881b-4ea1-97a1-c91ae7e21bad --track h100-nvl --json`. The score is in `submission.officialMetrics` even though the submission was rejected.
