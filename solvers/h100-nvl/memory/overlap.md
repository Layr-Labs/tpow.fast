# Starting one row group on the next tile early

## Rationale, 2026-12-18

See frontier.md for device, reference and the first cycle
samples. A 192 by 256 tile of the ordinary product took 49,750
cycles on the main grid against 49,152 cycles of tensor work.
Each block takes three groups of 64 rows through the
same 16 steps. Earlier attempts changed issue order and the
stagger barrier near the end. They still required each of the
three warpgroups to finish and convert its output at the same
stage. Splitting the N dimension at the last multiply did not
improve throughput on the 310 W H100 NVL in study.md.

Instead, keep one K panel fixed as the final 128 terms on
every tile. One of the three groups uses this panel as the
first 128 terms of the next row tile. Its epilogue may then
overlap up to 1,024 cycles of the other two groups' work.
For 256 terms, twice as much can overlap. The corresponding
activation rows in that panel come from the next tile. The
weights are stationary over all 128 iterations of a grid.
The fixed panel also needs a one-time fill during initialization.
The expected cost is one or two of the four weight panels
retained each turn, plus a small amount of extra address logic.
Test whether this trade saves 300 cycles per ordinary tile, or
roughly 0.3% over the two ordinary layers following the first
product. Also measure the layout and fixed-panel overhead on
their own. All development kernels use the same CUDA 13.4.92
toolchain and control as in study.md, unless otherwise noted.

### Static checks

The first half-stage implementation, stg2 to stg4, branched
around the final part of the multiplication for the group that
was ahead. ptxas reported C7519 and emitted 36 drains in the
unrolled section including its prologue. A separate 256-term
loop failed to compile because a manual substitution also
changed the prologue. I discarded both. The new implementation
shifts the interpretation of a slot by one stage for the group
that starts early. All groups now see exactly 16 steps. Load
an initial stage into slot one, reverse the expected parity on
that slot, and drain it one last time at the end. On a row turn
the earlier group sees the next input row at the fixed panel
and the other groups see the current input row.

The ten stb variants avoided C7519 but spilled, with as much as
216 bytes of stack per thread. An inline register move after
computing the descriptor offset keeps ptxas from hoisting
multiple copies of this value. stc0..6 avoided both problems.
stc7 omitted the move and still spilled. For example, stc0
now has four arrivals and six drains in 32 static IGMMA
instructions in the unrolled loop, the same as the control.
The same approach in std0..22 had no spills or extra waits.
The half-stage code using two slots in one step and a wait of
depth one on every advancing group gave C7518 in sth0..8
and sth13..15. Skip these. sth9..12 drain each step instead.

Validate the schedule with two C++ programs, using the
checkout's tile_at and transfer functions from schedule.cuh.

```
g++ -std=c++17 -O3 -Wall -I "$src" phases.cpp -o phases && ./phases
g++ -std=c++17 -O3 -Wall -I "$src" halfphase.cpp -o halfphase && ./halfphase
```

For each of six ways to advance one or two groups, both tests
enumerated all 120 blocks of the main and middle grids, 128
iterations and three warpgroups. Each test checked 276,480
group results for the right row and all 32 distinct K panels.
It also checked the retained operand, transfer size and barrier
phase for each of the 2,049 stages. In a separate event simulation
I varied which groups retire two steps together and which one
waits at the end of the last step. That model includes issuer
waits on the slot, the first warp's release gate and the
per-group arrival and wait instructions. For whole stages 32
of 168 schedules could not progress. For half stages eight of
91 could not progress. I excluded those combinations.

The runs below will use the previously measured 13.4.92 baseline
and fresh hardware checks before timing. Add an independent
diagnostic that reads the device cycle counter once per tile
or on entry to the last step, start of the epilogue and start of
each tile. This should distinguish loss of issue efficiency from
memory or frequency effects. No counter reads in the worker.

### Controlling where the weight columns are used

The 16 MiB and 32 MiB diagnostic weight sets differ by 3.5%
in frontier.md and study.md. The performance falls off between
20 MiB and 24 MiB. The [GPU interconnect measurements](https://people.ece.ubc.ca/aamodt/publications/papers/realgpu-noc.micro2024.pdf)
and [L2 partition study](https://arxiv.org/abs/2608.22602)
suggest placement might matter. In an independent development
launch, log the SM receiving the first block of each cluster
and compare a few launches. Look for an assignment of 8 MiB
columns to each half of the device with less duplication.
No requirement that placement be repeatable for correctness.
Try a column ordering experiment only if assignment has enough
stability for a meaningful test. The potential target is 1%
from a 25% reduction in L2 traffic. No hardware counters or
placement queries in the worker.

### Independent cycle samples and 256-term shift

Runpod H100 NVL at 310 W, driver 595.112.07, Xeon Platinum
8452Y, CUDA 13.4.92, same tools as in study.md. The initial
worker orig was the baseline fdb2f20 with the wait disabled.
Transferring the test binaries used the host during part of
the control. Each GPU test ran on its own.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 88 python3 -u /workspace/mirror.py orig`

The 512-unit check passed. The two rates were 985.185 and
981.675 TOPS, median 983.430, 58.87% of 1,670.5, 0.357% spread,
952.5 MHz, 308.85 W, 48 °C maximum, mask 0x4, maximum 1.7423
CPU cores. The AMX assist was active.

`clk5 77 0 0 tck0 tck1 tck2 tck3 tck4 tck5 tck6 tck7 tck8 tck9`

The clock sample in the first lane of each group measured
start to start on iterations 2..125 of every main-grid block.
All ten versions agreed on `8c7aa9b196a14b16`. Instrumentation
for tck1 and tck3 adds two more marks per tile.

| Test | Source | Mean cycles, group 0 | Start of group 1 relative to group 0 | Start of group 2 relative to group 0 |
|---|---|---:|---:|---:|
| tck0 | p5 | 49758.6 | -924.3 | -1874.1 |
| tck1 | p5 | 49827.1 | -940.3 | -1943.1 |
| tck2 | stc0 | 50635.0 | -2473.1 | -4849.0 |
| tck3 | stc0 | 50885.1 | -2663.9 | -5282.4 |
| tck4 | std0 | 50645.1 | 996.0 | 528.5 |
| tck5 | std1 | 51687.7 | -3720.7 | -4296.6 |
| tck6 | std3 | 50625.9 | 721.1 | -1173.5 |
| tck7 | std6 | 50679.4 | -4437.9 | -2265.8 |
| tck8 | stg1 | 49729.7 | -884.8 | -1708.5 |
| tck9 | stc5 | 50776.8 | -2479.1 | -4964.5 |

The shift advanced the intended groups but cost about 870
cycles even for std3. With the extra marks the producer in
stc0 saw 1,303 cycles for the epilogue and 3,574 cycles for
the last step. The corresponding control had 1,524 and 2,613.
The smaller epilogue cost does not pay for the extra delay at
the last step.

`rd 72 10 0 p5 stg0 stg1 stc0 stc1 stc3 stc4 stc5 stc6 std0 std1 std2 std3 std4 std5 std6 std7 std8 std9 std10 std11 std12 std13 std14 std15 std16 std17 std18 std19 std20 std21 std22`

All 32 matched the previous checksum. The 975 sensor samples
gave 945 MHz, 309.08 W, 59 °C maximum and mask 0x4. As in
study.md there is no separate CPU measurement for isolated
kernels. p5 has the 12-panel rotation used in the worker.
stg0 changes only the activation slices to 64, 64, 32, 32 rows,
stg1 also holds the final 128-term panel fixed across tiles.
The other variants use the full 256-term shift.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 977.86 | 58.54 | 1.58 | +0.000 | 0.000 |
| 1 | stg0 | 980.53 | 58.70 | 1.43 | +0.219 | 0.085 |
| 1 | stg1 | 977.64 | 58.52 | 1.64 | +0.000 | 0.229 |
| 1 | stc0 | 965.02 | 57.77 | 2.01 | -1.312 | 0.102 |
| 1 | stc1 | 969.13 | 58.01 | 1.51 | -0.882 | 0.073 |
| 1 | stc3 | 965.92 | 57.82 | 1.70 | -1.274 | 0.074 |
| 1 | stc4 | 966.77 | 57.87 | 1.24 | -1.188 | 0.159 |
| 1 | stc5 | 964.05 | 57.71 | 1.15 | -1.510 | 0.079 |
| 1 | stc6 | 968.18 | 57.96 | 0.85 | -1.118 | 0.042 |
| 1 | std0 | 968.97 | 58.00 | 1.41 | -0.936 | 0.137 |
| 1 | std1 | 961.11 | 57.53 | 1.48 | -1.780 | 0.200 |
| 1 | std2 | 961.13 | 57.54 | 1.28 | -1.701 | 0.048 |
| 1 | std3 | 968.99 | 58.01 | 1.79 | -0.823 | 0.207 |
| 1 | std4 | 963.94 | 57.70 | 1.07 | -1.351 | 0.196 |
| 1 | std5 | 966.56 | 57.86 | 1.63 | -1.213 | 0.111 |
| 1 | std6 | 968.62 | 57.98 | 2.06 | -1.074 | 0.054 |
| 1 | std7 | 967.58 | 57.92 | 1.26 | -0.911 | 0.191 |
| 1 | std8 | 966.74 | 57.87 | 1.67 | -1.142 | 0.223 |
| 1 | std9 | 965.58 | 57.80 | 1.07 | -1.265 | 0.129 |
| 1 | std10 | 962.99 | 57.65 | 1.46 | -1.524 | 0.114 |
| 1 | std11 | 965.70 | 57.81 | 1.29 | -1.291 | 0.142 |
| 1 | std12 | 968.37 | 57.97 | 1.23 | -1.056 | 0.056 |
| 1 | std13 | 968.20 | 57.96 | 1.29 | -0.821 | 0.214 |
| 1 | std14 | 966.24 | 57.84 | 1.58 | -1.133 | 0.097 |
| 1 | std15 | 966.14 | 57.84 | 1.95 | -1.177 | 0.066 |
| 1 | std16 | 958.90 | 57.40 | 1.32 | -1.949 | 0.039 |
| 1 | std17 | 971.10 | 58.13 | 1.60 | -0.686 | 0.196 |
| 1 | std18 | 970.57 | 58.10 | 1.91 | -0.809 | 0.087 |
| 1 | std19 | 963.87 | 57.70 | 1.25 | -1.322 | 0.143 |
| 1 | std20 | 956.36 | 57.25 | 1.44 | -2.245 | 0.118 |
| 1 | std21 | 967.45 | 57.91 | 1.75 | -1.244 | 0.077 |
| 1 | std22 | 963.13 | 57.66 | 1.76 | -1.538 | 0.071 |

The stc builds advance group 2 and vary unrolling, register
moves, bias preloads and placement of the accumulator resets.
std0..4 select group masks 1, 2, 3, 5 and 6. std5..10 use
masks 1 through 6 without the final stagger barrier. std11..16
repeat these with two-step unrolling. std17..20 change how
many groups queue an additional stage, and std21..22 split each
activation panel into three 64-row pieces. Discard the whole
stage shift. The stg0 result is worth a separate replication.

### 128-term shift

`rd 72 10 0 p5 stg1 sth9 sth10 sth11 sth12 stj0 stj1 stj2 stj3 stj4 stj5 stj6 stj7 stj8`

The 15 results matched the same checksum. Over 509 samples
the clock was 1,260 MHz and the power was 306.85 W. The
maximum temperature was 60 °C and the throttle mask was 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 999.62 | 59.84 | 4.38 | +0.000 | 0.000 |
| 1 | stg1 | 986.86 | 59.08 | 4.96 | -1.082 | 0.761 |
| 1 | sth9 | 758.11 | 45.38 | 1.78 | -23.766 | 0.291 |
| 1 | sth10 | 902.97 | 54.05 | 2.82 | -9.180 | 0.307 |
| 1 | sth11 | 904.09 | 54.12 | 4.21 | -9.259 | 0.621 |
| 1 | sth12 | 901.01 | 53.94 | 1.98 | -9.600 | 0.434 |
| 1 | stj0 | 767.31 | 45.93 | 2.40 | -23.030 | 0.340 |
| 1 | stj1 | 903.36 | 54.08 | 2.49 | -9.237 | 0.569 |
| 1 | stj2 | 765.44 | 45.82 | 1.81 | -23.104 | 0.335 |
| 1 | stj3 | 938.99 | 56.21 | 3.18 | -5.827 | 0.401 |
| 1 | stj4 | 770.97 | 46.15 | 1.13 | -22.669 | 0.336 |
| 1 | stj5 | 905.54 | 54.21 | 3.15 | -9.009 | 0.307 |
| 1 | stj6 | 794.95 | 47.59 | 1.25 | -20.118 | 0.337 |
| 1 | stj7 | 955.55 | 57.20 | 3.20 | -4.137 | 0.476 |
| 1 | stj8 | 933.90 | 55.91 | 4.11 | -6.282 | 0.641 |

sth9..12 advance groups given by masks 1, 2, 4 and 6, without
the last barrier, using unroll two and deferring register resets.
stj0..5 cover masks one to six with the last barrier and normal
resets. stj6..8 use masks 1, 4 and 2, letting the first panel
retire on even steps with the second still in flight. stj9..12
tried the depth-one wait on all but the last step and gave
C7518. The best actual shift lost 4.137% even though the same
weights were available for all but one retained panel.
Discard this approach.

`rd 96 22 0 p5 stg0`

Retest the 64, 64, 32, 32 split in isolation. Same checksum,
161 samples, median 945 MHz, 309.12 W, maximum 58 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 985.24 | 58.98 | 1.37 | +0.000 | 0.000 |
| 1 | stg0 | 984.22 | 58.92 | 1.85 | -0.201 | 0.168 |

The +0.219% from the first test did not replicate. Retain the
four equal slices.

### Placement results

`nvcc -arch=sm_90a -O3 -std=c++17 place.cu -o place && ./place`

This separate profile used the 12.8 compiler installed on
the GPU host. For 32 trials of each case it allocated 231,488
bytes of dynamic shared memory in a 384-thread block and
recorded each block's SM while all the blocks were resident.
The lowest SM in each 16-block cluster was 2, 4, 6, 8, 10, 12
or 14 in that order. With 120 blocks in clusters of eight, it was 0 to 14
in steps of two, followed by 64 to 76 in steps of two. Both
orders were stable in these tests with and without cooperative
launch. That made it possible to measure the performance range
of different logical assignments using just a launch parameter.

The ordinary launch has seven full clusters of 16 blocks.
The block physically owning cluster i computes tile_at with
the cluster index given by digit i in the variant's name.
This is a fixed permutation for each launch. Every cluster
retains its 16 local ranks and all multicast masks.

First try every choice of three of the seven clusters for
the upper half of the columns, keeping the order of bands
within each half (k). Repeat the timing on du4 from study.md.
Here the second set of weights can use any three of seven
clusters together with the same remainder blocks each time (u).
The address limits in du4 make it a working set experiment
only. This latter case omits the intermediate data dependency
and cannot serve as a solver.

`rperm 40 6 0 k0123456 k1350246 k1305246 k1035246 k0135246 k1302546 k1032546 k0132546 k1023546 k0123546 k0213546 k1302456 k1032456 k0132456 k1023456 k0213456 k1024356 k0124356 k0214356 k0241356 k1302465 k1032465 k0132465 k1023465 k0123465 k0213465 k1024365 k0124365 k0214365 k0241365 k1024635 k0124635 k0214635 k0241635 k0246135`

`rperm 40 6 0 u0123456 u4560123 u4506123 u4056123 u0456123 u4501623 u4051623 u0451623 u4015623 u0415623 u0145623 u4501263 u4051263 u0451263 u4015263 u0415263 u0145263 u4012563 u0412563 u0142563 u0124563 u4501236 u4051236 u0451236 u4015236 u0415236 u0145236 u4012536 u0412536 u0142536 u0124536 u4012356 u0412356 u0142356 u0124356`

The 795 sensor samples across these two jobs gave 930 MHz,
309.12 W, 59 °C maximum and mask 0x4. All 35 k results had
checksum `8c7aa9b196a14b16`. All 35 u results had checksum
`27969a95947fafb5`. The two independent references are the
identity permutation of the corresponding type of test.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | k0123456 | 980.20 | 58.68 | 2.34 | +0.000 | 0.000 |
| 1 | k1350246 | 976.06 | 58.43 | 2.08 | -0.353 | 0.201 |
| 1 | k1305246 | 991.80 | 59.37 | 1.95 | +0.684 | 0.307 |
| 1 | k1035246 | 991.75 | 59.37 | 0.94 | +0.941 | 0.213 |
| 1 | k0135246 | 982.86 | 58.84 | 1.12 | +0.174 | 0.094 |
| 1 | k1302546 | 986.51 | 59.05 | 1.27 | +0.569 | 0.254 |
| 1 | k1032546 | 985.98 | 59.02 | 1.84 | +0.441 | 0.217 |
| 1 | k0132546 | 991.78 | 59.37 | 0.60 | +0.975 | 0.062 |
| 1 | k1023546 | 991.76 | 59.37 | 1.16 | +0.834 | 0.105 |
| 1 | k0123546 | 989.40 | 59.23 | 1.55 | +0.656 | 0.112 |
| 1 | k0213546 | 991.74 | 59.37 | 1.32 | +0.770 | 0.289 |
| 1 | k1302456 | 988.98 | 59.20 | 1.52 | +0.570 | 0.363 |
| 1 | k1032456 | 991.75 | 59.37 | 1.27 | +0.839 | 0.237 |
| 1 | k0132456 | 988.26 | 59.16 | 1.69 | +0.635 | 0.339 |
| 1 | k1023456 | 990.91 | 59.32 | 2.05 | +0.713 | 0.408 |
| 1 | k0213456 | 979.88 | 58.66 | 2.33 | -0.097 | 0.355 |
| 1 | k1024356 | 984.08 | 58.91 | 1.18 | +0.523 | 0.193 |
| 1 | k0124356 | 988.25 | 59.16 | 1.41 | +0.634 | 0.211 |
| 1 | k0214356 | 984.82 | 58.95 | 1.54 | +0.416 | 0.332 |
| 1 | k0241356 | 977.07 | 58.49 | 1.67 | -0.533 | 0.044 |
| 1 | k1302465 | 988.25 | 59.16 | 1.29 | +0.626 | 0.351 |
| 1 | k1032465 | 983.08 | 58.85 | 2.54 | +0.163 | 0.247 |
| 1 | k0132465 | 984.22 | 58.92 | 1.77 | +0.403 | 0.445 |
| 1 | k1023465 | 980.19 | 58.68 | 2.36 | -0.111 | 0.298 |
| 1 | k0123465 | 986.63 | 59.06 | 2.00 | +0.441 | 0.405 |
| 1 | k0213465 | 984.30 | 58.92 | 1.93 | +0.300 | 0.123 |
| 1 | k1024365 | 982.02 | 58.79 | 2.09 | +0.139 | 0.184 |
| 1 | k0124365 | 991.66 | 59.36 | 2.05 | +0.531 | 0.361 |
| 1 | k0214365 | 986.98 | 59.08 | 2.30 | +0.405 | 0.304 |
| 1 | k0241365 | 991.79 | 59.37 | 0.80 | +0.906 | 0.229 |
| 1 | k1024635 | 986.80 | 59.07 | 1.17 | +0.658 | 0.163 |
| 1 | k0124635 | 980.97 | 58.72 | 1.72 | -0.222 | 0.272 |
| 1 | k0214635 | 980.43 | 58.69 | 2.02 | +0.102 | 0.212 |
| 1 | k0241635 | 991.34 | 59.34 | 1.17 | +0.778 | 0.044 |
| 1 | k0246135 | 987.36 | 59.11 | 1.88 | +0.491 | 0.448 |
| 2 | u0123456 | 962.53 | 57.62 | 1.45 | +0.000 | 0.000 |
| 2 | u4560123 | 961.14 | 57.54 | 0.94 | +0.098 | 0.176 |
| 2 | u4506123 | 916.97 | 54.89 | 2.11 | -4.921 | 0.311 |
| 2 | u4056123 | 917.01 | 54.89 | 2.14 | -4.789 | 0.319 |
| 2 | u0456123 | 911.76 | 54.58 | 2.06 | -5.325 | 0.197 |
| 2 | u4501623 | 909.13 | 54.42 | 1.80 | -5.290 | 0.124 |
| 2 | u4051623 | 916.95 | 54.89 | 1.27 | -4.767 | 0.095 |
| 2 | u0451623 | 913.10 | 54.66 | 0.53 | -5.064 | 0.132 |
| 2 | u4015623 | 962.42 | 57.61 | 1.59 | +0.135 | 0.175 |
| 2 | u0415623 | 961.24 | 57.54 | 1.51 | +0.001 | 0.057 |
| 2 | u0145623 | 962.74 | 57.63 | 1.60 | -0.066 | 0.360 |
| 2 | u4501263 | 918.67 | 54.99 | 1.05 | -4.691 | 0.148 |
| 2 | u4051263 | 914.08 | 54.72 | 0.71 | -5.050 | 0.150 |
| 2 | u0451263 | 913.39 | 54.68 | 0.87 | -5.071 | 0.039 |
| 2 | u4015263 | 958.29 | 57.37 | 1.74 | -0.313 | 0.431 |
| 2 | u0415263 | 961.90 | 57.58 | 1.47 | -0.117 | 0.182 |
| 2 | u0145263 | 960.30 | 57.49 | 2.33 | -0.201 | 0.454 |
| 2 | u4012563 | 962.64 | 57.63 | 1.58 | -0.010 | 0.301 |
| 2 | u0412563 | 961.93 | 57.58 | 0.45 | +0.112 | 0.226 |
| 2 | u0142563 | 961.91 | 57.58 | 1.43 | -0.171 | 0.225 |
| 2 | u0124563 | 1008.27 | 60.36 | 1.05 | +4.875 | 0.328 |
| 2 | u4501236 | 966.70 | 57.87 | 1.14 | +0.295 | 0.116 |
| 2 | u4051236 | 966.97 | 57.89 | 0.89 | +0.495 | 0.286 |
| 2 | u0451236 | 963.61 | 57.68 | 2.50 | +0.338 | 0.433 |
| 2 | u4015236 | 967.02 | 57.89 | 2.52 | +0.615 | 0.469 |
| 2 | u0415236 | 968.66 | 57.99 | 1.93 | +0.843 | 0.172 |
| 2 | u0145236 | 962.87 | 57.64 | 1.09 | +0.171 | 0.121 |
| 2 | u4012536 | 965.38 | 57.79 | 2.27 | +0.367 | 0.228 |
| 2 | u0412536 | 962.89 | 57.64 | 1.71 | +0.239 | 0.095 |
| 2 | u0142536 | 972.44 | 58.21 | 1.87 | +1.020 | 0.177 |
| 2 | u0124536 | 961.94 | 57.58 | 1.88 | +0.085 | 0.209 |
| 2 | u4012356 | 966.57 | 57.86 | 2.34 | +0.808 | 0.149 |
| 2 | u0412356 | 962.11 | 57.59 | 2.96 | +0.433 | 0.477 |
| 2 | u0142356 | 972.77 | 58.23 | 1.43 | +1.048 | 0.118 |
| 2 | u0124356 | 961.60 | 57.56 | 2.27 | -0.117 | 0.313 |

k0132546 placed the upper eight column groups on the other
cluster in bands one and two. It led the first comparison
by 0.975%. In the second one u0124563 gave +4.875%. This
assigns clusters 0, 1, 2 and 6 to the first set of weights,
and clusters 3, 4 and 5 plus the remainder of band three to
the second. The first comparison uses the full worker's
input addresses. Recheck both before drawing a conclusion.

### Repeat placement tests

`rperm 88 20 0 k0123456 k0132546 k1035246 k0241365 k0241356`

All five results agreed with the single-set control. From
337 samples, 945 MHz, 309.21 W, 58 °C maximum and mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | k0123456 | 983.39 | 58.87 | 1.07 | +0.000 | 0.000 |
| 1 | k0132546 | 987.00 | 59.08 | 1.19 | +0.173 | 0.125 |
| 1 | k1035246 | 985.14 | 58.97 | 1.02 | +0.144 | 0.098 |
| 1 | k0241365 | 987.51 | 59.11 | 1.19 | +0.247 | 0.120 |
| 1 | k0241356 | 980.66 | 58.70 | 1.12 | -0.415 | 0.082 |

The three highest scores in the first test fell to +0.173%,
+0.144% and +0.247% over 20 longer runs, each with a
standard error of at least 0.098 percentage points. Keep
the original mapping for now. k0241356, grouping all low
columns in the first three clusters and the final one,
consistently lost throughput.

`rperm 72 12 0 k0123456 u0123456 u0124563 u4056123 k0132546`

The k results matched `8c7aa9b196a14b16` and the u results
matched `27969a95947fafb5`. Across 182 samples the medians
were 930 MHz and 308.985 W. Maximum temperature was 58 °C
and the mask was 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | k0123456 | 968.97 | 58.00 | 2.04 | +0.000 | 0.000 |
| 1 | u0123456 | 949.71 | 56.85 | 2.65 | -2.029 | 0.145 |
| 1 | u0124563 | 997.32 | 59.70 | 1.64 | +2.753 | 0.112 |
| 1 | u4056123 | 899.86 | 53.87 | 1.61 | -7.227 | 0.111 |
| 1 | k0132546 | 968.14 | 57.96 | 1.75 | +0.013 | 0.112 |

This comparison changes my assessment of the earlier
two-layer results. Assigning the matrix halves to specific
clusters overcame the measured cost of the second weight set
and gave an additional 2.753% over the ordinary kernel. The
same strategy on a single product did not give this benefit.
The experiment does not charge for synchronization or for the
initial and final bands of the producer and consumer. Testing
a real pair requires a new schedule with all these costs.

