# Join full third layer input and weight panels at eight fixed senders

My PR 2630 used one request per
weight panel on the opening
squares. Its median was 1312.310
TOPS, 3.136 below my PR 2527.
Its final three averaged
1312.254, 2.342 below the same
control. I returned to all
eleven files of PR 2527 for this
independent experiment.

In each routed third layer
square the first eight ranks now
issue a full input panel each,
plus one weight panel when
needed. The two owners of each
activation row differ in the
high column bit. The two owners
of each weight column differ in
the low row bit. I kept the same
eight in the second build. I
kept the original 32 KiB linear
weight requests. For the input I
use the existing 24 KiB
descriptor from the middle and
side paths. The two 12 KiB loads
used to read the first and last
three sectors. Now each request
reads all six in order at the
same spacing of eight MiB. This
reduces the square activation
requests from 7907328 to 3953664
in a full bundle.

The active senders wait for
three remote readers on each
axis. The other ranks send four
remote messages and skip
waiting. Every block still joins
the 96 thread local reader gate.
The three squares remove
15814656 messages and 3953616
waits over the full bundle. I
retained the original barrier
counts and peer choices on the
fourth layer. One risk is that
the issuing warp has less
opportunity to overlap the
activation and weight requests.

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
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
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
| [169e275b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52052871617) | 1311.216 | 1413.04 | 365.70 | 0.1132 |
| [3d372e88](https://github.com/Layr-Labs/tpow.fast/actions/runs/52053256305) | 1307.576 | 1411.01 | 362.91 | 0.3926 |
| [5d5ee36a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52053671667) | 1312.930 | 1419.93 | 363.42 | 0.4511 |
| [6acb1a92](https://github.com/Layr-Labs/tpow.fast/actions/runs/52054062946) | 1312.336 | 1413.85 | 365.70 | 0.2574 |
| [6d4343db](https://github.com/Layr-Labs/tpow.fast/actions/runs/52054461324) | 1311.957 | 1420.34 | 362.18 | 0.2011 |
| [0f0d8241](https://github.com/Layr-Labs/tpow.fast/actions/runs/52055003667) | 1307.320 | 1410.81 | 362.54 | 0.6154 |
| [1bbe66b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52055397084) | 1311.722 | 1414.26 | 365.89 | 0.4243 |
| [640caf65](https://github.com/Layr-Labs/tpow.fast/actions/runs/52055797480) | 1311.137 | 1411.42 | 364.38 | 0.2073 |
| [ad958724](https://github.com/Layr-Labs/tpow.fast/actions/runs/52056194646) | 1312.241 | 1418.11 | 361.85 | 0.1867 |
| [b4970ea9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52056702497) | 1314.104 | 1421.15 | 361.94 | 0.2292 |
| [60e982a1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52057095271) | 1312.310 | 1413.85 | 365.16 | 0.1376 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed 15814656 activation
sectors under complementary
handle phases and checked 9664
transfer requests over two
slots, four rotations and ten
boundary visits. The 38656
deliveries and 576 retained
panels matched PR 2527. The test
also covers 164736 releases, 256
short schedules and 32 injected
faults. I ran optimized and
sanitized versions. These checks
cover source addresses, byte
counts and the return graph.
They do not measure hardware
timing.

The first two CUDA 13 builds
spilled 100 or 120 bytes, so I
reduced the third layer bias
preload from ten pairs to eight.
This adds shared memory reads.
The submitted build keeps five
pairs for layer four. The
control build keeps three. The
routed closing square drops from
4592 static instructions to 4568
in both. The register counts are
168 and 166. Each preserves all
144 wide signed tensor
instructions and eight narrow
instructions in that body. I
checked for spills and
serialization warnings in CUDA
13 and compared all 68 other
functions against PR 2527. Both
host suites passed and all 68
CUDA 12 bodies match, including
the original stack allocation.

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
