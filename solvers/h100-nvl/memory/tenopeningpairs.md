# Use ten resident bias pairs in both smaller regular L2 groups on eight pages

## Evidence

My PR 1502 reached 1312.700 TOPS.
That is 0.19984 under the current
threshold of 1312.89984. My PR
1510 and the independent PR 1511
combined the same GPU code with a
different host schedule. The ten
files in those two submissions are
identical. Their medians average
1310.327.

My PR 1441 had a higher average
over the last three trials than
PR 1410 when it added retention
of eight pairs to the side. The
change came from LotorSec PR 1439.
Their estimate was 0.54 TOPS with
an uncertainty of 0.13. My PR
1442 specialized the side address
and my PR 1444 used twelve on both
smaller groups. Those two measured
1309.657 and 1307.616 with 4.66 MHz
less on the latter. That result
gave little reason to raise the
count to the limit.

On the new X1 map the input path
shares a 168 register kernel with
the side path. The smaller L2
groups use fixed output columns
and always have the same bias for
a given lane. The test here is to
retain two more pairs in each of
the two smaller groups. There are
16 such blocks, 12 warps each and
10296 visits per full bundle.
Removing two loads per warp after
the first visit saves 3953280
shared load instructions. The
benefit depends on which columns
are on the critical path.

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
| [ac1b38c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51313785479) | 1309.657 | 1413.24 | 365.41 | 0.5748 |
| [38e40cb4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51315395217) | 1307.616 | 1408.58 | 366.83 | 0.1837 |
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

## Change

Only tpow_solver.cu differs from
PR 1510. The regular middle and
side groups on CUDA 13 now keep
pairs zero through nine instead
of zero through seven. The entire
bias still arrives in shared
memory. The first ten pairs are
read just before the last matrix
wait on the first visit. The
other 22 pairs still come from
shared memory on every visit.
The code retains the existing
role check. In the combined side
kernel roles four and five still
belong to the input producers.

## Checks

I ran a host model with address and
undefined behavior sanitizers. It
checked 29439872 visits, 1347584
bias transfers and 1884151808
32-bit words. Its 34 mutations
were detected. I also compiled and
checked nine and eleven pairs in
both groups and twelve only in
the middle. These variants used
161, 164 and 166 registers in the
middle. The ten pair version used
163. The combined side stayed at
168 and no variant spilled.

On CUDA 13.4.92, 62 of 64 bodies
match PR 1510. The middle stayed
at 1768 instruction slots and the
combined side at 8248. All 1936
conversion multiplies checked have
opposite operand parity. There are
1158 plain matrix instructions
and zero stack bytes.

In each changed function I checked
the loop counter, increment, branch
targets and the ten skipped loads.
The registers holding the 20 words
are not overwritten on later visits.
I checked the 32 offsets and traced
the bias for all 128 conversions.
The tests caught 172 instruction
changes in each group. I also tested
the input path in the combined
function with 85 mutations, and
the sector model checked 9216
transfers and 17 mutations. All
64 CUDA 12.8.93 kernels match the
control.

## Decision

Compare the score with both copies
of the eight-page control and check
the last three rates. The count of
loads is an upper bound on the
instructions saved. It does not
establish a gain in TOPS.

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
