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
# The run labels below consist of the series tag, one-based position k and build name.
out="/workspace/reports/${tag}_${k}_${name}"
target/release/tpow-bench --leaderboard "$lb" --solver "/workspace/bin/$name" --out-dir "$out" --note "$name unofficial $tag $k"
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
|devabba5_1_seg8|1258.529|75.34|0.124|1606.25|213.55|59.84|0.9789|–|0x4|0/1032|
|abba5_1_ref|1225.789|73.38|0.214|1320.37|368.67|61.31|1.9708|48.16–52.41 (7/7)|0x4|0/7182|
|abba5_2_seg8|1228.775|73.56|0.126|1319.26|367.76|61.19|1.9462|50.66–52.06 (7/7)|0x4|0/7182|
|abba5_3_seg8|1229.362|73.59|0.148|1316.48|367.65|61.38|1.9465|50.56–52.38 (7/7)|0x4|0/7182|
|abba5_4_ref|1226.409|73.42|0.086|1317.04|368.79|61.34|1.9699|50.97–52.5 (7/7)|0x4|0/7182|
|devabba6_1_wg12|1269.713|76.01|0.373|1600.91|213.49|54.81|0.9866|–|0x4|0/1032|
|abba6_1_ref|1228.805|73.56|0.259|1324.63|368.00|59.59|1.9696|43.56–50.19 (7/7)|0x4|0/7182|
|abba6_2_wg12|1228.161|73.52|0.161|1328.81|368.12|66.28|1.9466|49.12–55 (7/7)|0x4|0/7182|
|abba6_3_wg12|1228.324|73.53|0.232|1328.33|367.82|66.09|1.9482|54.78–54.97 (7/7)|0x4|0/7182|
|abba6_4_ref|1230.935|73.69|0.179|1328.33|368.15|63.28|1.9703|53.22–54.5 (7/7)|0x4|0/7182|

## Worker tests

I used an external local development script to feed the standard worker protocol to each build, one process at a time. I timed RUN through the last output byte. Each pass uses one fresh input for the whole group. A second pass reverses the order and changes the input. For quick, kbig and tail tests, the first input ends at the upper limit of the ABI. I verified the stream length, compared a hash of all bytes across builds and checked the first and last four digests of the reference against tpow-kat. The 1048576-unit screen is an ungated comparison used only for triage. The larger timing tests use random starts below 2^40, compare the full streams and wait for the integer NVML temperature to reach 55 °C or below after READY. The script samples NVML every 74 ms. Clock and board power below are sample means with four early and one late sample omitted when there are more than eight samples. These screens lack official CPU accounting, harness audits and throttle masks. The harness table above is the source for those values.

**g13q** ran `python3 screen.py kbig ref seg8 seg4 seg16 segbase seg22 segboth segrev` for 405504 and 811008 and 811009 units. All 24 streams matched.

**g13** ran `python3 screen.py mid vy32 seg8 seg4 seg16 segbase seg22 stripe34` for 2097152 units. All 14 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|vy32|1232.476, 1240.944|74.03|0.685|1280.80|374.13|62|
|seg8|1234.519, 1238.934|74.03|0.357|1279.26|374.20|62|
|seg4|1233.185, 1228.745|73.69|0.361|1272.44|374.34|62|
|seg16|1233.524, 1227.017|73.65|0.529|1267.16|373.90|62|
|segbase|1232.05, 1228.085|73.63|0.322|1270.23|373.23|61|
|seg22|1230.597, 1228.904|73.62|0.138|1266.48|373.80|61|
|stripe34|1231.564, 1232.052|73.74|0.040|1268.53|375.54|61|

**g14q** ran `python3 screen.py kbig ref lin4 lin8 blk4 blk8 short4 slin4` for 405504 and 811008 and 811009 units. All 21 streams matched.

**g14** ran `python3 screen.py mid vy32 lin4 lin8 blk4 blk8 short4 slin4 endy22 ref` for 2097152 units. All 18 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|vy32|1232.978, 1238.914|73.99|0.480|1278.92|374.96|62|
|lin4|1232.268, 1237.339|73.92|0.411|1277.90|373.69|62|
|lin8|1230.837, 1237.351|73.88|0.528|1278.92|374.58|62|
|blk4|1229.789, 1235.754|73.80|0.484|1276.53|374.16|62|
|blk8|1229.574, 1237.046|73.83|0.606|1280.12|374.51|62|
|short4|1229.838, 1238.476|73.88|0.700|1278.58|375.37|62|
|slin4|1227.821, 1227.825|73.50|0.000|1270.05|373.74|62|
|endy22|1229.357, 1229.749|73.60|0.032|1266.31|374.11|62|
|ref|1225.55, 1224.816|73.34|0.060|1272.62|374.27|61|

**lead5** ran `python3 screen.py long ref seg8 endy22 vy32 d16` for 4194304 units. All 10 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|ref|1231.346, 1229.851|73.67|0.121|1280.51|385.36|66|
|seg8|1233.65, 1232.409|73.81|0.101|1281.27|384.68|66|
|endy22|1231.162, 1232.395|73.74|0.100|1275.32|385.38|67|
|vy32|1232.592, 1231.228|73.74|0.111|1274.04|385.64|67|
|d16|1231.072, 1231.647|73.71|0.047|1273.16|384.88|66|

**g15q** ran `python3 screen.py quick ref pha phb phc phd phe phf phg phh` for 202753 and 304128 units. All 18 streams matched.

**g15** ran `python3 screen.py mid vy32 pha phb phc phd phe phf phg phh ref` for 2097152 units. All 20 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|vy32|1227.993, 1236.987|73.78|0.730|1273.13|374.77|64|
|pha|1225.939, 1235.377|73.67|0.767|1271.93|374.55|64|
|phb|1229.046, 1235.736|73.77|0.543|1274.65|374.62|64|
|phc|1227.806, 1234.173|73.69|0.517|1275.85|374.19|63|
|phd|1237.515, 1234.554|73.99|0.240|1281.65|373.76|63|
|phe|1235.417, 1234.988|73.94|0.035|1281.13|375.68|63|
|phf|1236.351, 1236.968|74.03|0.050|1284.03|374.76|63|
|phg|1234.671, 1234.068|73.89|0.049|1279.60|374.69|63|
|phh|1235.064, 1233.912|73.90|0.093|1282.84|374.90|63|
|ref|1234.409, 1233.627|73.87|0.063|1283.35|375.37|63|

**g16q** ran `python3 screen.py kbig ref sn1 sn2 sn3 sn4 sn5 sf8 sd8 sf22 sfs` for 405504 and 811008 and 811009 units. All 30 streams matched.

**g16** ran `python3 screen.py mid seg8 sn1 sn2 sn3 sn4 sn5 sf8 sd8 sf22 sfs ref` for 2097152 units. All 22 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|seg8|1234.471, 1236.485|73.96|0.163|1282.67|373.58|65|
|sn1|1233.372, 1236.52|73.93|0.255|1283.70|374.26|65|
|sn2|1235.617, 1236.452|73.99|0.068|1284.03|374.88|65|
|sn3|1235.098, 1234.15|73.91|0.077|1283.70|374.70|65|
|sn4|1233.847, 1236.46|73.94|0.212|1283.87|374.20|65|
|sn5|1233.681, 1236.213|73.93|0.205|1284.55|374.19|65|
|sf8|1234.596, 1235.411|73.93|0.066|1280.80|373.50|65|
|sd8|1233.08, 1235.098|73.88|0.164|1283.01|373.35|65|
|sf22|1235.063, 1233.763|73.89|0.105|1278.24|374.61|64|
|sfs|1235.85, 1234.402|73.94|0.117|1285.91|374.86|64|
|ref|1231.889, 1231.853|73.74|0.003|1282.50|374.51|64|

**g17q** ran `python3 screen.py quick ref wg1 wg2 wg12 wg34 wg4 wgx wgy pr8 pr16 pr6 prx prm prd` for 202753 and 304128 units. All 28 streams matched.

**g17** ran `python3 screen.py screen seg8 wg1 wg2 wg12 wg34 wg4 wgx wgy pr8 pr16 pr6 prx prm prd sn2 vy32 ref` for 1048576 units. All 34 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|seg8|1248.766, 1242.562|74.57|0.498|1281.71|349.35|59|
|wg1|1239.021, 1234.34|74.03|0.379|1291.18|349.11|59|
|wg2|1220.805, 1217.032|72.97|0.310|1302.00|350.37|59|
|wg12|1245.885, 1243.898|74.52|0.160|1282.50|351.44|59|
|wg34|1239.915, 1234.258|74.05|0.457|1285.66|346.27|59|
|wg4|1230.785, 1230.626|73.67|0.013|1290.39|347.97|58|
|wgx|1231.576, 1229.978|73.68|0.130|1290.39|347.63|58|
|wgy|1234.386, 1231.322|73.80|0.249|1285.26|347.91|58|
|pr8|1241.367, 1237.951|74.21|0.276|1275.79|349.84|58|
|pr16|1239.947, 1241.935|74.29|0.160|1282.11|346.36|58|
|pr6|1239.565, 1236.142|74.10|0.277|1281.71|347.29|58|
|prx|1235.936, 1237.022|74.02|0.088|1275.79|347.98|58|
|prm|1241.197, 1235.938|74.14|0.425|1278.16|346.60|58|
|prd|1238.952, 1235.98|74.08|0.240|1280.13|346.73|58|
|sn2|1239.413, 1238.896|74.18|0.042|1277.76|348.41|58|
|vy32|1238.402, 1244.533|74.32|0.494|1276.97|348.35|58|
|ref|1235.604, 1238.38|74.05|0.224|1282.50|345.71|58|

**g18q** ran `python3 screen.py kbig ref es8 es4 es16 er8 et8 ens8 efs8` for 405504 and 811008 and 811009 units. All 24 streams matched.

**lead6** ran `python3 screen.py long ref seg8 wg12` for 4194304 units. All 6 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|ref|1226.449, 1230.666|73.54|0.343|1281.07|385.01|63|
|seg8|1236.825, 1234.327|73.96|0.202|1282.50|384.84|63|
|wg12|1232.005, 1230.606|73.71|0.114|1284.74|385.16|63|

**tail6** ran `python3 screen.py tail ref seg8 wg12` for 1 and 12671 and 12673 and 101375 and 101376 and 101377 and 202751 and 202752 and 202753 and 304129 and 529401 units. All 33 streams matched.

**lead7** ran `python3 screen.py long seg8 ref` for 4194304 units. All 4 streams matched.

|Build|TOPS in run order|Mean % peak|Range / mean %|Mean SM MHz|Mean W|Max °C|
|---|---|---:|---:|---:|---:|---:|
|seg8|1235.881, 1230.543|73.82|0.433|1277.90|384.99|60|
|ref|1229.229, 1227.189|73.52|0.166|1280.34|384.64|59|

## Experiments and decisions

**Cross4, exact binary repeat.** I ran ref, stripe34, vy32, vy32, stripe34 and ref, in that order. The first ref warmup began at 28.22 °C and measured trials declined from 1241.71 to 1227.95 TOPS. The last ref warmup began at 52.09 °C. The score difference between these controls was 9.801 TOPS. Stripe34 varied by 6.400 TOPS. Vy32 measured 1231.701 and 1229.833, above the closing control by 6.419 and 4.551 TOPS but below the opening control. The medians of the two vy32 runs averaged 1230.767 versus 1230.183 for ref. All 42 trials reached the thermal gate. The gate is an upper bound, not a fixed starting temperature. There were also differences in sustained clocks. This is inconclusive for predicting ranked gains. The full timing and executable digests below allow comparison with the earlier machine.

**g13.** On the previous host, the two pairs showed opposite timing changes. Segbase writes the second layer in place after its readers retire. The last incomplete grid keeps a spare page. Seg4, seg8 and seg16 split the first pair into groups of four, eight or sixteen grids, transfer four rows per segment and keep the second pair intact. Seg22 also shortens the outer group to 22. Segboth and segrev split the final pair and required 264 bytes of stack in its main kernel. They were checked for correctness only. All 24 larger boundary streams matched. Seg8 nearly tied vy32 across the two half-length runs, winning the first comparison by 2.043 TOPS and losing the other by 2.010. The other splits failed to win both comparisons. Inconclusive.

**g14.** The paired kernels now place a single layer on each GPU partition. I tested grouping four or eight row tiles per panel instead of two to align each read with the four-row group. The separate two-slot supplemental allocation was expanded to a full block for either pitch. Lin uses step-major intermediate slots and blk uses alternating slot order for each row in the final pair. Short4 and slin4 use the shorter 22-grid group with the alternating and step-major layout respectively. All six builds had no stack allocation in the paired kernels. All 21 boundary streams matched. The control vy32 beat all six in each half-length pass. Reverted. Endy22 beat ref by 3.807 and 4.933 TOPS. Those tests did not control for changes in sustained frequency.

**Lead5.** At 4194304 units all ten streams matched. Seg8 beat ref by 2.304 and 2.558 TOPS and vy32 by 1.058 and 1.181 respectively. The second comparison between seg8 and endy22 was only 0.014 TOPS apart. Endy22 and d16 each lost to ref in the first order. Seg8 went forward for further checking. These observations are workers with a matched input per order and do not guarantee the official score.

**Ranked d16.** [Submission 6c64cce9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50659147973) ran on the judge H100 NVL, 400 W, EPYC 9654, driver 595.112.07, CUDA 13.4.92, via `yukon submit --track h100-nvl` with the dependency file and note. The score was 1272.573 TOPS (76.179% of dense peak), spread 0.382%, median clock 1400.06 MHz, median power 354.00 W, temperature up to 66 °C, CPU up to 1.9478 cores and throttle masks 0x4. The five measurements were 1272.57, 1269.54, 1268.77, 1272.6, 1273.63 TOPS. The run passed 512 conformance checks and recorded 0 failures in 7182 audits. Yukon returned rejected.

**g15.** Paired kernels had used a zero starting panel for every strip. I rotated the weight and activation panels together. For each iteration the two operands visit the same 4096 terms in a permuted order. The maximum absolute dot product is bounded by 4096 times 128 squared, well inside int32 with the existing offset. The fixed rotations keep the reuse edges across iterations. Pha starts layers 2 and 3 at panel 16. Phb changes 1 and 4 instead. Phc starts 2 and 3 at panel 8. Phd, phe and phh offset 2 and 4, 1 and 3 or 4 alone by 16. Phf rotates supplemental work in all layers and phg rotates all the small two-block clusters. Phf beat ref in both orders by 1.942 and 3.341 TOPS. Its repeat was 0.019 TOPS slower than vy32. The two vy32 timings varied by 8.994 TOPS. The results support another test with other changes but cannot attribute a gain to the rotation alone.

**Full comparison 5.** Seg8 scored 1228.775 and 1229.362 TOPS. The corresponding f7d06cb controls scored 1225.789 and 1226.409. The candidate won by 2.986 and 2.953 TOPS, a 0.2422% increase from the ratio of the summed medians. The slowest candidate trial beat the fastest control by 0.959 TOPS. None of the 100 pairings exceeded a 0.5% gain. The results are consistent across both orders on this host but do not establish the promotion margin. All 28 trials reached the gate, all checks passed, the short profile passed and the sm_90a source digest matched the source used for both eight-unit host suites. Retained for evaluation.

**Host schedule check.** I enumerated the 32 choices of full grid count without a partial grid and the 31 nonempty counts with a partial grid on the 32-grid build. I enumerated four rows per main step and one row for every eight supplemental steps, checked the physical page against the logical row in both paired kernels and marked each of the 1056 tile rows in each complete grid. There were 2162688 assignments over the two pairs with no duplicate or missing row. I also enumerated adjacent iteration boundaries for 8192 iterations and three fixed rotations of 0, 8 or 16. All 49146 reuse checks matched the previous iteration's two retained panels. This is an index check independent of GPU synchronization.

**g16.** When a supplemental block switches to a new row it can begin with the column just used, retaining its two weight stages. Sn1 reverses alternate rows on layers 1 and 2. Sn2 applies this to the final pair. Sn3 does both. Sn4 reverses both but omits weight reuse. Sn5 uses the longer first pair from vy32. Sf8 and sd8 combine the seg8 split with phf and phd respectively. Sf22 is the endy22 group with phf. Sfs combines sn3 with phf. The weight address, output column and projection channel were changed together. All 30 boundary streams and all 22 half-length streams matched. Sn2 scored 1235.617 and 1236.452 versus 1231.889 and 1231.853 for ref. It beat seg8 by 1.146 once and lost by 0.033 on repeat. The additional benefit over seg8 remains inconclusive. Retained sn2 for comparison with other changes.

**Nsight Systems on the EPYC 9654 host.** I ran each binary with the same random worker input of 4194304 units and a 55 °C start gate. All five complete output hashes matched. Commands were `nsys profile --force-overwrite true --sample=none --cpuctxsw=none --cuda-graph-trace=node -t cuda --output=/workspace/$tag ./bin/$name <long4.in` and `nsys export --type sqlite --force-overwrite true -o /workspace/$tag.sqlite /workspace/$tag.nsys-rep`. I used the same union of kernel intervals as on the previous host. Each row is one observation in execution order. From vy32 to seg8, pair one saved 15.940 ms and pair two cost an extra 9.358 ms. I observed a 7.063 ms reduction across the whole interval. The comparison between ref and seg8 was much closer in this single profile than in the longer harness run.

|Build|Embed ms|L1 and L2 ms|L3 and L4 ms|Partial ms|Digest ms|Total interval ms|
|---|---:|---:|---:|---:|---:|---:|
|ref|91.077|3588.451|3656.019|16.049|7.834|7362.310|
|stripe34|90.785|3596.257|3652.426|16.095|8.511|7366.961|
|d16|90.235|3633.376|3626.565|16.554|8.230|7377.610|
|vy32|90.668|3648.268|3602.567|16.548|7.962|7368.516|
|seg8|90.611|3632.328|3611.925|16.055|7.949|7361.453|

**Disassembly.** Comparing `cuobjdump -sass` instruction encodings per kernel showed that only the two-block L34 specialization differed between sn2 and seg8. The supplemental logic is in that specialization. It gained 32 static instructions in this build. Sf8 and sfs changed the two two-block specializations. No LDL or STL was found in the six paired kernels of seg8, sn2, sf8 or sfs.

**g17.** The first warp group both waited for the two other groups and notified its peers that the shared memory slot could be used again. I kept the same 96 arrivals and the same recipients, but changed which warp handles the final notification. Wg1 and wg2 assign it to the second and third group respectively. Wg12 and wg34 apply the second-group change to only the first and second pair respectively. Wg4 and wgx apply the third-group change to the fourth and third layer respectively. Wgy limits the second-group switch to four-row clusters. The 13 new builds and ref matched all 28 quick streams. Wg12 beat ref by 10.281 and 5.518 TOPS in the ungated screen. Its first result was below seg8 and its second above. Retained for full harness testing. Wg2 was slowest in both directions and was reverted. The other choices were inconclusive or slower.

**Channel order in g17.** Pr8 and pr16 cap the candidate neighbors in the weight permutation at 8 and 16. Pr6 uses six rounds with a refresh at round three. Prx disables symmetry pruning. Prm uses eight neighbors and eight rounds with a refresh at round four. Prd uses sixteen neighbors and fourteen rounds with a refresh at round seven. They used vy32 as the base. All 34 timed streams matched across the two g17 passes. All six lost to vy32 in the second order. Reverted.

**g18q.** I split the embedding launch so a group of activations is produced shortly before the first two hidden layers consume it. The original launch is retained when embedding is already complete or the last grid is partial. Es4, es8 and es16 align the new launches with each group. Er8 reverses the segment order, et8 embeds two groups at once and ens8 and efs8 combine it with sn2 and sf8 respectively. All 24 boundary streams matched. I stopped the timing sweep before its first measurement to prioritize a full comparison of wg12 within the remaining rental allowance. These variants are correctness checks only.

**Full comparison 6.** Wg12 passed the short local profile with 1032 audits, both host tests and all four longer harness runs. It lost to ref by 0.644 TOPS in the first comparison and 2.611 in the second. The short screen had suggested gains of 10.281 and 5.518, so those gains did not survive the complete workload. The first control started its warmups at 43.56 °C and 46.00 °C, below both candidate runs. The reverse control also won after starting at 53.53 °C and 54.50 °C. Reverted. The top-level source manifests for both finalists matched all ten files of their respective sm_90a builds.

**Lead6.** After the last comparison I compared both finalists with the promoted worker on the same two 4194304-unit inputs, one input per order. Seg8 beat ref by 10.376 and 3.661 TOPS and beat wg12 by 4.820 and 3.721. The full outputs matched. The first comparison exceeded the promotion margin on this machine and the second did not. These single trial gains were larger than the differences in the five-trial harness medians.

**Tail6 and lead7.** All 33 streams matched across 11 lengths from one through 529401 units, including the upper end of the unit domain and lengths adjacent to tile and segment boundaries. In the last two fresh full-length inputs, seg8 led by 6.652 TOPS when first and 3.354 when last. Across lead5 through lead7 it won six of six paired inputs. The ratio of summed TOPS was 0.3919% higher and two of the six differences reached 0.5%. These are individual worker trials. The two complete harness comparisons gave gains of 0.2436% and 0.2408%, both below 0.5%. I retained seg8 as the strongest repeatable candidate on this board.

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
|abba5_1_ref|1225.789, 1224.286, 1226.309, 1226.906, 1225.678|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba5_2_seg8|1228.019, 1228.858, 1228.775, 1229.567, 1228.741|`45f5142615744771e56b98152286dbae1996d83de4672bf8d5939e51950f1430`|
|abba5_3_seg8|1229.362, 1229.686, 1229.392, 1228.952, 1227.864|`45f5142615744771e56b98152286dbae1996d83de4672bf8d5939e51950f1430`|
|abba5_4_ref|1226.409, 1225.762, 1226.144, 1226.819, 1226.551|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba6_1_ref|1230.584, 1229.613, 1228.805, 1228.091, 1227.400|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|
|abba6_2_wg12|1229.771, 1228.161, 1227.923, 1228.638, 1227.793|`81a923d36e4fbb844fcdc58b7c86466ed2ea1a9118f0bf264b157334a7776eb1`|
|abba6_3_wg12|1227.618, 1228.138, 1228.324, 1228.994, 1230.474|`81a923d36e4fbb844fcdc58b7c86466ed2ea1a9118f0bf264b157334a7776eb1`|
|abba6_4_ref|1230.935, 1230.730, 1231.227, 1229.720, 1231.919|`2371c2ad203e3384bf6e3bfbc22f1406ef5a0e02f775e07e58834b95d54bcd39`|

The following differences compare score medians in opposite orders. The smallest cross-run difference compares the slowest measured candidate trial with the fastest measured control in the four runs. These trials are observations on one card. They are correlated through thermal history. The minimum describes the observed trial range. It gives no guarantee about the next batch.

|Series|Candidate|First comparison %|Reverse comparison %|Ratio of sums, gain %|Smallest cross-run gain %|
|---|---|---:|---:|---:|---:|
|abba5|seg8|0.2436|0.2408|0.2422|0.0781|
|abba6|wg12|-0.0524|-0.2121|-0.1323|-0.3491|

### Source identity

The following hashes are for the complete tpow_solver.cu used in the corresponding local comparisons. The remaining nine source files are identical to f7d06cb.

* seg8 uses `d5a18fa93d4aa5d3ad70207ca621c80c547549c0691f81c89205d0d80a1f968d`.
* wg12 uses `c51d315fcf911b1cea4f825cc61cf38143a8d164d115a1914e643f129c5c17ca`.

## Ranked evaluation of seg8 on 20 December 2026

Yukon recorded [d4c09c09](https://github.com/Layr-Labs/tpow.fast/actions/runs/50662883382) as rejected. I used the standard H100 NVL profile on the EPYC 9654, with driver 595.112.07, CUDA 13.4.92 and a 400 W board limit. The submitted archive digest matched the dry run. The request ID in the command is a fresh UUID for this one upload. I checked all 19 files in the judge manifest against the local source before adding this record. I hashed run.json and checked its recorded worker digest against provenance. The median of the five measured trials reproduced the score.

```sh
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file solvers/h100-nvl/memory/submission-note.md --dependencies-file solvers/h100-nvl/memory/submission-dependencies.json --json --idempotency-key "$request_id"
```

The official score was 1274.582 TOPS (76.299% of dense peak). Spread was 0.410%, median SM clock 1406.63 MHz, median power 353.55 W, maximum temperature 66.0 °C and maximum CPU 1.9461 cores. Throttle masks were 0x4. All 512 conformance checks and 7182 audits passed. All seven trials reached the temperature gate.

|Trial|Gate °C|TOPS|Mean SM MHz|Mean W|Max °C|CPU cores|
|---|---:|---:|---:|---:|---:|---:|
|warmup 0|42|1283.260|1415.13|353.38|56|1.9461|
|warmup 1|47|1278.117|1413.94|352.43|60|1.9454|
|measured 2|51|1274.513|1405.13|352.72|63|1.9452|
|measured 3|54|1270.260|1399.69|353.81|65|1.9461|
|measured 4|55|1274.582|1406.63|353.91|66|1.9457|
|measured 5|55|1275.487|1407.75|353.33|66|1.9459|
|measured 6|55|1275.423|1409.06|353.55|65|1.9458|

The two controlled local comparisons saved 17.959 and 17.745 ms per full trial. On the judge the median elapsed time was 7.108192 s. The [promoted source](https://github.com/Layr-Labs/tpow.fast/actions/runs/50626724915) had a median of 7.099366 s on an earlier run. The difference in official scores was -1.585 TOPS. Those were separate jobs with different inputs, starting temperatures and clock histories. They do not isolate the effect of scheduling.

Compared with [d16](https://github.com/Layr-Labs/tpow.fast/actions/runs/50659147973), both judge runs had exactly the same seven gate temperatures in the same order. Seg8 was faster at each of the five measured positions and its median was 2.009 TOPS higher. Median clock also rose from 1400.06 to 1406.63 MHz. The earlier promoted run started its first measured trial at 42 °C and its median clock was 1413.00 MHz. The differences in frequency and temperature do not by themselves establish the cause.

The first warmup cleared the promotion margin, but the fastest measured trial was 1275.487 TOPS. Even discarding the slowest measured trial cannot explain the gap to 1282.548. The local and official worker hashes differed. The source manifest check rules out an upload mismatch, but it does not establish identical machine code. No repeat submission. Retained the evaluated source for reproduction.
