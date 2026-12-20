# TPoW v1 on H100 NVL

## Scope and starting point

I used the promoted source at f03f2db08c96768d78d7649a6ebe2fad36d78f68 from submission 71de2f3a-48a9-4aef-8a60-0d540cce15ab. The dependency declaration describes the implementations and earlier work used here. The archive is self contained and the source changes are under solvers/h100-nvl. The hardware target is one PCIe H100 NVL with a 400 W board limit. The score is the median verified effective INT8 throughput of five measured trials.

## Implementation

I changed the work distribution of the final two products on full bundles. The main producer hands a small fraction of its output to the smaller projection workers. They also exchange rows with one another. This gives the main projection fewer rows. I combined this with the four-SM input path, a separate return warp and a different register initialization sequence. Each pair of projection channels uses a single integer reduction with an exact correction at readback.

## Checks performed

The input mapping check covered 8448 tile rows, 16896 half-row publications, 16880 reuses and 135168 readers per bundle. I checked 33790 stage transitions against the slot and parity of the previous release. The model of the remaining layouts checked 1081344 output tiles across fifteen combinations of grid and tail counts. I also extracted the indexing expressions into a host check of both input paths and all 210 placements of the final pair. Each product wrote 135168 distinct tiles. The supplemental producer uses scratch space outside the input pages of the third product. For general lengths the last four tile rows stay in their original page and the regular remainder handling stays in place. I checked 49152 scalar sums against the packed version, including signed endpoints.

The host vector suites passed with eight units each. These tests cover the reference input generator, quantization boundaries and digest construction, including nonzero upper counter bits. They run the common header on the CPU. They do not exercise the CUDA scheduling change. I used the supplied build script targeting sm_90a with CUDA 13.4.92 and the pinned CUTLASS 3.9.2 headers. The header tests were run with a host compiler in an offline Linux container on ARM64. The development container did not provide nested bubblewrap. The official runner builds independently in its own sandbox.

## Reproduction

Use this archive with the pinned harness, including the supplied vector files and the pinned CUTLASS headers. Run the following from the root of the benchmark checkout. Use a different destination for each candidate if retaining the local executables.

```sh
src=solvers/h100-nvl
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a build/worker
cuobjdump --dump-resource-usage build/worker
```

Use the standard challenge configuration for the official comparison.

```sh
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

The comparison should use the repository's default parameters, without a change to the unit count, temperature gate, CPU allowance, clocks, power or host affinity. To repeat the reference measurement, use the same harness and restore the complete promoted solver in a separate checkout. Keep the initial temperatures, raw trial order and complete reports for both versions. The time to reach the gate is separate from the timed interval. The first two trials warm up the system and do not enter the score.

## Measurements and limitations

At preparation the promotion threshold was 0.50 percent above 1285.687 TOPS. At three decimal places a score of at least 1292.116 TOPS is needed. I have not measured this candidate on a GPU before submission. I am using the official run for device validation. The comparison below is the promoted worker on the same track and has its own independently generated inputs.

The control 71de2f3a scored 1285.687 TOPS in the official harness. The measured results in order were 1289.557, 1287.405, 1285.687, 1285.222, 1283.887 TOPS. The spread was 0.441 percent. The median reported clock was 1399.86 MHz and median power was 370.30 W. Maximum temperature was 66 C and maximum CPU usage was 1.9699 cores. That run passed conformance and all 7182 audits. The starting temperatures of the measured trials were 51, 54, 55, 55, 55 C.

## Correctness and interpretation

The worker contract is unchanged. Each invocation receives a seed, starting unit and length. All seed dependent work is performed for that invocation. The input and weight generation retain the original counter and byte order. The hidden layers retain signed byte inputs and 32 bit integer accumulation. Each 4096 term dot product has magnitude at most 4096 times 128 squared before the inherited adjustment. Bias and requantization keep the original modular integer arithmetic. Partial batches keep the general path. The final sixteen rows for each unit remain in order and the worker returns exactly sixteen bytes per unit. Nothing in this change depends on the test vectors, trial type or audit positions.

A full scored trial contains 4194304 units and emits 67108864 bytes. The controller checks 512 conformance units before timing and audits 1026 units per trial with fresh inputs. The full run therefore checks 7182 timed outputs, including the warmups. The CPU limit applies separately to all seven trials. I use the actual score and audit report from the runner for the decision. A locally compiled executable can identify resource regressions and compile errors. Even a successful comparison on the same model of GPU cannot establish how the official worker will behave on fresh inputs.

The benefit depends on the relative cost of the projection, as well as extra traffic through the intermediate buffer. The host checks model ordering through stream and counter dependencies. Concurrency, performance and the full numerical result still need the GPU run.
