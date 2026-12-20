# Matched CPU and GPU tests on 20 December 2026

## Environment

The second rental has an AMD EPYC 9654 and one NVIDIA H100 NVL with 95,830 MiB and a 400 W limit. The NVIDIA driver was 620.70.06, the toolkit was CUDA 13.4.92 (compiler.38855100_0), Rust was 1.97.0 and CUTLASS was ad7b2f5e84fcfa124cb02b91d5bd26d238c0459e. The judge used driver 595.112.07. Both the CPU model and device type now agree with the judge, but board power, cooling and clocks still differ. No device settings were changed. The container does not delegate worker cgroups or permit nested bubblewrap. I retained the harness process filter. All measurements on this host are unofficial.

I transferred the original f7d06cb solver and the earlier comparison executables together with their harness from the first host. I built new candidates on the second host with the same toolchain. I first ran the untouched solver with the full workload. The source changes in this experiment started only after this control. The [first host's records](matched-dec20.md) identify the earlier builds.

## Reproduction

The following commands use local build paths. The short run used the unmodified local-gpu profile. The gated run copied all H100 NVL workload settings including 400 W, 55 °C before each trial, two warmups, five measurements, 4,194,304 units, the 2.0-core budget and the 1,024 interior audits per trial. Only the development label, official flag and sandbox selection differ. Each full run used 512 conformance digests and 7,182 audited units. Short runs used 512 conformance digests and 1,032 audited units. The CPU, clock, power, spread and temperatures in the table are from the harness.

```sh
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
cargo build --locked --release --bin tpow-bench --bin tpow-kat --bin tpow-cpu-solver
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a "/workspace/bin/$name"
jq '.official=false|.sandbox="auto"|.name="local-gpu"' leaderboards/h100-nvl.json >/workspace/match.json
export TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64
# This setting is for local testing on a container without nested namespaces.
export TPOW_UNSAFE_NO_SANDBOX=1
# lb is leaderboards/local-gpu.json or /workspace/match.json
target/release/tpow-bench --leaderboard "$lb" --solver "/workspace/bin/$name" --out-dir "/workspace/reports/$tag" --note "$name unofficial $tag"
```

## Harness results

Peak fraction uses 1670.5 dense TOPS. All recorded runs passed conformance. Gate ranges cover both warmup and measured trials. The development profile has no gate. All scores in this table are unofficial.

|Run|TOPS|Peak %|Spread %|SM MHz|Watts|Max °C|Max cores|Gate °C|Throttle masks|Audits failed/total|
|---|---:|---:|---:|---:|---:|---:|---:|---|---|---:|
|cross4_1_ref|1235.083|73.93|1.114|1328.89|368.67|62.22|1.9706|28.22–51.19 (7/7)|0x4|0/7182|
|cross4_2_stripe34|1230.054|73.63|0.251|1322.59|368.70|66.22|1.9706|53.22–55 (7/7)|0x4|0/7182|
|cross4_3_vy32|1231.701|73.73|0.320|1317.41|367.89|66.22|1.9468|54.91–55 (7/7)|0x4|0/7182|
|cross4_4_vy32|1229.833|73.62|0.422|1315.13|368.58|66.41|1.9466|54.91–55 (7/7)|0x4|0/7182|
|cross4_5_stripe34|1223.654|73.25|0.089|1309.26|367.85|63.38|1.9705|54.31–54.75 (7/7)|0x4|0/7182|
|cross4_6_ref|1225.282|73.35|0.071|1315.93|369.21|61.75|1.9696|52.03–53 (7/7)|0x4|0/7182|

## Worker tests

I used an external local development script to feed the standard worker protocol to each build, one process at a time. I timed RUN through the last output byte. Each pass uses one fresh input for the whole group. A second pass reverses the order and changes the input. For quick, kbig and tail tests, the first input ends at the upper limit of the ABI. I verified the stream length, compared a hash of all bytes across builds and checked the first and last four digests of the reference against tpow-kat. The larger timing tests use random starts below 2^40, compare the full streams and wait for the integer NVML temperature to reach 55 °C or below after READY. The script samples NVML every 74 ms. Clock and board power below are sample means with four early and one late sample omitted when there are more than eight samples. These screens lack official CPU accounting, harness audits and throttle masks. The harness table above is the source for those values.

## Experiments and decisions

**Cross4, exact binary repeat.** I ran ref, stripe34, vy32, vy32, stripe34 and ref, in that order. The first ref warmup began at 28.22 °C and measured trials declined from 1241.71 to 1227.95 TOPS. The last ref warmup began at 52.09 °C. The score difference between these controls was 9.801 TOPS. Stripe34 varied by 6.400 TOPS. Vy32 measured 1231.701 and 1229.833, above the closing control by 6.419 and 4.551 TOPS but below the opening control. The medians of the two vy32 runs averaged 1230.767 versus 1230.183 for ref. All 42 trials reached the thermal gate. The gate is an upper bound, not a fixed starting temperature. There were also differences in sustained clocks. This is inconclusive for predicting ranked gains. The full timing and executable digests below allow comparison with the earlier machine.

## Replication detail

These are the five measured trials of each complete long comparison after the two warmups. The score is the median. Spread and device summaries above come from the full harness. No two trials in this table share a worker or a timed input.

|Run|Measured TOPS in chronological order|Solver executable SHA-256|
|---|---|---|
|cross4_1_ref|1241.707, 1236.371, 1235.083, 1229.502, 1227.954|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|cross4_2_stripe34|1232.108, 1230.679, 1230.054, 1229.026, 1229.427|`ceb226c858441c84de3cd6b754b11a6b1bfa8020787c1d14b91f8cd05bdd997f`|
|cross4_3_vy32|1231.701, 1232.816, 1231.578, 1231.749, 1228.877|`310d72416d3f5b84714563c315e059779847bb649cadaeb5146ad35c35f0876b`|
|cross4_4_vy32|1232.135, 1229.833, 1229.812, 1230.428, 1226.948|`310d72416d3f5b84714563c315e059779847bb649cadaeb5146ad35c35f0876b`|
|cross4_5_stripe34|1223.342, 1223.628, 1224.135, 1223.654, 1224.428|`ceb226c858441c84de3cd6b754b11a6b1bfa8020787c1d14b91f8cd05bdd997f`|
|cross4_6_ref|1225.398, 1225.025, 1225.282, 1225.610, 1224.746|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|

The following differences compare score medians in opposite orders. The smallest cross-run difference compares the slowest measured candidate trial with the fastest measured control in the four runs. These trials are observations on one card. They are correlated through thermal history. The minimum describes the observed trial range. It gives no guarantee about the next batch.

|Series|Candidate|First comparison %|Reverse comparison %|Ratio of sums, gain %|Smallest cross-run gain %|
|---|---|---:|---:|---:|---:|

### Source identity

The following hashes are for the complete tpow_solver.cu used in the corresponding local comparisons. The remaining nine source files are identical to f7d06cb.
