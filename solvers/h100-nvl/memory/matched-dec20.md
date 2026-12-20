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
# The run labels below consist of the series tag, one-based position k and build name.
out="/workspace/reports/${tag}_${k}_${name}"
target/release/tpow-bench --leaderboard "$lb" --solver "/workspace/bin/$name" --out-dir "$out" --note "$name unofficial $tag $k"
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
|devabba2_1_d16|1293.250|77.42|1.052|1630.00|201.39|61.91|1.7276|–|0x4|0/1032|
|abba2_1_ref|1266.125|75.79|0.101|1363.67|366.31|64.97|1.9710|51.72–54.97 (7/7)|0x4|0/7182|
|abba2_2_d16|1271.608|76.12|0.072|1357.50|365.50|65.19|1.9464|54.81–55 (7/7)|0x4|0/7182|
|abba2_3_d16|1271.569|76.12|0.172|1358.65|366.27|65.06|1.9467|54.78–55 (7/7)|0x4|0/7182|
|abba2_4_ref|1263.901|75.66|0.054|1364.05|366.45|65.06|1.9694|54.81–54.94 (7/7)|0x4|0/7182|
|devabba3_1_vy32|1291.427|77.31|0.731|1627.50|201.21|61.94|0.9639|–|0x4|0/1032|
|abba3_1_ref|1265.118|75.73|0.057|1360.77|368.12|65.03|1.9705|51.72–55 (7/7)|0x4|0/7182|
|abba3_2_vy32|1271.647|76.12|0.084|1363.27|365.15|65.16|1.9468|54.81–54.94 (7/7)|0x4|0/7182|
|abba3_3_vy32|1272.613|76.18|0.159|1357.50|367.22|65.16|1.9474|54.81–55 (7/7)|0x4|0/7182|
|abba3_4_ref|1264.152|75.68|0.117|1359.81|366.99|65.06|1.9706|54.78–55 (7/7)|0x4|0/7182|
|baab4_1_vy32|1273.092|76.21|0.214|1357.31|367.18|65.12|1.9467|54.81–55 (7/7)|0x4|0/7182|
|baab4_2_ref|1264.404|75.69|0.179|1364.81|365.84|65.00|1.9700|54.81–55 (7/7)|0x4|0/7182|
|baab4_3_ref|1264.294|75.68|0.124|1362.34|366.90|65.12|1.9709|54.81–54.97 (7/7)|0x4|0/7182|
|baab4_4_vy32|1272.376|76.17|0.161|1358.65|367.14|65.19|1.9465|54.78–55 (7/7)|0x4|0/7182|

## Worker tests

I used an external local development script to feed the standard worker protocol to each build, one process at a time. I timed RUN through the last output byte. Each pass uses one fresh input for the whole group. A second pass reverses the order and changes the input. For quick, kbig and tail tests, the first input ends at the upper limit of the ABI. I verified the stream length, compared a hash of all bytes across builds and checked the first and last four digests of the reference against tpow-kat. The larger timing tests use random starts below 2^40, compare the full streams and wait for the integer NVML temperature to reach 55 °C or below after READY. The script samples NVML every 74 ms. Clock and board power below are sample means with four early and one late sample omitted when there are more than eight samples. These screens lack official CPU accounting, harness audits and throttle masks. The harness table above is the source for those values.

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

**g6q** ran `python3 screen.py quick ref d16 d24 d32 vzero vplus vzero2 dnom` for 202753 and 304128 units. All 16 streams matched.

**g6k** ran `python3 screen.py kbig ref d16 d24 d32 vzero vplus vzero2 dnom` for 405504 and 811008 and 811009 units. All 24 streams matched.

**g6** ran `python3 screen.py mid mix4 d16 d24 d32 vzero vplus vzero2 dnom` for 2097152 units. All 16 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1276.729, 1273.682|76.34|0.239|1319.64|373.88|64|
|d16|1277.093, 1274.746|76.38|0.184|1313.93|372.79|65|
|d24|1272.942, 1274.43|76.25|0.117|1318.93|373.66|64|
|d32|1273.99, 1277.061|76.36|0.241|1317.32|373.73|64|
|vzero|1275.579, 1274.038|76.31|0.121|1316.61|373.59|64|
|vplus|1272.04, 1274.243|76.21|0.173|1316.99|373.32|64|
|vzero2|1275.758, 1274.085|76.32|0.131|1316.61|373.60|64|
|dnom|1272.068, 1272.076|76.15|0.001|1316.51|373.65|65|

**g7q** ran `python3 screen.py quick ref fencea fenceb fencec fenced doublea doubleb doublec` for 202753 and 304128 units. All 16 streams matched.

**g7** ran `python3 screen.py mid mix4 fencea doublea doubleb doublec` for 2097152 units. All 10 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1263.127, 1274.317|75.95|0.882|1308.07|373.60|64|
|fencea|1151.562, 1160.672|69.21|0.788|1413.26|376.15|64|
|doublea|1251.058, 1256.61|75.06|0.443|1323.49|373.65|65|
|doubleb|1133.906, 1139.635|68.05|0.504|1442.97|375.73|65|
|doublec|1266.968, 1263.853|75.75|0.246|1322.09|372.57|64|

**lead2** ran `python3 screen.py long mix4 d16 stripe34` for 4194304 units. All 6 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1268.453, 1269.382|75.96|0.073|1315.05|384.97|65|
|d16|1272.162, 1272.602|76.17|0.035|1315.78|385.03|65|
|stripe34|1270.555, 1269.497|76.03|0.083|1315.14|385.31|65|

**g8q** ran `python3 screen.py quick ref pad2 pad3 pad4 padb padp padr padd` for 202753 and 304128 units. All 16 streams matched.

**g8** ran `python3 screen.py mid mix4 pad2 pad3 pad4 padb padp padr padd` for 2097152 units. All 16 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|mix4|1274.529, 1273.052|76.25|0.116|1315.18|373.63|64|
|pad2|1275.685, 1273.954|76.31|0.136|1314.82|372.91|64|
|pad3|1275.84, 1273.509|76.30|0.183|1317.86|373.76|64|
|pad4|1274.044, 1274.092|76.27|0.004|1315.53|373.83|64|
|padb|1275.009, 1275.47|76.34|0.036|1315.18|373.08|64|
|padp|1275.403, 1274.657|76.33|0.059|1317.32|374.31|64|
|padr|1274.609, 1273.21|76.26|0.110|1314.46|374.00|64|
|padd|1276.509, 1277.564|76.45|0.083|1320.00|373.71|64|

**g9q** ran `python3 screen.py kbig ref vx16 vx24 vy24 vx32 vy32 vz32` for 405504 and 811008 and 811009 units. All 21 streams matched.

**g9** ran `python3 screen.py mid d16 vx16 vx24 vy24 vx32 vy32 vz32 padd` for 2097152 units. All 16 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|d16|1272.437, 1274.936|76.25|0.196|1315.18|373.79|64|
|vx16|1271.636, 1274.934|76.22|0.259|1315.06|373.71|64|
|vx24|1274.759, 1276.749|76.37|0.156|1318.57|373.20|64|
|vy24|1275.828, 1275.149|76.35|0.053|1320.18|373.27|64|
|vx32|1275.431, 1276.863|76.39|0.112|1309.46|373.54|64|
|vy32|1276.389, 1275.352|76.38|0.081|1316.43|373.39|64|
|vz32|1277.034, 1273.395|76.34|0.285|1315.53|373.73|64|
|padd|1273.642, 1272.935|76.22|0.056|1315.89|373.84|64|

**lead3** ran `python3 screen.py long d16 vx32 vy32` for 4194304 units. All 6 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|d16|1271.567, 1268.732|76.03|0.223|1311.18|385.38|65|
|vx32|1269.793, 1271.4|76.06|0.126|1312.83|385.02|65|
|vy32|1271.588, 1274.141|76.20|0.201|1317.76|385.06|65|

**g10q** ran `python3 screen.py quick ref chain1 chain2 chain3 chain4 chain5 chain6 chain7 cache5 cache6 cache7` for 202753 and 304128 units. All 22 streams matched.

**g10** ran `python3 screen.py mid d16 chain1 chain2 chain3 chain4 chain5 chain6 chain7 cache5 cache6 cache7` for 2097152 units. All 22 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|d16|1278.671, 1276.511|76.48|0.169|1316.97|373.41|65|
|chain1|1276.821, 1275.106|76.38|0.134|1314.82|374.80|65|
|chain2|1277.369, 1273.606|76.35|0.295|1314.28|373.63|64|
|chain3|1274.433, 1273.028|76.25|0.110|1313.75|373.07|64|
|chain4|1268.224, 1267.651|75.90|0.045|1310.24|372.26|64|
|chain5|1262.809, 1263.764|75.62|0.076|1303.95|374.74|64|
|chain6|1251.922, 1253.439|74.99|0.121|1294.71|374.11|64|
|chain7|1274.928, 1274.66|76.31|0.021|1316.78|372.72|64|
|cache5|1274.865, 1276.179|76.36|0.103|1317.68|374.37|64|
|cache6|1272.979, 1273.687|76.22|0.056|1313.93|373.84|64|
|cache7|1271.338, 1273.807|76.18|0.194|1311.70|373.67|64|

**g11q** ran `python3 screen.py kbig ref endx22 endy22 endx28 endy28 endx30 endy30` for 405504 and 811008 and 811009 units. All 21 streams matched.

**g11** ran `python3 screen.py mid d16 endx22 endy22 endx28 endy28 endx30 endy30 vy32` for 2097152 units. All 16 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|d16|1268.578, 1272.868|76.07|0.338|1311.20|373.63|64|
|endx22|1270.962, 1276.742|76.26|0.454|1319.09|374.41|64|
|endy22|1274.398, 1276.895|76.36|0.196|1323.75|372.51|64|
|endx28|1274.826, 1272.431|76.24|0.188|1318.78|373.28|64|
|endy28|1273.565, 1275.77|76.30|0.173|1311.43|373.50|64|
|endx30|1272.036, 1272.317|76.16|0.022|1314.76|374.35|64|
|endy30|1273.641, 1274.985|76.28|0.105|1312.68|372.69|64|
|vy32|1274.548, 1273.139|76.26|0.111|1315.18|373.47|64|

**tails3** ran `python3 screen.py tail ref d16 vy32` for 1 and 12671 and 12673 and 101375 and 101376 and 101377 and 202751 and 202752 and 202753 and 304129 and 529401 units. All 33 streams matched.

**lead4** ran `python3 screen.py long stripe34 vy32 endy22` for 4194304 units. All 6 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|stripe34|1264.545, 1268.318|75.81|0.298|1308.71|385.14|65|
|vy32|1269.409, 1271.529|76.05|0.167|1312.91|384.70|65|
|endy22|1272.55, 1271.817|76.16|0.058|1312.50|384.69|65|

**g12q** ran `python3 screen.py quick ref rback rflip rzig rquad rnorm rlast roff` for 202753 and 304128 units. All 16 streams matched.

**g12** ran `python3 screen.py mid vy32 rback rflip rzig rquad rnorm rlast roff` for 2097152 units. All 16 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|vy32|1268.951, 1263.488|75.80|0.431|1302.03|374.26|64|
|rback|1266.664, 1263.559|75.73|0.245|1302.56|374.18|64|
|rflip|1266.319, 1265.631|75.78|0.054|1304.66|374.13|64|
|rzig|1263.935, 1261.864|75.60|0.164|1299.60|373.67|64|
|rquad|1263.847, 1263.67|75.65|0.014|1300.64|373.61|64|
|rnorm|1265.43, 1263.939|75.71|0.118|1300.47|373.35|64|
|rlast|1264.686, 1265.145|75.72|0.036|1298.72|374.02|64|
|roff|1264.112, 1263.754|75.66|0.028|1296.63|371.75|64|

## Experiments and decisions

**g1 and g1r.** I combined three producer releases into one after all 384 threads arrived. One0, one4 and one8 use a different waiting warp. One9 uses an earlier arrival. Blocka synchronizes every warp and uses a 264-byte stack on the main final pair. One4 won once, then lost in reverse and lost in both directions on repeat. Reverted.

**g2.** I issued a prefix of the output projection while preparing its remaining inputs. The split number is the count of early slices out of eight. Splitn also removes saturation and nsat isolates that choice. The proven bound on the dot products permits both forms. No split beat the control in both orders. Reverted.

**g3.** Lca changes the projection weight load. Gpra uses a register for the last pair's accumulator reset. Hflux, hfast, hwire, hkeep and hbias redistribute shared loads and register moves around the reduction instructions. Gpra, hfast and hbias each used a 264-byte stack on the 4 by 4 final pair. Hflux came close, then lost one direction of the longer check. Reverted.

**g4 and lead1.** Same writes the second layer output over the consumed input. Its partial grid uses the spare page. Stripea interleaves two intermediate slots per row in both pairs. Stripeb adds the in-place path. Xor1 and inter change the slot permutation. Stripe34 applies the row pairing only to layers 3 and 4. The two intermediate slots for a fixed logical row are adjacent. Producer and consumer use the same bijection. Stripe34 lost one half-length comparison, then won both full-length worker checks by unequal margins. The full harness decides whether to keep it.

**g5.** Pace1 through pace7 vary the rows using delayed retries after a relaxed load and a successful acquire fence. The variants include a growing retry interval and an earlier producer check. No variant beat mix4 in both orders. Reverted.

**Full comparison 1.** The short profile was used for validation. For the full workload the promoted control and stripe34 scored 1265.407 and 1269.669 TOPS. In reverse order they scored 1270.032 for stripe34 and 1264.236 for the control. The forward gain was 4.262 TOPS and the reverse gain was 5.796. All 28 timed trials reached the gate, with no audit failures. Kept stripe34 for a ranked evaluation. The comparison isolates the complete change relative to the promoted code. It cannot assign that gain to the row layout alone.

**g6, g6k and lead2.** D16 doubles the group from eight to sixteen grids, starting from stripe34. D24 and d32 increase it further and move a second group of rows to the main strip. Dnom removes the extra main rows. Vzero, vplus and vzero2 use different end splits for the two pairs with an in-place intermediate page. I checked the longer groups across 405504 and 811008 units and one unit beyond the latter. Only d16 won both half-length comparisons against mix4. At full length it beat stripe34 by 1.607 and 3.105 TOPS and mix4 by 3.709 and 3.220. Retained d16 for a full harness comparison. The longer groups and asymmetric distributions were inconclusive and reverted.

**g7.** I tested a single operand fence around same-shape matrix chains in all four layers (fencea), the first three (fenceb), the final layer (fencec) and a longer unroll (fenced). Doublea, doublec and doubleb change the number of groups issued before waiting. Doubleb includes the fence change. The compiler emitted more synchronization in the inner loop. For fencea, the main final pair had 72 WARPGROUP.ARRIVE and 72 dependency barriers for 72 matrix instructions in the static disassembly, compared with 9 and 14 for the control. The main final pair used stack frames of 120, 216 and 80 bytes for fenceb, fencec and fenced respectively. All passed the small output checks. No timed variant won both orders. Reverted.

**g8.** Pad2, pad3 and pad4 insert one, two or three unused blocks before each subsequent row pair. Padb alternates the spacing and padr also changes the earlier layer pair. Padp and padd invert the physical order of the two slots on odd rows without changing ownership. Padd also uses sixteen grids and was strongest in both passes. The effect of the layout is inconclusive because the sixteen-grid change was also favorable on its own.

**Full comparison 2.** D16 uses sixteen grids with the same row assignment and final-pair layout as stripe34. This amortizes pipeline filling and draining over a longer group. The controls measured 1266.125 and 1263.901 TOPS. D16 measured 1271.608 and 1271.569. Forward and reverse differences were 5.483 and 7.668 TOPS respectively. The ratio of summed medians gave a 0.520% improvement, with the first order below this figure and the other above it. Both host suites, the standard local profile and all 28 timed trials of the comparison passed. Retained d16 for ranked evaluation. The two control medians differed by 2.224 TOPS, much more than the candidate medians did.

**g9 and lead3.** The alternating layout was combined with different grouping and row transfers. Vx16 transfers two groups of four rows. For 24 and 32 grids, x, y and z transfer one, two and three groups. The kbig check matched 21 complete output streams, including a one-unit tail. Vy32 improved on d16 in both half-length checks. In full worker comparisons its leads were 0.021 and 5.409 TOPS. Vx32 lost in one order. Selected vy32 for more testing. Other choices reverted.

**g10.** All ten variants build on the sixteen-grid change. Cache5 and cache6 apply normal or last eviction to the third layer's output. Cache7 also uses a normal read policy in layer four. Chain1 through chain3 repeat those policies with alternating slot order. Chain4 through chain6 use the alternating order and four buffers in the second, first or both pairs respectively. Chain7 changes row spacing. All 22 correctness streams matched. None won even one direction against d16. With depth four in both pairs, throughput fell to 1251.922 and 1253.439 TOPS. Reverted.

**Full comparison 3.** The 32-grid version alternates the two intermediate slots by row in the final pair. Two additional main steps take eight logical rows in a complete group, with the side strip shortened by the corresponding amount. The short profile and both eight-unit host suites passed. On the long profile vy32 scored 1271.647 and 1272.613 TOPS. The unmodified f7d06cb control scored 1265.118 and 1264.152 respectively. The observed gains were 0.5161% and 0.6693%. All ten measured candidate trials beat the fastest of the ten controls. The minimum difference was 0.4529%. Retained for independent replication.

**Compiler check.** I used cuobjdump -sass on the sm_90a executables. The instruction and encoding lines for all six hidden_pipe kernel specializations matched between stripe34 and d16. This rules out differences in their compiled inner loops in this build. Vy32 uses different address and counter instructions. No local load or store instruction appeared in these kernels for any of the three builds. The corresponding remaining nine source files were byte-identical to the promoted tree.

**g11.** I changed the grid count to 22, 28 and 30 with the row assignment of d16 (x) or vy32 (y). All 21 large correctness streams and 16 timed streams matched. Endy22 averaged more than vy32 at half length but lost in the first comparison, 1274.398 versus 1274.548 TOPS. No variant beat vy32 in both directions. Kept vy32 and reverted these changes pending further checks.

**Replication and lead4.** A second quartet reversed the order to vy32, ref, ref, vy32. The two new gains were 0.6871% and 0.6393%. The ratio of summed medians for both quartets was 1.006279. All 20 measured candidate trials were faster than all 20 measured controls. In lead4, endy22 beat vy32 by 3.141 and 0.288 TOPS. This is a worker screen. The 33 additional tail checks spanned one unit, both sides of a grid boundary and multiple groups. They matched the unmodified worker.

**g12.** Rback, rflip, rzig and rquad are fixed permutations of the sixteen reduction updates, with addresses and data kept together. The compiler used one fewer register in the main projection. Rnorm, rlast and roff alter only the reduction cache hint. All variants passed the small stream test and all lost the forward comparison on the longer input. The reverse control was slower. Reverted.

**Nsight Systems on the 9V84 host.** I used the profile command above on a shared input of 4194304 units, then ran `nsys export --type sqlite --force-overwrite true -o $tag.sqlite $tag.nsys-rep`. I grouped overlapping invocations of the same kernel by the union of their CUPTI execution intervals. The wall interval spans the timed model's first w0_dist_bmma_kernel launch through the last head_digest_graph_kernel completion and excludes the preceding setup and final transfer. The four streams of worker output were identical. One trace per executable, in the order listed. These times are diagnostic and do not replace the harness runs.

|Build|Embed ms|L1 and L2 ms|L3 and L4 ms|Partial ms|Digest ms|Total interval ms|
|---|---:|---:|---:|---:|---:|---:|
|ref|91.662|3504.488|3536.492|15.674|7.644|7158.723|
|stripe34|91.319|3491.277|3522.127|16.290|8.251|7132.048|
|vy32|90.916|3516.741|3495.212|15.768|7.773|7128.840|
|d16|90.960|3517.731|3493.213|15.932|8.002|7128.415|

Vy32 saved 26.915 ms in the final pair relative to stripe34 but took 25.464 ms longer in the first pair. The net difference in the entire interval was only 3.208 ms. The sign of the change differed between pairs.

**Official runs on the H100 NVL, 400 W, EPYC 9654, driver 595.112.07, CUDA 13.4.92.** I submitted each source once with `yukon submit --track h100-nvl` and its note and dependencies. The corresponding runner used the standard ranked profile. Each run passed 512 conformance digests and 7182 audits. Both had mask 0x4. The promoted score was 1276.167 TOPS. Neither earned a promotion.

|Build and workflow|TOPS|Peak %|Spread %|SM MHz|W|Max °C|Max cores|
|---|---:|---:|---:|---:|---:|---:|---:|
|[stripe34, 04e7c838](https://github.com/Layr-Labs/tpow.fast/actions/runs/50654091767)|1277.696|76.49|0.800|1409.06|353.20|65|1.9696|
|[vy32, 935f15ed](https://github.com/Layr-Labs/tpow.fast/actions/runs/50656753883)|1275.051|76.33|0.127|1404.75|353.43|66|1.9459|

Stripe34 beat the historical score by 1.529 TOPS. Its measured trial range was 1272.645 to 1282.862. The first measured trial reached a maximum of 55 °C after a prolonged queue wait. Vy32 measured 1273.803 to 1275.424 and reached 63 °C on its first measured trial. The controls on the rental and these two ranked measurements do not identify how much of the difference was due to the board, cooling, driver or other host differences.

## Replication detail

These are the five measured trials of each complete long comparison after the two warmups. The score is the median. Spread and device summaries above come from the full harness. No two trials in this table share a worker or a timed input.

|Run|Measured TOPS in chronological order|Solver executable SHA-256|
|---|---|---|
|start_1_ref|1264.029, 1262.185, 1260.574, 1259.174, 1266.515|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|ctl_1_mix4|1263.651, 1268.609, 1269.092, 1269.847, 1270.292|`bbc98446d4778c160f0921f6aa6aa1d0e53d503b0f56ab41301b382106e5b3ce`|
|abba1_1_ref|1266.336, 1265.535, 1265.407, 1264.783, 1264.877|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba1_2_stripe34|1270.538, 1269.408, 1270.567, 1269.669, 1269.246|`ceb226c858441c84de3cd6b754b11a6b1bfa8020787c1d14b91f8cd05bdd997f`|
|abba1_3_stripe34|1270.032, 1270.786, 1270.202, 1269.378, 1269.211|`ceb226c858441c84de3cd6b754b11a6b1bfa8020787c1d14b91f8cd05bdd997f`|
|abba1_4_ref|1264.952, 1264.135, 1264.256, 1264.236, 1263.818|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba2_1_ref|1266.439, 1265.683, 1265.161, 1266.125, 1266.254|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba2_2_d16|1271.608, 1271.385, 1272.088, 1271.971, 1271.176|`9521c8075c62e2e62b0d737e49156f60b5be3446afc456d23a72822a0a432241`|
|abba2_3_d16|1272.273, 1271.718, 1271.569, 1270.091, 1270.151|`9521c8075c62e2e62b0d737e49156f60b5be3446afc456d23a72822a0a432241`|
|abba2_4_ref|1263.564, 1263.925, 1263.633, 1263.901, 1264.249|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba3_1_ref|1264.719, 1265.218, 1265.424, 1264.701, 1265.118|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba3_2_vy32|1271.647, 1271.608, 1271.504, 1272.578, 1271.664|`310d72416d3f5b84714563c315e059779847bb649cadaeb5146ad35c35f0876b`|
|abba3_3_vy32|1271.155, 1271.178, 1272.886, 1273.177, 1272.613|`310d72416d3f5b84714563c315e059779847bb649cadaeb5146ad35c35f0876b`|
|abba3_4_ref|1263.555, 1264.845, 1263.365, 1264.152, 1264.369|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|baab4_1_vy32|1273.431, 1272.440, 1273.266, 1270.701, 1273.092|`310d72416d3f5b84714563c315e059779847bb649cadaeb5146ad35c35f0876b`|
|baab4_2_ref|1262.909, 1265.166, 1264.907, 1264.404, 1264.286|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|baab4_3_ref|1264.294, 1265.497, 1265.051, 1264.222, 1263.927|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|baab4_4_vy32|1271.258, 1273.301, 1272.920, 1272.376, 1271.274|`310d72416d3f5b84714563c315e059779847bb649cadaeb5146ad35c35f0876b`|

The following differences compare score medians in opposite orders. The smallest cross-run difference compares the slowest measured candidate trial with the fastest measured control in the four runs. These trials are observations on one card. They are correlated through thermal history. The minimum describes the observed trial range. It gives no guarantee about the next batch.

|Series|Candidate|First comparison %|Reverse comparison %|Ratio of sums, gain %|Smallest cross-run gain %|
|---|---|---:|---:|---:|---:|
|abba1|stripe34|0.3368|0.4585|0.3976|0.2271|
|abba2|d16|0.4331|0.6067|0.5198|0.2884|
|abba3|vy32|0.5161|0.6693|0.5927|0.4529|
|baab4|vy32|0.6871|0.6393|0.6632|0.4112|

### Source identity

The following hashes are for the complete tpow_solver.cu used in the corresponding local comparisons. The remaining nine source files are identical to f7d06cb.

* stripe34 uses `6d07378df1b8451ceadf49d9c939c22434ec66738b1145187e2bb6fda5e65081`.
* d16 uses `6ad169601c6ad95fde325a95738c8edab212d55af09ef184d44d12a79678598b`.
* vy32 uses `176913d7948db115bf7650c70dcb69310bead92ba7f12199174bf1ecf2e7b6f5`.
