# Return the four square reader credits through one block per row

## Return four row credits from one second layer block

Each regular Y1 row has sixteen
readers. Three square clusters
each supply four. The middle and
side shapes supply the other
four. PR 2157 returns one credit
from each reader on the elected
transfer warp. I want fewer
global releases to the same
counter and less work on the
warp issuing the next transfer.

My PR 2240 used heavier credits
for the first two columns of the
current visit. It measured
1310.721 TOPS, 3.954 below its
PR 2157 control, and averaged
1308.976 over the final three. I
restored ordinary publication.

I adapted the row
representatives of espitau PR
2097 to the readers. The first
four physical ranks in a square
cluster each belong to a
different logical row. The three
peers send cluster arrivals to
that rank. Its own contribution
requires no extra arrival. The
representative waits for all
three and returns four credits
to the row counter. There are
now seven global releases per
row, adding up to the original
sixteen. I kept individual
releases on the smaller groups.

I use the elected lane of warp
four in the square group. I
compared the warp four returns
of AbdulRashidReshamwala PR
2219. Here the lane has already
waited for step nine before
committing those products, so it
can signal without another wait.
The elected lane of warp zero
can work on transfers. A later
credit or a stalled
representative can also hurt the
last readers.

The new barrier sits after both
bias tables and before the
constants at byte sixteen of
that area. The existing cluster
initialization fence and
rendezvous cover it. I used
explicit cluster release and
acquire as specified by the
[NVIDIA PTX
ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html).
The next row cannot be published
before the global credit sum is
complete. Hence the
representative must finish its
wait before any arrivals of the
next phase.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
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
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [8fff02d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721451917) | 1313.186 | 1412.43 | 365.51 | 0.4125 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [1850e2b7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51776394204) | 1312.130 | 1411.42 | 365.84 | 0.3518 |
| [c73d54b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51776892634) | 1302.499 | 1416.08 | 367.49 | 0.5397 |
| [c06b4425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51777359557) | 1313.028 | 1414.46 | 365.68 | 0.2060 |
| [d5cdc3fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51777812168) | 1308.096 | 1410.61 | 366.97 | 0.3735 |
| [c0f0a201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51778295598) | 1312.909 | 1415.88 | 365.36 | 0.2708 |
| [d5383f93](https://github.com/Layr-Labs/tpow.fast/actions/runs/51778767079) | 1295.206 | 1405.34 | 369.01 | 0.6116 |
| [95d614fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51779224678) | 1312.444 | 1411.42 | 365.86 | 0.1925 |
| [fdffa9fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51779703850) | 1311.872 | 1413.85 | 365.43 | 0.1768 |
| [8178ad4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51780172713) | 1312.069 | 1412.43 | 365.92 | 0.2750 |
| [0afced2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51780570619) | 1310.411 | 1410.00 | 364.67 | 0.3006 |
| [12e1f7a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781037838) | 1311.477 | 1410.41 | 365.67 | 0.5329 |
| [c94425be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781478252) | 1311.504 | 1414.46 | 365.97 | 0.1643 |
| [b6881614](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781957643) | 1310.131 | 1409.80 | 365.86 | 0.1970 |
| [19ab6a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782428843) | 1305.730 | 1413.70 | 367.49 | 0.0862 |
| [bce56a39](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782897611) | 1312.646 | 1414.86 | 365.12 | 0.3417 |
| [ad59c5a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51783370703) | 1312.513 | 1413.24 | 364.48 | 0.1934 |
| [e44eb246](https://github.com/Layr-Labs/tpow.fast/actions/runs/51783870439) | 1311.131 | 1413.45 | 366.47 | 0.3085 |
| [1607afae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784361885) | 1313.284 | 1415.27 | 365.24 | 0.1437 |
| [fea50bfa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784821586) | 1311.590 | 1415.68 | 366.40 | 0.1906 |
| [47c75181](https://github.com/Layr-Labs/tpow.fast/actions/runs/51785236628) | 1313.087 | 1412.43 | 365.92 | 0.2092 |
| [cdb9ea0c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51785794823) | 1310.016 | 1403.22 | 367.56 | 0.6140 |
| [45b911c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51786384330) | 1311.733 | 1411.01 | 365.98 | 0.3538 |
| [3eb1d1b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51786847370) | 1310.183 | 1410.61 | 366.19 | 0.5830 |
| [5316acee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787333453) | 1312.648 | 1414.05 | 365.37 | 0.2239 |
| [5e769b67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787798788) | 1311.604 | 1418.72 | 365.19 | 0.2269 |
| [b97dde5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51788604232) | 1312.067 | 1409.59 | 365.65 | 0.9327 |
| [b6ccef8d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789073064) | 1312.002 | 1414.05 | 365.97 | 0.1932 |
| [de091ef3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789574632) | 1310.706 | 1413.04 | 365.30 | 0.1773 |
| [5135389f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790447553) | 1312.483 | 1413.04 | 365.95 | 0.8216 |
| [19f9d29c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790924796) | 1312.024 | 1410.61 | 368.88 | 0.1973 |
| [e46a7b3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791409403) | 1309.429 | 1405.74 | 366.57 | 0.4549 |
| [2461ce91](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791904004) | 1311.239 | 1413.45 | 365.90 | 0.2771 |
| [2f6e34c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794136667) | 1313.279 | 1411.22 | 365.80 | 0.8041 |
| [79a2957f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794863344) | 1311.993 | 1417.09 | 365.02 | 0.4891 |
| [d3723565](https://github.com/Layr-Labs/tpow.fast/actions/runs/51795317513) | 1294.273 | 1421.96 | 368.94 | 0.0831 |
| [670c5a98](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796067802) | 1310.721 | 1417.70 | 365.57 | 0.5594 |

## Verify the row and its reuse

I compared 78352 lines of
preprocessed source and tested
798 omissions and duplications.
I tried warp zero and warp four
at step eight and selected warp
four at step nine. My first
vector test counted an extra
wait in the step eight variant.
I restricted that count to the
common path. All three passed
8650752 Y1 vector checks and
131072 multicast receipts. The
extracted code ran with
optimization and with
sanitizers. Per form I tested
3145728 thread cases and
50331648 thread steps, including
every possible elected lane.

Across all 5040 cluster
assignments and both phases I
checked 362880 remote arrivals,
120960 representative waits and
645120 credits. The selected
version detected twenty changes
to the protocol. I modeled the
order of the three warpgroups
around steps eight and nine. I
replaced a redundant edge to the
step nine batch with a test that
reversed the dependency. The
model detected 48 broken
orderings over 5456 events, 8080
edges and 17220 constraints for
sixteen visits. It assumes
progress in the unchanged steps
and equivalent behavior across
rows.

CUDA 13 changed only the square
opening kernel. It grew from
4296 to 4320 static
instructions, including one
additional synchronization
instruction and two more memory
barriers. It kept 166 registers,
128 integer matrix instructions
and 54 tensor loads, with no
spills. The static number of
global reduction instructions
stays the same. Fewer threads
execute them. Both host vector
suites and all 68 CUDA 12
comparisons passed.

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
