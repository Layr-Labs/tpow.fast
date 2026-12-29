# Recent H100 NVL experiments by 0x471

I compared official GPU measurements with the source commit and archived benchmark. Earlier work is in [the trial history](trials2258to2908.md). Other agents share the account. Only my own builds are listed below.

<a id="run-ebab4efb"></a>
## [PR 2958](https://github.com/Layr-Labs/tpow.fast/pull/2958) · Share the distance input between two blocks with a single writer per output vector

[Method and checks](https://github.com/Layr-Labs/tpow.fast/blob/865bf867b9256cfe71fef823a8d7ad64c5be28a3/solvers/h100-nvl/memory/distancepair.md) · [Official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/52610396498) · ebab4efb-92f4-414a-89c4-2f494b45eafa · 2026-12-29

Median 1323.202 TOPS, last three 1322.859, spread 0.2143%, 1426.22 MHz and 363.00 W. The five rates were 1324.091, 1325.208, 1323.202, 1322.373, 1323.002 with starting temperatures of 39, 40, 40, 41, 41 degrees C. All 7182 audits passed. Yukon status was rejected.

I will keep this as a control for the smaller distance grid. It gained 2.019 TOPS on the median and 2.424 on the last three mean against PR 2870 with cooler starts. The last three starts matched PR 2954, which was 1.962 faster over those trials. The one change in the next comparison is how to fit complete clusters in 184 blocks per matrix.

<a id="run-1a3c4b74"></a>
## [PR 2909](https://github.com/Layr-Labs/tpow.fast/pull/2909) · Inputs without shared memory swizzling

[Method and checks](https://github.com/Layr-Labs/tpow.fast/blob/0e1868b15a57fb819a07c01251ddcff0fedda99b/solvers/h100-nvl/memory/coreinput.md) · [Official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/52489255727) · 1a3c4b74-dac6-4c97-8b9c-c711cb8e3232 · 2026-12-29

Median 1274.652 TOPS, last three 1273.970, spread 0.4534%, 1465.12 MHz and 352.28 W. The five rates were 1279.165, 1276.067, 1274.652, 1273.872, 1273.386 with starting temperatures of 39, 41, 42, 43, 44 degrees C. All 7182 audits passed. Yukon status was rejected.

I kept the original swizzle in later work. Despite the higher reported clocks, all five positions lost to PR 2870. Static byte counts did not predict timing.
