# Pace only the Y1 writer on an incomplete return from the second layer

## Evidence

My PR 1510 and the independent
PR 1511 of 0xChqrles contain ten
identical solver files. Their
medians averaged 1310.327 TOPS.

In PR 1439 LotorSec reported
a fitted gain of 0.21 ± 0.13
TOPS on another NVL when pacing
both writers. The model was fit
to 112 trials under different
combinations of changes. Their
opening improved by 24 ± 5 cycles.
For the closing phase the figure
was only 3 ± 5 cycles.

I checked the combined tests on
the new input layout. PR 1519
and PR 1548 also changed channel
ordering and other parts of the
solver. Neither beat its parent.
The opening alone seems worth
isolating now that both the
first layer loop and layout of
the input have changed. This
is a different wait from the
one I added to the embedding
in PR 1536.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [a05ced20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310029942) | 1308.009 | 1404.93 | 366.35 | 0.9619 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [679f2ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784) | 1308.047 | 1409.19 | 367.03 | 0.1771 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8da01c85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51318173427) | 1305.577 | 1407.36 | 366.83 | 0.8199 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [b2db84ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51322038969) | 1308.701 | 1407.77 | 366.80 | 0.4065 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [e007400f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327883261) | 1307.720 | 1412.43 | 366.60 | 0.3766 |
| [1bcb48b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51334444879) | 1306.479 | 1412.64 | 367.05 | 0.1559 |
| [124e5c51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51335646860) | 1303.692 | 1406.15 | 367.04 | 1.0133 |
| [919046ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51336739100) | 1309.907 | 1416.49 | 365.91 | 0.4146 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [105f74be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341963447) | 1308.031 | 1410.41 | 366.04 | 0.3240 |
| [d30a8e09](https://github.com/Layr-Labs/tpow.fast/actions/runs/51342841207) | 1299.842 | 1409.80 | 368.70 | 0.4893 |
| [9a7788b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51343530360) | 1306.124 | 1417.30 | 366.37 | 0.2754 |
| [dec31781](https://github.com/Layr-Labs/tpow.fast/actions/runs/51344424520) | 1309.686 | 1415.88 | 365.81 | 0.2375 |
| [6fe4f44a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345154919) | 1302.432 | 1402.09 | 368.09 | 0.5542 |
| [8e70ed3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345846122) | 1307.901 | 1410.00 | 366.72 | 0.1970 |
| [25d44bf1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872) | 1308.828 | 1408.58 | 366.84 | 0.3062 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [20209763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51350245937) | 1308.823 | 1410.00 | 366.85 | 0.2676 |
| [e746f44e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51332805376) | 1308.301 | 1411.62 | 366.73 | 0.1134 |
| [ae6aa1e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351002354) | 1308.941 | 1407.33 | 367.30 | 0.2366 |
| [564f15f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351693586) | 1305.942 | 1407.97 | 367.30 | 0.3277 |
| [15f85cd8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51352402362) | 1307.597 | 1405.95 | 367.31 | 0.1559 |
| [8017e240](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353197753) | 1309.105 | 1411.82 | 366.62 | 0.2771 |
| [87825e33](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353963538) | 1308.486 | 1410.61 | 366.90 | 0.2021 |
| [50fabc50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51354683981) | 1308.921 | 1412.64 | 366.63 | 0.2517 |
| [a4e484e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51355631057) | 1307.755 | 1410.20 | 366.89 | 0.4779 |
| [c428877e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51356940307) | 1309.624 | 1415.07 | 365.88 | 0.4050 |
| [68147a24](https://github.com/Layr-Labs/tpow.fast/actions/runs/51357650093) | 1299.762 | 1414.05 | 367.95 | 0.2287 |
| [218a28e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51358345232) | 1308.183 | 1408.99 | 367.06 | 0.3279 |
| [8f9ffbe6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51359944327) | 1308.019 | 1410.62 | 366.24 | 1.0085 |
| [222d80eb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51360674463) | 1308.987 | 1411.62 | 366.30 | 0.3338 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [06ad7d07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51362258357) | 1303.803 | 1409.80 | 366.54 | 0.4184 |
| [927285ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51363013664) | 1306.851 | 1413.08 | 367.45 | 0.2911 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c24b61c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51365227358) | 1307.623 | 1410.81 | 366.48 | 0.2104 |
| [5c3d51c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51366383404) | 1306.494 | 1407.36 | 367.38 | 0.2167 |
| [e882bec2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51367136831) | 1309.053 | 1413.04 | 366.50 | 0.1965 |
| [16695f36](https://github.com/Layr-Labs/tpow.fast/actions/runs/51368398761) | 1309.463 | 1416.89 | 365.77 | 0.5923 |
| [f69f0803](https://github.com/Layr-Labs/tpow.fast/actions/runs/51369158172) | 1307.239 | 1418.72 | 366.01 | 0.1972 |
| [64ab7c50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51369920492) | 1304.770 | 1420.14 | 367.30 | 0.0978 |
| [41862121](https://github.com/Layr-Labs/tpow.fast/actions/runs/51370769153) | 1309.768 | 1413.85 | 366.05 | 0.1621 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [56d3c7ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51373651794) | 1309.276 | 1410.62 | 369.62 | 0.1901 |
| [98eebd41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51374431056) | 1309.069 | 1411.42 | 365.97 | 0.5223 |
| [3a29a975](https://github.com/Layr-Labs/tpow.fast/actions/runs/51375201115) | 1309.494 | 1413.85 | 366.06 | 0.2863 |
| [df516243](https://github.com/Layr-Labs/tpow.fast/actions/runs/51375992421) | 1309.960 | 1412.03 | 365.89 | 0.2423 |
| [926dc2f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51377277095) | 1308.318 | 1411.22 | 366.80 | 0.3751 |
| [65b80525](https://github.com/Layr-Labs/tpow.fast/actions/runs/51378168763) | 1301.699 | 1418.51 | 368.01 | 0.2451 |
| [d1caeb4b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51378934994) | 1304.061 | 1418.31 | 366.71 | 0.2526 |
| [ac8cc181](https://github.com/Layr-Labs/tpow.fast/actions/runs/51379699126) | 1309.606 | 1408.18 | 366.24 | 0.2542 |
| [49fcae3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51380476518) | 1309.584 | 1409.80 | 366.45 | 0.2751 |
| [e2c56fe7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51381222978) | 1309.319 | 1412.64 | 366.07 | 0.2809 |
| [2af323bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382027500) | 1308.509 | 1411.42 | 366.43 | 0.3224 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [021976fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51383563252) | 1308.911 | 1411.01 | 366.35 | 0.0841 |
| [8f092798](https://github.com/Layr-Labs/tpow.fast/actions/runs/51384308976) | 1309.929 | 1412.43 | 365.70 | 0.2230 |
| [6a515ef5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51385062827) | 1300.931 | 1411.22 | 367.90 | 0.1471 |
| [fd65ca02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51385842626) | 1309.688 | 1411.62 | 366.57 | 0.0846 |
| [d4d02436](https://github.com/Layr-Labs/tpow.fast/actions/runs/51386597065) | 1308.084 | 1413.24 | 366.82 | 0.2356 |
| [83fafe63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51387419922) | 1310.425 | 1414.46 | 366.17 | 0.1541 |
| [b1ea45c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51388125349) | 1308.863 | 1409.79 | 366.71 | 0.0937 |
| [6257a2fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51388908366) | 1307.979 | 1409.39 | 366.71 | 0.2415 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [2b99f01a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51390496213) | 1309.715 | 1418.31 | 365.94 | 0.3569 |
| [9fb4f456](https://github.com/Layr-Labs/tpow.fast/actions/runs/51391214522) | 1310.010 | 1412.03 | 366.35 | 0.1546 |
| [3387c7b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51392049988) | 1309.333 | 1412.23 | 366.28 | 0.2202 |
| [0af1597b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51392749771) | 1310.381 | 1413.65 | 366.58 | 0.3445 |
| [79d99bbf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51393464267) | 1308.751 | 1411.82 | 366.30 | 0.1932 |
| [e8bf1576](https://github.com/Layr-Labs/tpow.fast/actions/runs/51394165238) | 1307.012 | 1412.03 | 367.15 | 0.2386 |
| [c8d83512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51394867158) | 1309.830 | 1413.24 | 366.26 | 0.2431 |
| [268ff860](https://github.com/Layr-Labs/tpow.fast/actions/runs/51395593646) | 1309.376 | 1411.82 | 366.70 | 0.2077 |
| [3da5865a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51396345821) | 1282.474 | 1443.99 | 354.69 | 0.2134 |
| [40868640](https://github.com/Layr-Labs/tpow.fast/actions/runs/51397071244) | 1309.083 | 1410.81 | 366.48 | 0.4112 |
| [4eb04b0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51397765891) | 1308.303 | 1410.61 | 366.87 | 0.2642 |
| [c69053ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51398498544) | 1306.024 | 1403.11 | 366.95 | 0.4645 |
| [05fee160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399243961) | 1310.435 | 1417.09 | 365.98 | 0.2043 |
| [7166bc1d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399933074) | 1308.638 | 1411.62 | 366.73 | 0.1279 |
| [01cded80](https://github.com/Layr-Labs/tpow.fast/actions/runs/51400662290) | 1309.925 | 1411.82 | 367.40 | 0.4260 |
| [5c102fc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51401363018) | 1308.804 | 1411.42 | 366.19 | 0.2042 |
| [cc5ff2e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51402083068) | 1309.720 | 1411.82 | 366.25 | 0.1816 |
| [dd027a0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51402774289) | 1308.772 | 1412.43 | 365.73 | 0.2962 |
| [0a0bb1f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51403497760) | 1309.520 | 1414.46 | 366.30 | 0.3816 |
| [159cbf4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51404213899) | 1308.590 | 1413.45 | 366.71 | 0.1465 |
| [756bb8e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51405148280) | 1308.562 | 1406.92 | 367.17 | 0.2103 |
| [fd766bbf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51405857591) | 1305.381 | 1403.51 | 367.54 | 0.2121 |
| [084a03a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51406562906) | 1305.330 | 1404.53 | 367.80 | 0.2602 |

## Change

Only tpow_solver.cu differs.
If the first layer writer sees
an incomplete Y1 count it waits
for a requested 32 ns per missing
credit with a maximum request of
512 ns. It repeats the acquire
load after this delay. The actual
delay can be shorter. The first
attempt stays as it was.

The selected lane of warp zero
still performs this check only
at step 14 from visit one onward.
It must see all 64 increments
per previous visit before posting
the local slot return. Counting
credits rather than elapsed time
keeps the result independent of
the duration of the wait. I left
the reader paths, proxy fences
and the entire Y3 handoff alone.

## Verification

A host model uses the actual Y1
and Y3 wait bodies and substitutes
a sequence of observations for
the acquire loads. It covers
all 10296 visits with shortfalls
through 80, immediate successes,
overshoots and repeated waits.
It also checks reader fences.
The first layer only, third
layer only and combined variants
each passed 10007712 checks with
address and undefined behavior
sanitizers and detected eight
injected faults per variant.

On CUDA 13.4.92, 63 of 64
bodies match PR 1510 exactly.
The opening square stays at
166 registers and 4128 slots.
The first observation is at
slot 3275, with a branch past
the delay to slot 3288 on
success. The retry computes
the shortfall with an unsigned
minimum at 3281 and shifts by
five before NANOSLEEP at 3283.
The next acquire uses the same
address. I checked the backward
branch and both invalidations.
This test found eleven mutations.
The image has 1158 plain matrix
instructions, no stack bytes
and opposite input parity on
all 1936 conversion multiplies.

I repeated the producer and
reader checks and the model
of 9216 first-layer transfers.
That model compared 113246208
bytes and detected all 17 faults.
CUDA 12.8.93 matches all 64
bodies of PR 1510.

## Decision

Compare the median and all
five rates with both controls.
The official archive does not
report counts of retries.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
