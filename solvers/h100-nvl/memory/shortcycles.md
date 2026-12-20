# Timing the shorter grids

## Hypothesis before instrumentation, 2026-12-19 UTC

The twenty independent blocks in the [opening pair](shortopening.md) now
include four that take four visits per row. In the [projection
pair](shortprojection.md) these four use two kernels in their own stream.
The reduction in buffer size can pay off only if the four blocks do not
regularly finish later than the cooperative grid. A delay of 50 µs in
either central launch could cancel most of the intended benefit. Collect
paired samples of device cycles and elapsed time from the first thread in
each block. Use both the previous and proposed schedules. Keep the two
embedding producer pairs in a separate group. In the last pair record the
two independent four-block kernels separately to see if the first or
second launch starts late. The result is a diagnostic only, and the same
complete buffer checks must still pass. The measurements of throughput use
the uninstrumented kernels.

## Probes

For each block, save the thread-zero cycle counter and the low global
nanoseconds before issuing the first activation transfer and after the
last iteration, before the final cluster synchronization. For the input
pair the two markers bracket the whole embedding loop. For the independent
projection set of four blocks there are separate samples on either side of
the change in product. Measure the last invocation out of nine in each
trial. The measurement launch includes no inactive groups in a median. Use
thread zero of block zero as the origin on each trial.

Build cp96a, h, b, c, d and e from sf87a, sf87h, sc94a, sc94h, sc94d and
sc94f respectively. Build j, k, l, m, n and o from rf85a, rf85h, sc95a,
sc95h, sc95k and sc95p. Same CUDA 12.8.93 build as the corresponding
isolated kernels, without spills or suspected barrier conflicts. Register
counts for the combined grids were 164 to 168 for the opening and 159 for
the last pair. Keep the uninstrumented versions for paired speed
comparisons. Compare each set of six traces against the independent
reference.

Labels 0 and 1 are the producers and regular readers. For the opening, 2
and 3 refer to the twelve rotating readers and four embedding blocks.
Group 4 is the set of sixteen independent readers and 5 the remaining
four. For the shorter projection 5 takes the first of the two kernels and
6 takes the second. Start, end and the difference between group end and
producer end are in µs. Cycles are per iteration, from the average and
maximum block durations for that group. MHz comes from the ratio of cycles
to global time over the whole group. Report medians across the samples. No
CPU, power or temperature telemetry in the clock probe.

NVIDIA H100 NVL at the default 310 W, driver 595.112.13, AMD EPYC 9454,
2026-12-19 UTC. On the same allocation as the [opening
control](shortopening.md) with 0124563. All twelve modules with the
diagnostic code agreed with the two independent products on four fresh
inputs each, including all 830472192 bytes on the opening and all 25952256
bytes on the projection.

## Opening

```
DIRECT=1 VERIFY=1 RAND=964219 timeout -k2 47 /workspace/scope/rd96f 1 4 0 fepr0_0124563_8_0 cp96a_0124563_8_0 cp96h_0124563_8_0 cp96b_0124563_8_0 cp96c_0124563_8_0 cp96d_0124563_8_0 cp96e_0124563_8_0
DIRECT=1 STAMPS=1 RAND=964237 timeout -k2 47 /workspace/scope/rd96f 9 12 0 cp96a_0124563_8_0 cp96h_0124563_8_0 cp96b_0124563_8_0 cp96c_0124563_8_0 cp96d_0124563_8_0 cp96e_0124563_8_0 >data
```

| Test | Group | Samples | Start | End | Cycles | Max cycles | MHz | Last vs first |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cp96a | 0 | 12 | -0.1 | 11802.2 | 50676.7 | 50680.8 | 995.5 | 0.0 |
| cp96a | 1 | 12 | 0.5 | 11808.8 | 50699.0 | 50701.8 | 995.5 | 6.6 |
| cp96a | 2 | 12 | -0.5 | 11761.0 | 50493.0 | 50493.4 | 995.5 | -41.2 |
| cp96a | 3 | 12 | -0.4 | 11742.4 | 50413.4 | 50415.9 | 995.0 | -59.4 |
| cp96a | 4 | 12 | 2.2 | 11761.1 | 50471.6 | 50477.9 | 995.0 | -41.2 |
| cp96a | 5 | 12 | 2.3 | 11748.9 | 50434.4 | 50434.6 | 995.0 | -49.7 |
| cp96b | 0 | 12 | -0.1 | 13113.5 | 50639.9 | 50643.5 | 990.0 | 0.0 |
| cp96b | 1 | 12 | 0.1 | 13120.2 | 50668.1 | 50668.9 | 990.0 | 6.7 |
| cp96b | 2 | 12 | -0.7 | 13072.9 | 50486.0 | 50486.2 | 989.0 | -40.3 |
| cp96b | 3 | 12 | -0.7 | 13052.8 | 50405.5 | 50406.0 | 989.0 | -60.6 |
| cp96b | 4 | 12 | 3.0 | 13071.7 | 50450.2 | 50457.7 | 989.0 | -41.9 |
| cp96b | 5 | 12 | 3.6 | 13028.9 | 50307.6 | 50308.1 | 989.0 | -78.4 |
| cp96c | 0 | 12 | -0.0 | 13176.6 | 50305.5 | 50309.1 | 977.0 | 0.0 |
| cp96c | 1 | 12 | -0.2 | 13183.0 | 50334.2 | 50334.6 | 977.0 | 6.5 |
| cp96c | 2 | 12 | -0.6 | 13163.4 | 50228.6 | 50228.9 | 976.5 | -16.8 |
| cp96c | 3 | 12 | -0.5 | 13115.5 | 50067.2 | 50067.9 | 976.5 | -60.9 |
| cp96c | 4 | 12 | 2.7 | 13146.1 | 50119.2 | 50128.7 | 976.5 | -39.9 |
| cp96c | 5 | 12 | 3.1 | 13122.0 | 50081.8 | 50081.9 | 976.5 | -54.4 |
| cp96d | 0 | 12 | -0.1 | 13220.6 | 50741.0 | 50744.1 | 982.5 | 0.0 |
| cp96d | 1 | 12 | 0.4 | 13227.4 | 50764.7 | 50766.4 | 982.5 | 6.6 |
| cp96d | 2 | 12 | -0.5 | 13177.7 | 50572.8 | 50573.1 | 981.5 | -42.2 |
| cp96d | 3 | 12 | -0.4 | 13159.4 | 50500.9 | 50502.7 | 981.5 | -61.1 |
| cp96d | 4 | 12 | 3.7 | 13175.9 | 50205.8 | 50550.0 | 981.5 | -46.9 |
| cp96d | 5 | 12 | 4.2 | 13078.6 | 50172.1 | 50172.4 | 981.5 | -136.3 |
| cp96e | 0 | 12 | -0.1 | 13250.8 | 50479.4 | 50483.2 | 975.0 | 0.0 |
| cp96e | 1 | 12 | -0.0 | 13257.7 | 50509.2 | 50509.9 | 975.0 | 6.8 |
| cp96e | 2 | 12 | -0.7 | 13216.5 | 50361.6 | 50361.8 | 974.0 | -35.7 |
| cp96e | 3 | 12 | -0.6 | 13189.7 | 50241.4 | 50242.2 | 974.0 | -61.0 |
| cp96e | 4 | 12 | 3.2 | 13207.9 | 50291.6 | 50299.4 | 974.0 | -42.7 |
| cp96e | 5 | 12 | 3.4 | 13202.2 | 50276.0 | 50276.7 | 974.0 | -50.0 |
| cp96h | 0 | 12 | -0.1 | 11949.8 | 50584.0 | 50587.3 | 982.5 | 0.0 |
| cp96h | 1 | 12 | 0.2 | 11956.5 | 50614.4 | 50615.7 | 982.5 | 6.5 |
| cp96h | 2 | 12 | -0.8 | 11908.5 | 50411.4 | 50411.9 | 981.5 | -41.1 |
| cp96h | 3 | 12 | -0.7 | 11888.8 | 50320.6 | 50321.3 | 981.5 | -61.1 |
| cp96h | 4 | 12 | 2.1 | 11907.7 | 50380.1 | 50389.3 | 981.5 | -42.1 |
| cp96h | 5 | 12 | 2.3 | 11900.3 | 50356.8 | 50357.0 | 981.5 | -49.6 |

## Projection

```
VERIFY=1 RAND=965219 timeout -k2 47 /workspace/scope/rd96p 1 4 1 prhead0_0124563_8_0 cp96j_0124563_8_0 cp96k_0124563_8_0 cp96l_0124563_8_0 cp96m_0124563_8_0 cp96n_0124563_8_0 cp96o_0124563_8_0
STAMPS=1 RAND=965237 timeout -k2 47 /workspace/scope/rd96p 9 12 1 cp96j_0124563_8_0 cp96k_0124563_8_0 cp96l_0124563_8_0 cp96m_0124563_8_0 cp96n_0124563_8_0 cp96o_0124563_8_0 >data
```

| Test | Group | Samples | Start | End | Cycles | Max cycles | MHz | Last vs first |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cp96j | 0 | 12 | -0.1 | 11611.7 | 51258.5 | 51262.3 | 1020.0 | 0.0 |
| cp96j | 1 | 12 | -0.1 | 11572.1 | 51074.5 | 51077.5 | 1019.0 | -39.8 |
| cp96j | 4 | 12 | 0.9 | 11607.4 | 51125.4 | 51229.3 | 1019.0 | -4.4 |
| cp96j | 5 | 12 | 1.0 | 11758.7 | 51678.6 | 51679.2 | 1019.0 | 146.1 |
| cp96k | 0 | 12 | -0.0 | 11607.6 | 51260.9 | 51265.2 | 1020.0 | 0.0 |
| cp96k | 1 | 12 | 0.0 | 11568.3 | 51077.8 | 51081.2 | 1019.0 | -39.6 |
| cp96k | 4 | 12 | 1.0 | 11604.7 | 51160.4 | 51229.0 | 1019.0 | -4.0 |
| cp96k | 5 | 12 | 1.2 | 11745.8 | 51654.0 | 51654.6 | 1019.5 | 141.6 |
| cp96l | 0 | 12 | -0.0 | 12620.2 | 51125.2 | 51128.2 | 1005.0 | 0.0 |
| cp96l | 1 | 12 | -0.2 | 12579.6 | 50954.6 | 50956.3 | 1004.0 | -40.5 |
| cp96l | 4 | 12 | 0.6 | 12602.3 | 50972.2 | 51045.7 | 1004.0 | -19.9 |
| cp96l | 5 | 12 | 0.9 | 6252.6 | 50661.1 | 50661.5 | 1004.0 | -6351.2 |
| cp96l | 6 | 12 | 6258.0 | 12659.5 | 51879.1 | 51879.9 | 1005.0 | 52.4 |
| cp96m | 0 | 12 | -0.1 | 12437.8 | 51143.2 | 51145.9 | 1020.0 | 0.0 |
| cp96m | 1 | 12 | -0.4 | 12398.0 | 50973.9 | 50976.4 | 1019.0 | -39.8 |
| cp96m | 4 | 12 | 0.6 | 12416.3 | 50981.7 | 51046.2 | 1019.0 | -22.9 |
| cp96m | 5 | 12 | 0.8 | 6180.1 | 50657.9 | 50658.3 | 1019.0 | -6281.7 |
| cp96m | 6 | 12 | 6185.5 | 12484.4 | 51821.6 | 51821.9 | 1020.0 | 32.2 |
| cp96n | 0 | 12 | -0.0 | 12433.8 | 51142.2 | 51144.8 | 1020.0 | 0.0 |
| cp96n | 1 | 12 | -0.1 | 12394.0 | 50972.8 | 50974.6 | 1019.0 | -39.8 |
| cp96n | 4 | 12 | 1.0 | 12416.3 | 50985.0 | 51050.7 | 1019.0 | -18.4 |
| cp96n | 5 | 12 | 0.5 | 6192.7 | 50811.8 | 50812.7 | 1019.0 | -6257.9 |
| cp96n | 6 | 12 | 6198.1 | 12499.0 | 51886.2 | 51886.7 | 1020.0 | 57.9 |
| cp96o | 0 | 12 | -0.1 | 12803.9 | 51126.4 | 51129.3 | 990.0 | 0.0 |
| cp96o | 1 | 12 | -0.5 | 12762.7 | 50958.1 | 50959.7 | 989.0 | -41.1 |
| cp96o | 4 | 12 | 0.5 | 12783.1 | 50971.3 | 51049.0 | 989.0 | -19.2 |
| cp96o | 5 | 12 | 0.9 | 6350.3 | 50874.4 | 50876.0 | 989.0 | -6419.5 |
| cp96o | 6 | 12 | 6355.9 | 12815.0 | 51555.3 | 51556.1 | 990.0 | 20.1 |

## Interpretation

The opening kept the same limiting readers. Group 1 finished 6.5 to 6.8 µs
after group 0, with even the closest group of four finishing 49.7 µs
early. This leaves enough time to take on the staggered work. The
projection had a different result. On j and k the group of four trailed
the producers by 142 to 146 µs. The two shorter launches reduced the
median delay to 20 to 58 µs, including about 5 µs between the first and
second. This still matters, especially on n. The 16 independent readers
finished about 20 µs early on those shorter launches. The four-block
projection is the first place to look for further redistribution.
Comparing cycles per iteration across roles also shows why the time
between the two launches cannot by itself explain the remaining delay. The
second projection in l costs about 51879 cycles per visit versus 50661 for
the first.
