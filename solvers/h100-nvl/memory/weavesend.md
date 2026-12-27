# Assign a weight sender to each adjacent rank pair in the opening

My PR 2718 alternated the input
sizes within second layer rank
pairs. Its median was 1310.825
TOPS, 4.621 below my PR 2527.
Its final three averaged
1310.048, 4.549 below the same
control. I returned to all
eleven files of PR 2527 for this
independent experiment.

## Alternate the sender parity

The two active weight senders of
a column originally sit next to
each other. On a step with new
weights one adjacent pair issues
64 KiB of weights and its
counterpart issues none. I give
each pair one sender. A regular
first layer pair then requests
56 KiB including inputs. On the
second layer the pair totals are
48 or 64 KiB, down from a
maximum of 96. This excludes the
occasional bias. My hypothesis
is that spreading the weight
requests could reduce the time
before all receivers have their
data.

I kept the regular opening
output ranks and both multicast
masks from PR 2527. My PR 2315
remapped the ranks. The
comparison in toufic0710 PR 1567
exchanged logical rows one and
three. Here the low row bit
selects the stage slot and the
high bit selects the weight
panel. This gives senders zero
and two for slot zero, one and
three for slot one. In my second
build the opposite parity issues
in each slot. This changes
neither the traffic volume nor
the masks.

## Return messages

Changing the senders also
changes the destinations of the
stage release messages. Lanes
two through four return to the
three other members of their
row. The outside lane pair for
the selected slot returns to the
two active senders of the
column, including the local
block when it is a sender.
Relative rank offsets of zero
and fourteen select the same
parity. One and fifteen select
the other parity. A block now
expects seven messages when it
owns the slot and three
otherwise. I changed the counts
of both generations together.
All three groups of consumers
continue to meet at the existing
barrier before the first warp
sends.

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
| [7d4a0dce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892125312) | 1308.049 | 1406.15 | 367.18 | 0.1902 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [73ab44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/52081138063) | 1312.343 | 1413.85 | 361.83 | 0.4292 |
| [ab7f1f90](https://github.com/Layr-Labs/tpow.fast/actions/runs/52081596727) | 1312.566 | 1414.46 | 365.70 | 0.2767 |
| [8238b273](https://github.com/Layr-Labs/tpow.fast/actions/runs/52082038067) | 1310.953 | 1408.56 | 365.44 | 0.3116 |
| [3623f858](https://github.com/Layr-Labs/tpow.fast/actions/runs/52082451361) | 1313.935 | 1415.47 | 362.34 | 0.2224 |
| [08ac206f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52082855621) | 1313.594 | 1421.15 | 361.13 | 0.1178 |
| [61015130](https://github.com/Layr-Labs/tpow.fast/actions/runs/52083303999) | 1312.745 | 1408.15 | 365.49 | 0.2369 |
| [e1b65d73](https://github.com/Layr-Labs/tpow.fast/actions/runs/52083714156) | 1312.747 | 1420.14 | 361.82 | 0.1499 |
| [ae8c411a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52084184908) | 1310.950 | 1411.62 | 366.45 | 0.2951 |
| [29ee4c5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52084600420) | 1314.349 | 1418.72 | 361.97 | 0.2222 |
| [77b6d715](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085046192) | 1312.526 | 1418.31 | 361.81 | 0.2114 |
| [a2f2f412](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085469009) | 1311.107 | 1414.05 | 365.86 | 0.1708 |
| [106f5eee](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085915004) | 1312.735 | 1416.89 | 361.64 | 0.2498 |
| [9fcdade4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52086392364) | 1313.272 | 1408.99 | 362.53 | 0.3081 |
| [c925f38b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52086822421) | 1313.435 | 1414.66 | 365.15 | 0.2781 |
| [f1b66e6f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52087269977) | 1312.978 | 1420.74 | 361.26 | 0.2565 |
| [6e73496c](https://github.com/Layr-Labs/tpow.fast/actions/runs/52087713149) | 1311.771 | 1411.42 | 363.80 | 0.1376 |
| [58bd8750](https://github.com/Layr-Labs/tpow.fast/actions/runs/52088142606) | 1312.577 | 1417.50 | 362.12 | 0.1362 |
| [1461035e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52088585263) | 1311.525 | 1410.61 | 365.65 | 0.2254 |
| [25d02f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089027399) | 1312.731 | 1419.93 | 361.42 | 0.2652 |
| [3c85cbb4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089421321) | 1311.491 | 1412.03 | 366.03 | 0.1246 |
| [e4acd80e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089844442) | 1311.686 | 1413.24 | 361.90 | 0.2668 |
| [14e2e3e9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52090270993) | 1311.002 | 1412.43 | 365.30 | 0.1458 |
| [f3200410](https://github.com/Layr-Labs/tpow.fast/actions/runs/52090700642) | 1308.138 | 1411.62 | 362.50 | 0.3751 |
| [f2c57f08](https://github.com/Layr-Labs/tpow.fast/actions/runs/52091163529) | 1312.354 | 1416.89 | 364.95 | 0.3124 |
| [c174d486](https://github.com/Layr-Labs/tpow.fast/actions/runs/52091565426) | 1310.183 | 1421.55 | 362.11 | 0.1265 |
| [8ce80b33](https://github.com/Layr-Labs/tpow.fast/actions/runs/52092469962) | 1313.209 | 1417.70 | 364.27 | 0.6377 |
| [56f12803](https://github.com/Layr-Labs/tpow.fast/actions/runs/52093166013) | 1312.100 | 1421.71 | 361.89 | 0.4208 |
| [d2a22ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52093584935) | 1311.456 | 1410.62 | 362.47 | 0.2080 |
| [ca9d0926](https://github.com/Layr-Labs/tpow.fast/actions/runs/52094188667) | 1308.900 | 1407.57 | 366.21 | 0.4523 |
| [32ed56e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52094629090) | 1310.893 | 1415.47 | 362.17 | 0.3251 |
| [fa4d6b0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52095090491) | 1312.054 | 1416.28 | 364.74 | 0.2348 |
| [a9712760](https://github.com/Layr-Labs/tpow.fast/actions/runs/52095909808) | 1310.825 | 1410.00 | 363.22 | 0.6930 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Verification

I extracted the new sender
lookup, return addresses, lane
filters, barrier counts, tile
transfers, weight packing and
five dimensional maps from each
CUDA 13 build. I checked the
messages of all 384 threads for
every rank and slot against the
required recipients
reconstructed from the row and
column coordinates. Each slot
has 80 messages in the cluster
and each sender gets one return
from every user of its data. I
tested four complete packing
maps. A separate simulation
included all columns on both
layers, covering the square path
even for columns assigned to
smaller clusters on hardware.

Each version passed 1317888
simulated cluster steps,
18450688 weight requests,
73802752 multicast deliveries
and eight signed products. Each
test detected sixteen injected
faults. These tests check
address and protocol invariants.
They do not measure scheduling
or latency.

On CUDA 13 only the regular
opening kernel changed. Both
sender schedules use 166
registers with 4248 static
instructions. The control has
4232 instructions. Each build
has 128 tensor instructions, 36
five dimensional multicasts and
59 moves to uniform registers in
the affected body. I found no
spills. The 68 remaining CUDA 13
bodies and all 68 CUDA 12 bodies
match PR 2527. Both host
vectors, staged comparisons and
repository checks passed.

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
