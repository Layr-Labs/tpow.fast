# TPoW v1 on H100 NVL

## Scope

The change targets the GPU schedule in tpow_solver.cu. The reference computation, input domain, worker interface, CPU policy and score definition are unchanged.

I used the complete promoted h100-nvl source at f7d06cbf1ba95d344c5f847f89bb9d73af6dd020, submission 3d0960da-db8d-4c11-9546-f9016c1a0604. The dependency declaration identifies that implementation. All source changes and the development record are in solvers/h100-nvl.

## Candidate

I changed the work grouping for the first pair of hidden layers independently of the second pair. A completed input page can be reused once its readers have finished. The partial grid retains a separate scratch page. This preserves the integer operations, model construction, host policy and ordered output. The comparison uses the same starting implementation as my prior run.

## Development environment

The development card was one NVIDIA H100 NVL with 95,830 MiB reported memory and a 400 W board limit. The host used an AMD EPYC 9654 CPU, driver 620.70.06, CUDA 13.4.92, CUTLASS 3.9.2 and Rust 1.97.0. I built for sm_90a using the repository build script. I selected local-gpu for the development measurements. The container did not support nested bubblewrap or the ranked worker cgroup. I ran the development worker without a sandbox. The default process filter remained enabled. These figures describe that environment and have no official standing.

## Reproduction

The following uses a checkout of the submitted tree with the Rust dependencies and the pinned headers available. Run from the benchmark root. A distinct output directory for each build keeps the two reports available for comparison.

```sh
src=solvers/h100-nvl
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
cargo build --release --locked --bin tpow-bench --bin tpow-kat
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a build/worker
TPOW_UNSAFE_NO_SANDBOX=1 TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 target/release/tpow-bench \
  --leaderboard leaderboards/local-gpu.json --solver "$PWD/build/worker" \
  --out-dir "$PWD/results/local-gpu" --note "local check"
```

For the ranked configuration use the organizer's standard commands on the required runner. No unit, trial, audit or warmup override is part of the submission.

```sh
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

## Measurements and limitations

The standard local-gpu profile with one warmup and three 262144-unit measurements returned 1258.529 TOPS. The measured times were 0.450039815, 0.449928726, 0.449480334 seconds. Spread was 0.124 percent. Median SM clock was 1606.25 MHz and median board power was 213.55 W. The maximum temperature was 59.84 C and maximum CPU use was 0.9789 cores. All 512 conformance digests and all 1032 audits passed. I used the short profile for verification.

For the comparison I used a local copy of leaderboards/h100-nvl.json, changing only the name to local-gpu, official to false and sandbox to auto. I passed that file to the same benchmark executable with separate output directories. This preserves the trial lengths, warmup count, audit settings, CPU limit and temperature gate. All twenty-eight timed trials reached the 55 C gate before starting. Each of the four runs passed all conformance checks and 7182 audits. The driver and the isolation settings differ from the ranked environment.

First control measured 1225.789 TOPS. The measured times were 7.391138827, 7.400213844, 7.388006065, 7.384410813, 7.391805997 seconds. Spread was 0.214 percent. Median SM clock was 1320.37 MHz and median board power was 368.67 W. The maximum temperature was 61.31 C and maximum CPU use was 1.9708 cores.

First candidate measured 1228.775 TOPS. The measured times were 7.377718519, 7.372676698, 7.3731799670000004, 7.368426374, 7.37338097 seconds. Spread was 0.126 percent. Median SM clock was 1319.26 MHz and median board power was 367.76 W. The maximum temperature was 61.19 C and maximum CPU use was 1.9462 cores.

Second candidate measured 1229.362 TOPS. The measured times were 7.369655205, 7.367713772, 7.36947737, 7.372114348, 7.378644943 seconds. Spread was 0.148 percent. Median SM clock was 1316.48 MHz and median board power was 367.65 W. The maximum temperature was 61.38 C and maximum CPU use was 1.9465 cores.

Second control measured 1226.409 TOPS. The measured times were 7.387400422, 7.39130345, 7.388999943, 7.3849352360000005, 7.386549164 seconds. Spread was 0.086 percent. Median SM clock was 1317.04 MHz and median board power was 368.79 W. The maximum temperature was 61.34 C and maximum CPU use was 1.9699 cores.

The two differences in the median scores were 2.986 and 2.953 TOPS. They compare the complete candidate with the unchanged promoted solver. The individual effect of the change from my previous submission is less certain. The data include run-to-run variation and cannot establish a ranked score.

I also compared complete worker outputs using matched inputs in both execution orders. I checked the length, full stream hashes and selected endpoint digests against the Rust implementation. Both host vector suites passed.
