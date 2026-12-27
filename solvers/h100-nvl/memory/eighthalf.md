# Assign full input panels and weight panels to the same eight blocks

My PR 2619 used four dual
senders and paired transfers.
Its median was 1312.974 TOPS,
2.472 below my PR 2527. Its
final three averaged 1313.742,
0.855 below the same control. I
returned to all eleven files of
PR 2527 for this independent
experiment.

I kept the original panel pairs
and maps. In every opening
square the low eight ranks match
the high row bit to the low
column bit. There are exactly
two of those ranks per row and
per column. They are the only
issuers for both stages. The
high column bit selects the
input panel and the low row bit
selects the weight panel. The
sender posts both slices of its
input, either two 12 KiB reads
or 16 and 8 KiB. When the weight
is fresh the same rank sends its
32 KiB panel as two 16 KiB
transfers. The other eight ranks
post their local expected bytes
as before. My second version
selects the complementary eight
ranks.

Every active block returns to
two remote owners, with relative
XOR distances 1 and 6. Every
passive block returns to four,
with distances 10, 12, 14 and
15. Each active rank waits for
six distinct readers. Its local
readers have already joined the
96 thread gate. The other eight
never wait on empty. Each square
now sends 48 returns per step
instead of 80, removing 36900864
messages and 9225104 wait calls
across seven squares. The main
risk is extra serialization of
four transfers on one sender.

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
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [e67f15c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52038283221) | 1311.576 | 1410.81 | 361.50 | 0.6048 |
| [bb552487](https://github.com/Layr-Labs/tpow.fast/actions/runs/52038694426) | 1310.109 | 1421.55 | 362.13 | 0.3057 |
| [47fd8485](https://github.com/Layr-Labs/tpow.fast/actions/runs/52039145085) | 1312.269 | 1413.24 | 365.45 | 0.2432 |
| [c3b98500](https://github.com/Layr-Labs/tpow.fast/actions/runs/52039604187) | 1309.554 | 1408.15 | 366.41 | 0.4154 |
| [1a408dc1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52039982368) | 1311.415 | 1413.24 | 365.36 | 0.4677 |
| [4b8a6c25](https://github.com/Layr-Labs/tpow.fast/actions/runs/52040485707) | 1313.348 | 1420.74 | 361.19 | 0.0881 |
| [4d032735](https://github.com/Layr-Labs/tpow.fast/actions/runs/52040879662) | 1308.912 | 1413.24 | 363.57 | 0.2349 |
| [a40fc191](https://github.com/Layr-Labs/tpow.fast/actions/runs/52041282180) | 1310.108 | 1409.38 | 365.25 | 0.1811 |
| [c56b8ce1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52041692936) | 1311.655 | 1414.05 | 363.86 | 0.1664 |
| [86c93fea](https://github.com/Layr-Labs/tpow.fast/actions/runs/52042255697) | 1309.516 | 1411.22 | 363.36 | 0.5888 |
| [6e5bb7f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52042714467) | 1300.800 | 1402.91 | 366.55 | 0.2884 |
| [d22379f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/52043128862) | 1308.786 | 1409.19 | 363.60 | 0.3166 |
| [02b91003](https://github.com/Layr-Labs/tpow.fast/actions/runs/52043530465) | 1309.645 | 1412.84 | 362.46 | 0.3261 |
| [322faf04](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044108773) | 1308.732 | 1410.20 | 362.78 | 0.7445 |
| [26728525](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044498164) | 1310.399 | 1414.26 | 365.83 | 0.4831 |
| [a28686a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044987097) | 1312.386 | 1420.14 | 361.89 | 0.2218 |
| [17bca36b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52045449326) | 1311.955 | 1419.53 | 361.90 | 0.2635 |
| [5d95697f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52045834698) | 1313.400 | 1418.31 | 363.97 | 0.4831 |
| [fc24517d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52046284558) | 1311.652 | 1419.12 | 361.71 | 0.1806 |
| [55478c2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52046823977) | 1310.836 | 1411.62 | 363.73 | 0.5742 |
| [baa68b32](https://github.com/Layr-Labs/tpow.fast/actions/runs/52047206353) | 1312.974 | 1413.49 | 365.54 | 0.4165 |
| [a375dce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/52047612801) | 1312.647 | 1417.70 | 362.02 | 0.2084 |
| [269a6d29](https://github.com/Layr-Labs/tpow.fast/actions/runs/52048071582) | 1311.274 | 1419.32 | 362.18 | 0.2700 |
| [5de5a8b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52048609201) | 1308.148 | 1408.18 | 365.30 | 0.7039 |
| [ac4d9917](https://github.com/Layr-Labs/tpow.fast/actions/runs/52049051552) | 1311.299 | 1414.05 | 365.13 | 0.6208 |
| [ca929b5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52049449487) | 1311.389 | 1416.89 | 361.53 | 0.2524 |
| [a7e6fd52](https://github.com/Layr-Labs/tpow.fast/actions/runs/52049848628) | 1311.787 | 1412.23 | 361.96 | 0.1647 |
| [36549ffd](https://github.com/Layr-Labs/tpow.fast/actions/runs/52050286393) | 1310.472 | 1418.92 | 361.66 | 0.1767 |
| [fd66f38a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52050704720) | 1312.834 | 1413.24 | 365.81 | 0.2542 |
| [1e53e271](https://github.com/Layr-Labs/tpow.fast/actions/runs/52051157667) | 1311.467 | 1419.73 | 361.85 | 0.1643 |
| [8d3c2ccc](https://github.com/Layr-Labs/tpow.fast/actions/runs/52051605678) | 1312.196 | 1413.24 | 362.19 | 0.1607 |
| [5524daef](https://github.com/Layr-Labs/tpow.fast/actions/runs/52052041222) | 1312.545 | 1417.19 | 365.16 | 0.1739 |
| [036e412f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52052478899) | 1312.974 | 1418.51 | 361.49 | 0.2049 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I split every logical weight
request into the two physical
transfers in the device code and
replayed 15616 transfers for
both roles with both stage slots
and four row rotations. All
62464 deliveries matched the old
request sets including source,
destination, slice length and
multicast mask. I checked 164736
steps of slot reuse per square
and 256 varied schedules with
the deferred third reader. These
tests model the order of
operations without measuring
hardware overlap. Two pilot
mutations did nothing on the low
half. I retargeted them to the
intended ranks and both
optimized and sanitized versions
caught all 32 faults.

Only the routed opening square
changes in CUDA 13. The low half
uses 4312 static instructions
and 168 registers against 4232
and 166 in PR 2527. The high
half uses 4336 and 166. Each
adds eleven 4D and seven 3D
static multicast sites without
increasing the requests per
step. I checked that both have
all 128 wide signed tensor
instructions, no spills, 68
other unchanged CUDA 13
functions and all 68 matching
CUDA 12 bodies. Both host
vectors passed.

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
