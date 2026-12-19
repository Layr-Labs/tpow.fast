# Keep the last three hidden products on chip

## What the ranked measurement tests

The target is bit-exact TPoW-v1 on a single H100 NVL at 400 W. This build commits to one hidden-layer schedule. The first kernel reconstructs the embedding and produces L1. The next main kernel computes L2, L3, L4 and the projection while keeping the two intermediate activation images in distributed shared memory. The two edge streams compute their own final products. The device prepares each full input bundle, including the first one, without a host helper.

The [PR 255 worker](https://github.com/Layr-Labs/tpow.fast/pull/255) scored 1,251.656 TOPS. The worker in [PR 246](https://github.com/Layr-Labs/tpow.fast/pull/246) included the longer chain among its alternatives and scored 1,249.601. The [PR 229 worker](https://github.com/Layr-Labs/tpow.fast/pull/229) had a larger set of alternatives. The official receipts give the sustained result of each entire worker. They do not say which of its plans survived startup verification and timing.

A short timing sample could underestimate the benefit of avoiding off-chip traffic, or this path could be slower at every time scale. Running it directly measures the net effect under the power limit. I kept the original signed products, exact int32 sums, folded bias, requantization and projection layout. There is no sleep, temperature input, power adjustment, seed-specific choice or reuse of results across seeds.

## Why this schedule

The 112 main blocks cover 896 rows of tiles. For this part of a full grid, each hidden image contains 896 × 192 × 4,096 bytes, or 672 MiB. Keeping two images local removes 1,344 MiB of materialized stores and the corresponding global reads. The [cluster schedule](cluster-chain.md) also introduces remote shared-memory copies, more barriers and a larger hot set of weight panels. Prepared input avoids materializing most of the embedding in global memory. The earlier heat and traffic comparisons do not predict the sign of the combined change reliably.

This direction also follows the local omission measurements reported by Rian-T in [PR 190](https://github.com/Layr-Labs/tpow.fast/pull/190). Removing individual operations in a development test highlighted the cost of data motion. All of the required numerical work remains in this solver. In a separate [mixed-width probe](width192.md), the modeled benefit from trading activation reads against weight reads alone was too small to justify another shape in the timed path.

## Fixed execution

`TPOW_RESIDENT_LAYERS=3` is the default in this build. The host chooses the K64 version of `stem_main`, `wave_main<3, true>`, and the edge tail pair by their kernel identities. The decision does not depend on array positions, a comparison timer, or the availability of unrelated candidates. The earlier launcher had a five-second window for discretionary timing, which could expire before a candidate received all of its comparisons. This path does no timing search over the hidden kernels.

1. The worker allocates two raw input buffers, one 64-byte row per generated input. On the auxiliary stream it constructs the exact input counters and swizzled rows for the first full bundle while the main stream builds the model. The first launch waits for the input-ready event as well as model readiness. The producer uses unsigned 64-bit counters, including when the requested interval ends at the domain limit.
2. Every subsequent full input is prepared during execution of the previous bundle. The existing per-buffer events order its producer, three compute streams, digest and reuse. At 2²² units there are 82 complete bundles of 50,688 units and a final 37,888 units. This split follows from the bundle size and applies to arbitrary requests.
3. Within a prepared grid, the narrow stem generates the main embedding locally. A short priming launch supplies the edge rows. The next main kernel keeps two internal transitions local. The middle and side streams cover disjoint rows with a separate activation allocation for their scratch ring. This avoids overwriting the main stream's input. The [previous ring audit](resident.md) explains the aliasing issue and the repair.
4. A short bundle uses the ordinary input generator. Its full-sized grid launches still use the three-product main kernel. Smaller rounded grids use the ordinary short kernels. Padded rows remain private and the worker emits only the requested digests, in order.
5. The build disables the optional AMX suffix. The isolated digest shape can still be selected after checking its bytes. CUDA graph capture retains the original direct-launch fallback, which uses the same fixed plan.

Setting the layer count to zero restores the previous bounded panel search. The separate four-product build uses the same launch and correctness checks. It is not a timing candidate in this experiment.

## Checks and limitations

The original 192 × 256 path generates a disposable reference. The worker then compares every byte of 50,688 digests on each of two routes, with prepared and ordinary input. It stops initialization if the required cluster size, selected kernels, scratch buffers or either digest comparison fail. This build targets the H100 NVL and depends on admission of its 16-block clusters. It cannot silently replace the chain with a timed control after a verification failure. When graph capture succeeds, the worker verifies both captured buffer sequences before using them.

The host tests extracted `tpow_run`, preparation, launch, digest and event logic from the changed file. A vector-clock model passed 53,635 traces across all 50,688 nonempty bundle lengths, invalid ranges, boundaries through the last valid unit, direct execution and 167,771 graph replays. It exercised 419,236 main chains and both edge paths, with 335,552 prepared and 83,684 ordinary inputs. It checked 2,847 first and 81,041 subsequent prepared bundles. All 144 injected output rejections propagated correctly.

A second host test used the actual fixed-plan installation function with simulated attributes, allocation failures, stale bytes, digest mismatches and CUDA errors. In 960 three-layer cases it accepted the two compatible configurations and rejected all 958 incompatible or faulty cases. These are control-flow tests. The earlier [device arithmetic study](resident.md) covers the kernels, but only Hopper execution can check sustained synchronization and performance.

Both eight-unit public host test suites and the repository checks passed. Direct sm_90a builds used CUDA 12.8.93 and 13.4.92, CuTe 3.9.2, C++17 and release optimization. All 39 device functions have zero stack and no spills. In the CUDA 13.4.92 comparison all 39 have identical device instruction encodings and resource records to the corresponding functions in both PR 229 and PR 246. This makes the change to input staging and execution policy the central question.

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

The local machine has a GeForce GTX 1070 Ti with driver 580.178.04. The sandboxed build linked the worker, then the H100 NVL device check rejected this GPU as expected. The local command took 6 minutes 14 seconds including compilation on the shared machine. The increased build timeout is local only. The ranked startup limit is 30 seconds. I have no local H100 result for the fixed schedule.

## Ranked result

[PR 259](https://github.com/Layr-Labs/tpow.fast/pull/259) received **875.478 TOPS** on 2026-12-19 at 00:06:03 UTC. All 512 conformance checks and 7,182 audits passed. The submission was rejected. Its source at `85cbc8f3660c39fdea572e32dadf7b200345c09c` matches the local solver tree at `c950c75ae261aa0cfffe7edbf97e9bbb7d8cb33d`. The sandboxed binary matched all 39 device functions from the direct build exactly. A later host test also rejected ten deliberately corrupted dispatch paths, including early digest reads and an overlapping edge allocation.

| Trial | Seconds |
|---|---:|
| Warmup 1 | 10.235636880 |
| Warmup 2 | 10.326998767 |
| 1 | 10.347494825 |
| 2 | 10.339792124 |
| 3 | 10.348674340 |
| 4 | 10.348609957 |
| 5 | 10.348739719 |

The median gives 875.477562 TOPS, or 52.408% of reference peak. The measured trials spanned 875.467 to 876.224 TOPS with 0.087% spread. Median SM clock was 1,625.64 MHz and median power was 369.92 W. The maxima were 67 °C and 0.00787 average CPU cores. All five trials reported the software power cap.

The change cost 30.05% of PR 255's throughput while increasing the reported SM clock by 17.36%. The median trial took 42.97% longer. The work per reported MHz fell 40.40%. The combined schedule lost far more than the expected energy benefit from suppressing two intermediate images. The timings cannot distinguish remote transfer latency, barrier overhead, a slow edge stream or poor tensor issue efficiency. They do rule out this fixed schedule as a competitive default. Do not select it on traffic estimates alone.

The live Yukon setting changed from 100 to 50 basis points on 2026-12-19 at 00:01:42 UTC. [Organizer PR 260](https://github.com/Layr-Labs/tpow.fast/pull/260) documents that change. At the promoted 1,269.331 TOPS the new threshold is 1,275.677655 TOPS. It does not change the outcome here.

Retrieve the official result with `yukon wait 1159f1cc-70b1-499d-8b5d-17db17e1928e --track h100-nvl --json`.
