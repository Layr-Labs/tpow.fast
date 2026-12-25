# Test the return barrier before five closing steps and retry after commit

## Try the next empty slot on five odd steps of the closing kernel

My PR 2044 reached 1314.158 TOPS
and averaged 1314.481 over the
last three trials. In its square
closing kernel one elected
thread can block the start of
the entire first warp group's
matrix work. It waits for
permission to load the next
stage before starting the
current one. The closing notes
of 0xChqrles PR 858 suggest
moving that wait. Section 3.3 of
synthesis_1500_hunt.md from
0xChqrles PR 1914 describes this
risk on an earlier version of
the pipeline and suggests trying
the barrier once before doing
the current work.

I tried this at steps 3, 5, 7, 9
and 11. The preceding step is
even. Warp group two waits for
the current odd group's commit
to return that even buffer. The
elected thread in warp group
zero can now start the current
work if a return is still
pending. If the buffer is
already free it starts the
original transfer immediately.
The risk is that a late issue
leaves too little time for the
transfer to finish before the
next stage.

My PR 2102 moved Y1 swizzling to
TMA. It measured 1308.929 TOPS,
5.229 below its PR 2044 control,
and averaged 1307.691 over the
final three. I left those
changes out. I used the original
Y1 map.

I used the following
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [6127e75b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51703865965) | 1272.992 | 1427.09 | 354.04 | 0.6388 |
| [fe34797f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51704498729) | 1311.919 | 1409.19 | 366.62 | 0.8262 |
| [958d4bbd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51705004570) | 1303.470 | 1401.89 | 367.02 | 0.2448 |
| [8c0cbde6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51705603177) | 1311.416 | 1407.74 | 366.62 | 0.5340 |
| [3decd399](https://github.com/Layr-Labs/tpow.fast/actions/runs/51706113786) | 1236.023 | 1477.87 | 353.53 | 0.3610 |
| [8c581027](https://github.com/Layr-Labs/tpow.fast/actions/runs/51706671443) | 1310.171 | 1405.74 | 366.94 | 0.4773 |
| [2522b45b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51707357931) | 1310.264 | 1404.73 | 365.87 | 0.8149 |
| [446b51e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51707866120) | 1312.420 | 1407.74 | 366.16 | 0.3191 |
| [cd9d0f79](https://github.com/Layr-Labs/tpow.fast/actions/runs/51708423128) | 1311.876 | 1405.89 | 366.08 | 0.4337 |
| [ed89af3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51708936205) | 1185.762 | 1510.43 | 358.49 | 0.5936 |
| [e24037d9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51709416845) | 1273.093 | 1429.37 | 353.58 | 0.2798 |
| [28fd33d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51710006459) | 1312.867 | 1411.62 | 365.75 | 0.3870 |
| [9fec1d3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51710497611) | 1312.393 | 1412.23 | 365.37 | 0.3282 |
| [5db3285d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51711239930) | 1314.287 | 1414.05 | 364.96 | 0.5390 |
| [ff106066](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713201820) | 1313.158 | 1412.23 | 365.12 | 0.4455 |
| [9ba03ee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713686797) | 1232.546 | 1455.37 | 354.60 | 0.2171 |
| [1a6ec287](https://github.com/Layr-Labs/tpow.fast/actions/runs/51714179991) | 1277.052 | 1422.94 | 353.55 | 0.2859 |
| [06329ebe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715002708) | 1313.104 | 1411.82 | 365.60 | 0.4305 |
| [63c2cec4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715515221) | 1259.001 | 1382.04 | 353.19 | 1.0215 |
| [d05677a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716019091) | 1312.128 | 1411.82 | 366.15 | 0.5591 |
| [6403cd02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716526843) | 1313.120 | 1414.05 | 365.89 | 0.1660 |
| [9ab12d88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51717022253) | 1311.388 | 1416.08 | 365.45 | 0.1846 |
| [5fdfc9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51717621379) | 1313.066 | 1413.45 | 365.54 | 0.3828 |
| [3e13fe74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51718103674) | 1311.733 | 1414.66 | 365.94 | 0.3717 |
| [65d26a69](https://github.com/Layr-Labs/tpow.fast/actions/runs/51718578670) | 1310.577 | 1409.39 | 366.73 | 0.5163 |
| [e2787a63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719067694) | 1311.813 | 1414.26 | 365.54 | 0.2048 |
| [75a1593e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719552285) | 1309.221 | 1403.72 | 365.98 | 0.4717 |
| [d7fbd656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720037417) | 1306.340 | 1418.92 | 366.84 | 0.1570 |
| [7458951d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720518895) | 1311.211 | 1411.22 | 366.42 | 0.5299 |
| [63ecb3cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720965045) | 1312.575 | 1414.05 | 365.64 | 0.2468 |
| [8fff02d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721451917) | 1313.186 | 1412.43 | 365.51 | 0.4125 |
| [2218f1f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721970842) | 1310.749 | 1404.12 | 367.05 | 0.5376 |
| [4e01511d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51722552710) | 1305.749 | 1404.12 | 366.79 | 0.5053 |
| [12acdb6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723042223) | 1307.365 | 1402.30 | 367.34 | 0.4640 |
| [2a07ba5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723532532) | 1312.269 | 1415.68 | 365.53 | 0.1866 |
| [57de0d6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724039795) | 1308.929 | 1402.91 | 365.95 | 0.5893 |

## Issue and return checks

I compared the CUDA 13
preprocessed files and checked
each of the eleven stage
expansions. The change applies
only to the 4 by 4 closing
worker. The elected issuer tests
the return barrier for the
previous step. A successful
parity test takes the place of
the old wait. On a miss the
issuer commits the eight matrix
instructions and then executes
the original wait before the
transfer. I checked the memory
and phase rules in the [PTX
reference](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html).
The test is nonblocking. Both
paths use the same return
address and parity as before.
Step t plus one reuses the
buffer from t minus one. The
return index is that previous
step modulo four. Its phase
changes every fourth step and
returns to the same parity each
visit.

I used the actual source for
routing, barrier selection,
issuer guards, waits and retries
in a host replay. I replaced the
barrier test with an input bit
and recorded issue and commit
order. Both physical slots
received the required three or
seven votes across sixteen
ranks. I checked all 32 choices
of elected lane, all 384 threads
and four visits. I also ran all
2048 patterns of early and late
returns over the eleven middle
steps. The selected version took
the early path 337920 times and
the deferred path 337920 times.
The 1486848 issues include the
unchanged even steps. Every
issue had exactly one successful
test or completed wait, and
every eligible stage issued
exactly once.

The optimized replay and the
sanitizer version agreed. I
verified that 31 edits of the
preprocessed source and 25 edits
of the replay failed their
checks. This tests the decision
logic. It cannot reproduce
asynchronous execution on the
GPU.

I discarded a build that tried
all eleven steps because it
spilled a register. The
even-step version added 144
instructions and the odd-step
version added 80 to the square
closing kernel. The latter uses
168 registers with no stack or
local memory. I checked the 144
wide and eight narrow matrix
instructions and all warp group
waits in this kernel. Two extra
static transfer sites cover the
separate retry path. The other
68 device bodies matched PR
2044. All 68 bodies in the
separate CUDA 12 build matched
the compatibility control.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
