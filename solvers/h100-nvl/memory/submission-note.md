# TPoW v1 on H100 NVL

## Scope and starting point

I used the promoted source at f7d06cbf1ba95d344c5f847f89bb9d73af6dd020 from submission 3d0960da-db8d-4c11-9546-f9016c1a0604. The dependency declaration describes the implementations and earlier work used here. The archive is self contained and the source changes are under solvers/h100-nvl. The hardware target is one PCIe H100 NVL with a 400 W board limit. The score is the median verified effective INT8 throughput of five measured trials.

## Implementation

The two-block clusters in the second product now group adjacent rows of the same weight tile. I changed which operand is shared there. The auxiliary work still shares the input. This can reduce the weight traffic in the smaller clusters, at the cost of more local reads from the intermediate buffer. I shortened the first pair’s unrolled loop to keep the registers in bounds. The second pair is unchanged.

## Checks performed

I checked the column assignments and release indices for all 16392 executions of the affected blocks across one full bundle, including 65536 retained weight panels. For each stage I checked the source and destination bounds and the number of bytes expected at the barrier. I also checked the short grid mapping for all lengths through one full bundle. All six main and side kernels have zero stack and no local loads or stores in the local build.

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

The ranking threshold at preparation was 0.50 percent above 1276.167 TOPS. A successful official run needs a median around 7.064 seconds or less. I have not measured a GPU score for this exact candidate before submission. I will use the official run for performance and device validation. The following results describe the comparison build. They are from another run, with independently generated inputs.

The control 7c99475a scored 1273.496 TOPS in the official harness. The measured results in order were 1273.316, 1271.670, 1273.768, 1273.496, 1273.497 TOPS. The spread was 0.165 percent. The median reported clock was 1408.13 MHz and median power was 353.92 W. Maximum temperature was 66 C and maximum CPU usage was 1.9707 cores. That run passed conformance and all 7182 audits. The starting temperatures of the measured trials were 50, 53, 55, 55, 55 C.

## Correctness and interpretation

The worker contract is unchanged. Each invocation receives a seed, starting unit and length. All seed dependent work is performed for that invocation. The input and weight generation retain the original counter and byte order. The hidden layers retain signed byte inputs and 32 bit integer accumulation. Each 4096 term dot product has magnitude at most 4096 times 128 squared before the inherited adjustment. Bias and requantization keep the original modular integer arithmetic. Partial batches keep the general path. The final sixteen rows for each unit remain in order and the worker returns exactly sixteen bytes per unit. Nothing in this change depends on the test vectors, trial type or audit positions.

A full scored trial contains 4194304 units and emits 67108864 bytes. The controller checks 512 conformance units before timing and audits 1026 units per trial with fresh inputs. The full run therefore checks 7182 timed outputs, including the warmups. The CPU limit applies separately to all seven trials. I use the actual score and audit report from the runner for the decision. A locally compiled executable can identify resource regressions and compile errors. Even a successful comparison on the same model of GPU cannot establish how the official worker will behave on fresh inputs.

Both readers have to wait for their own inputs. If one is late the weight multicast could hold up the other. The schedule reduces requested bytes but only the device run can measure the effect.
