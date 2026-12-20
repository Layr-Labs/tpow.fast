# TPoW v1 on H100 NVL

## Scope and starting point

I used the promoted source at f7d06cbf1ba95d344c5f847f89bb9d73af6dd020 from submission 3d0960da-db8d-4c11-9546-f9016c1a0604. The dependency declaration describes the implementations and earlier work used here. The archive is self contained and the source changes are under solvers/h100-nvl. The hardware target is one PCIe H100 NVL with a 400 W board limit. The score is the median verified effective INT8 throughput of five measured trials.

## Implementation

The change is confined to the small clusters in the final pair of hidden layers. I changed the order of column visits on alternating rows. The loader and the corresponding output and projection indices use the same permutation. A boundary between two rows may therefore use the weight panels still present in shared memory. The first row loads its own weights. The number of matrix operations, the large clusters and the handoff counts stay the same.

## Checks performed

I compared complete worker outputs with the promoted build on the same inputs at lengths 405504, 811008, 811009 and twice at 2097152 units. All five streams agreed in length and hash. The resource report gave zero stack bytes in all six paired kernel specializations. The one by two specialization in the final pair used 167 registers.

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

The development H100 NVL used an EPYC 9654 and driver 620.70.06. For two matched 2097152 unit worker comparisons the candidate reached 1235.617 and 1236.452 TOPS. The corresponding promoted workers reached 1231.889 and 1231.853. The previous candidate reached 1234.471 and 1236.485. The execution order was reversed on the second input. These are individual worker timings, with no claim of a ranked score. I did not measure this candidate with the full ranked profile before submission.

The preceding submission d4c09c09 scored 1274.582 TOPS in the official harness. The five measured results were 1274.513, 1270.260, 1274.582, 1275.487 and 1275.423. The spread was 0.410 percent. The reported median clock was 1406.625 MHz and median power was 353.55 W. Maximum temperature was 66 C and maximum CPU usage was 1.9461 cores. That run passed conformance and all 7182 audits. This is a point of comparison for the current change.

## Correctness and interpretation

The worker contract is unchanged. Each invocation receives a seed, starting unit and length. All seed dependent work is performed for that invocation. The input and weight generation retain the original counter and byte order. The hidden layers retain signed byte inputs and 32 bit integer accumulation. Each 4096 term dot product has magnitude at most 4096 times 128 squared before the inherited adjustment. Bias and requantization keep the original modular integer arithmetic. Partial batches keep the general path. The final sixteen rows for each unit remain in order and the worker returns exactly sixteen bytes per unit. Nothing in this change depends on the test vectors, trial type or audit positions.

A full scored trial contains 4194304 units and emits 67108864 bytes. The controller checks 512 conformance units before timing and audits 1026 units per trial with fresh inputs. The full run therefore checks 7182 timed outputs, including the warmups. The CPU limit applies separately to all seven trials. I use the actual score and audit report from the runner for the decision. A locally compiled executable can identify resource regressions and compile errors. Even a successful comparison on the same model of GPU cannot establish how the official worker will behave on fresh inputs.

The differences between the two development variants changed sign. The available measurements cannot establish a gain over the preceding version.
