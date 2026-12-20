# Gated H100 NVL comparisons, 20 December 2026

## Local environment

One NVIDIA H100 NVL 95,830 MiB at 400 W on an AMD EPYC 9V84 host, driver 620.70.06, Rust 1.97.0 and CUTLASS ad7b2f5e84fcfa124cb02b91d5bd26d238c0459e. The first two controls used CUDA 13.4.59. The remaining builds used CUDA 13.4.92, including nvcc compiler.38855100_0 as on the judge. Both ref and base use unchanged f7d06cb. The previous best mix4 is submission 11ae5021.

These are unofficial development measurements. The container denied nested bubblewrap and did not delegate a writable worker cgroup. I retained the default process filter. The judge uses another driver and CPU and the official isolation settings. Inputs came from the harness. No GPU settings were changed.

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

For ref on a 912,385-unit input I used `nsys profile --force-overwrite true --sample=none --cpuctxsw=none --cuda-graph-trace=node -t cuda --output=/workspace/traceref ./bin/ref <profile.in` in the development workspace. The input consists of PARAMS and RUN lines with fresh random data. The median main kernel times from `nsys stats -r cuda_gpu_kern_sum --format csv traceref.nsys-rep` were 83.081 ms for layers 1 and 2 and 84.358 ms for layers 3 and 4. The first pair's side kernel took 83.589 ms. The embedding kernel median was 2.219 ms. These streams overlap within a layer pair. A first attempt tracing child processes produced no kernel data. Nsight Compute application replay returned error 11. No NCU counters were obtained.


## Harness results

Peak fraction uses 1670.5 dense TOPS. All recorded runs passed conformance. Gate ranges cover both warmup and measured trials. The development profile has no gate. All scores in this table are unofficial.

|Run|TOPS|Peak %|Spread %|SM MHz|Watts|Max °C|Max cores|Gate °C|Throttle masks|Audits failed/total|
|---|---:|---:|---:|---:|---:|---:|---:|---|---|---:|
|base|1309.357|78.38|0.604|1628.18|190.22|38.78|1.7278|–|0x4|0/1032|
|initial|1265.823|75.78|0.772|1361.77|366.18|59.91|1.9700|30.16–49.44 (7/7)|0x4|0/7182|
|start_1_ref|1262.185|75.56|0.582|1357.41|366.50|64.34|1.9702|43–54.5 (7/7)|0x4|0/7182|
|ctl_1_mix4|1269.092|75.97|0.523|1357.59|365.62|64.91|1.9694|49.72–54.94 (7/7)|0x4|0/7182|
|devabba1_1_stripe34|1294.962|77.52|0.718|1615.91|200.21|62.19|1.7289|–|0x4|0/1032|
|abba1_1_ref|1265.407|75.75|0.123|1364.05|366.59|65.03|1.9699|51.78–54.94 (7/7)|0x4|0/7182|
|abba1_2_stripe34|1269.669|76.01|0.104|1357.12|367.27|65.06|1.9711|54.78–54.97 (7/7)|0x4|0/7182|
|abba1_3_stripe34|1270.032|76.03|0.124|1362.91|365.90|65.06|1.9699|54.78–55 (7/7)|0x4|0/7182|
|abba1_4_ref|1264.236|75.68|0.090|1364.23|366.44|65.19|1.9711|54.75–55 (7/7)|0x4|0/7182|

## Worker tests

I used an external local development script to feed the standard worker protocol to each build, one process at a time. I timed RUN through the last output byte. Each pass uses one fresh input for the whole group. A second pass reverses the order and changes the input. For quick and kbig tests, the first input ends at the upper limit of the ABI. I verified the stream length, compared a hash of all bytes across builds and checked the first and last four digests of the reference against tpow-kat. The larger timing tests use random starts below 2^40, compare the full streams and wait for the integer NVML temperature to reach 55 °C or below after READY. The script samples NVML every 74 ms. Clock and board power below are sample means with four early and one late sample omitted when there are more than eight samples. These screens lack official CPU accounting, harness audits and throttle masks. The harness table above is the source for those values.

**pair0** ran `python3 screen.py long ref mix4` for 4194304 units. All 4 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|ref|1266.672, 1264.163|75.75|0.198|1318.43|385.13|65|
|mix4|1270.785, 1271.194|76.08|0.032|1316.21|385.09|65|

**g1quick** ran `python3 screen.py quick ref mix4 one0 one4 one8 one9 blocka` for 202753 and 304128 units. All 14 streams matched.

**g1** ran `python3 screen.py long mix4 one0 one4 one8 one9` for 4194304 units. All 10 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1267.306, 1270.312|75.95|0.237|1312.34|384.68|65|
|one0|1263.691, 1266.91|75.74|0.254|1307.88|384.82|65|
|one4|1269.501, 1266.756|75.91|0.216|1317.19|385.14|65|
|one8|1265.85, 1264.066|75.72|0.141|1317.04|385.65|65|
|one9|1266.137, 1266.568|75.81|0.034|1320.09|384.99|65|

**g1r** ran `python3 screen.py long one4 mix4 ref` for 4194304 units. All 6 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|one4|1265.065, 1268.096|75.82|0.239|1310.19|384.99|65|
|mix4|1270.05, 1269.723|76.02|0.026|1317.03|385.37|65|
|ref|1264.073, 1263.586|75.66|0.039|1317.20|385.22|65|

**g2q** ran `python3 screen.py quick ref split2 split3 split4 split6 splitn nsat` for 202753 and 304128 units. All 14 streams matched.

**g2** ran `python3 screen.py mid mix4 split2 split3 split4 split6 splitn nsat` for 2097152 units. All 14 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1274.91, 1275.272|76.33|0.028|1316.43|374.41|64|
|split2|1272.036, 1271.946|76.14|0.007|1319.48|373.77|64|
|split3|1272.861, 1272.668|76.19|0.015|1315.18|373.70|64|
|split4|1272.667, 1271.499|76.15|0.092|1315.55|373.71|64|
|split6|1272.284, 1272.455|76.17|0.013|1314.49|373.49|64|
|splitn|1271.787, 1270.217|76.09|0.124|1319.30|373.04|64|
|nsat|1274.537, 1274.429|76.29|0.008|1314.28|373.36|64|

**g3q** ran `python3 screen.py quick ref lca gpra hflux hfast hwire hkeep hbias` for 202753 and 304128 units. All 16 streams matched.

**g3** ran `python3 screen.py mid mix4 lca hflux hwire hkeep` for 2097152 units. All 10 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1277.43, 1273.079|76.34|0.341|1320.71|371.12|64|
|lca|1275.041, 1273.766|76.29|0.100|1315.89|373.38|64|
|hflux|1276.249, 1274.496|76.35|0.137|1316.25|372.67|64|
|hwire|1275.817, 1274.696|76.34|0.088|1316.61|374.00|64|
|hkeep|1274.044, 1272.972|76.24|0.084|1317.68|372.37|64|

**g4q** ran `python3 screen.py quick ref same stripea stripeb xor1 stripe34 inter` for 202753 and 304128 units. All 14 streams matched.

**g4** ran `python3 screen.py mid mix4 same stripea stripeb xor1 stripe34 inter` for 2097152 units. All 14 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1275.566, 1273.855|76.31|0.134|1317.86|373.78|64|
|same|1274.464, 1271.943|76.22|0.198|1314.74|373.37|64|
|stripea|1274.116, 1274.261|76.28|0.011|1315.18|374.26|64|
|stripeb|1273.856, 1273.838|76.26|0.001|1313.75|373.87|64|
|xor1|1271.666, 1271.901|76.13|0.018|1313.02|373.06|64|
|stripe34|1274.352, 1274.231|76.28|0.009|1315.18|373.35|64|
|inter|1272.669, 1270.175|76.11|0.196|1311.53|373.87|64|

**lead1** ran `python3 screen.py long mix4 hflux stripe34` for 4194304 units. All 6 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1264.647, 1269.412|75.85|0.376|1308.95|385.34|65|
|hflux|1267.274, 1269.298|75.92|0.160|1313.16|385.36|65|
|stripe34|1270.6, 1269.555|76.03|0.082|1315.22|385.24|65|

**g5q** ran `python3 screen.py quick ref pace1 pace2 pace3 pace4 pace5 pace6 pace7` for 202753 and 304128 units. All 16 streams matched.

**g5** ran `python3 screen.py mid mix4 pace1 pace2 pace3 pace4 pace5 pace6 pace7` for 2097152 units. All 16 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1277.334, 1273.307|76.34|0.316|1313.93|374.13|64|
|pace1|1274.858, 1275.973|76.35|0.087|1317.14|373.36|64|
|pace2|1271.817, 1274.162|76.20|0.184|1315.93|374.25|64|
|pace3|1273.758, 1273.14|76.23|0.049|1318.39|373.37|64|
|pace4|1272.527, 1273.525|76.21|0.078|1316.25|373.67|64|
|pace5|1271.325, 1274.767|76.21|0.270|1317.39|372.88|64|
|pace6|1273.392, 1271.741|76.18|0.130|1314.21|373.59|64|
|pace7|1274.368, 1272.768|76.24|0.126|1314.46|373.23|64|

## Experiments and decisions

**g1 and g1r.** I combined three producer releases into one after all 384 threads arrived. One0, one4 and one8 use a different waiting warp. One9 uses an earlier arrival. Blocka synchronizes every warp and uses a 264-byte stack on the main final pair. One4 won once, then lost in reverse and lost in both directions on repeat. Reverted.

**g2.** I issued a prefix of the output projection while preparing its remaining inputs. The split number is the count of early slices out of eight. Splitn also removes saturation and nsat isolates that choice. The proven bound on the dot products permits both forms. No split beat the control in both orders. Reverted.

**g3.** Lca changes the projection weight load. Gpra uses a register for the last pair's accumulator reset. Hflux, hfast, hwire, hkeep and hbias redistribute shared loads and register moves around the reduction instructions. Gpra, hfast and hbias each used a 264-byte stack on the 4 by 4 final pair. Hflux came close, then lost one direction of the longer check. Reverted.

**g4 and lead1.** Same writes the second layer output over the consumed input. Its partial grid uses the spare page. Stripea interleaves two intermediate slots per row in both pairs. Stripeb adds the in-place path. Xor1 and inter change the slot permutation. Stripe34 applies the row pairing only to layers 3 and 4. The two intermediate slots for a fixed logical row are adjacent. Producer and consumer use the same bijection. Stripe34 lost one half-length comparison, then won both full-length worker checks by unequal margins. The full harness decides whether to keep it.

**g5.** Pace1 through pace7 vary the rows using delayed retries after a relaxed load and a successful acquire fence. The variants include a growing retry interval and an earlier producer check. No variant beat mix4 in both orders. Reverted.

**Full comparison 1.** The short profile was used for validation. For the full workload the promoted control and stripe34 scored 1265.407 and 1269.669 TOPS. In reverse order they scored 1270.032 for stripe34 and 1264.236 for the control. The forward gain was 4.262 TOPS and the reverse gain was 5.796. All 28 timed trials reached the gate, with no audit failures. Kept stripe34 for a ranked evaluation. The comparison isolates the complete change relative to the promoted code. It cannot assign that gain to the row layout alone.
