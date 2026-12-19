# Returning activation slots early

## Hypothesis before changes, 2026-12-18

See [six.md](six.md) for profiling with eight producers.
The six regular slots can hold two full iterations. Each
of 32 readers of a band currently posts its read completion
after the first transfer of the next tile has been issued.
But the shared copy of the final stage is already in
flight during the penultimate multiply. Try waiting for
that transfer in just the signaling lane during the
penultimate stage, between commits or after both commits.
After that wait, all reads of the band's data from global
memory are complete. No credit permits an early overwrite
of a shared slot. Keep all cluster releases and waits in
place. Also test a signal at the start of the final step,
before posting the first read of the following tile.
Test whether another warp group can perform the wait,
but account for the fact that group two can get ahead
of the issuer on even steps. The ready parity needs to
be checked after the preceding use of that slot.

Independently, let producers generate the first 128
inputs while waiting for the old band readers. The
first step calls only the generator. It never writes
to the output slot and needs only the generator's own
shared memory. The block barrier at the end of this
step passes readiness to all writers. This differs
from overlapping the generation step with the
previous band's multiply, tested in study.md.
The up0 regular path was about 1,650 cycles above the
minimum per output. Aim to save 500 to 1,000 cycles
of first-layer time, about 0.25 to 0.5% over a
complete solve. Keep the four reader shapes and
the side path otherwise unchanged.

## Variants

ug0 lets the first generator run in parallel with
the old-slot check. ug1 returns the credit at step
15 before issuing the next tile. ug2 does so after
both commits of step 14. ug4 and ug5 move the signal
from group zero to groups one and two. ug6 returns
the credit at the end of step 14 after the local
wait. ug7 does the step 14 wait with the first warp
of group one. ug8 through ug11 combine ug0 with
ug1, ug2, ug4 and ug5 respectively. ug13 through
ug17 start with the separate wait of uf5 from
[handoff.md](handoff.md), adding the changes in
ug1, ug2, ug9, ug11 and ug0 respectively.

With the 13.4.92 command from slices.md, signals between
the commits in ug3 and ug12 led to C7519. ug12 also
had 28 bytes of spill stores and 32 of reloads. Skip
both. All other builds and their timing variants had
no spill or C751 diagnostics. Main register counts
were 166 to 168. The limited static check from
handoff.md found no matches.

All three groups have already acquired slot one for
step 13 when their own instructions advance to step
14. In the new path one of the groups then observes
the next parity of slot one for step 15. The
group's ordinary wait still follows before reading
shared memory. The third group releasing the even
stage only after the next odd stage is submitted
does not block issuance of step 15. That issue
requires the odd stage to be released from step 13.
The global producer never touches these shared
stages. Its earlier credit can only remove an edge
from the conservative dependency model in mixed.md.

## Results

Hardware, worker control and order scan in
[handoff.md](handoff.md). The same isolated tests
as in six.md use new inputs for checking and a
fixed model for repeated measurements. There is
no CPU worker or CPU usage score in the latter.

```sh
VERIFY=1 RAND=15847 timeout -k2 40 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 ug0_0124563_8_0 ug1_0124563_8_0 ug2_0124563_8_0 ug4_0124563_8_0 ug5_0124563_8_0 ug6_0124563_8_0 ug7_0124563_8_0 ug8_0124563_8_0 ug9_0124563_8_0 ug10_0124563_8_0 ug11_0124563_8_0 ug13_0124563_8_0 ug14_0124563_8_0 ug15_0124563_8_0 ug16_0124563_8_0 ug17_0124563_8_0
RAND=8078 timeout -k2 42 /workspace/scope/clk17 8 10 0 up0_0124563_8_0 ugp0_0124563_8_0 ugp1_0124563_8_0 ugp2_0124563_8_0 ugp4_0124563_8_0 ugp5_0124563_8_0 ugp9_0124563_8_0 ugp11_0124563_8_0 ugp15_0124563_8_0 ugp16_0124563_8_0
```

All 16 compared implementations had the same initial
checksum, `b891110455af3859`, then exact agreement
on the entire 830,472,192 bytes on each of 12 fresh
inputs. All ten diagnostic builds returned
`9c109bc23c8ddabb`. Units and definitions as in
the clock table of [six.md](six.md). With ug0 and
its combinations the waiting interval of the
signaling lane can overlap the generator work.
The split between work and wait then differs from
the split in up0.

| Probe | Main | Two rows | Octet | Narrow | Work / wait | Producer finish | Side start | Side finish | Other four |
|---|---|---|---|---|---|---:|---:|---:|---|
| ugp0_0124563_8_0 | 50983 / 7162.0 | 51024 / 7167.6 | 50915 / 7047.2 | — | 38883 / 23690 | 7103.9 | 345.5 | 6771.7 | 49675 / 6769.7 |
| ugp11_0124563_8_0 | 50323 / 7171.8 | 50430 / 7186.4 | 50295 / 7063.7 | — | 38884 / 22893 | 7119.4 | 349.9 | 6875.2 | 49683 / 6872.0 |
| ugp15_0124563_8_0 | 50074 / 7036.4 | 49961 / 7018.0 | 49895 / 6909.2 | — | 39546 / 21858 | 6970.2 | 345.3 | 6776.4 | 49686 / 6775.0 |
| ugp16_0124563_8_0 | 50288 / 7284.8 | 50240 / 7274.8 | 50157 / 7157.5 | — | 38982 / 22660 | 7216.4 | 355.0 | 6984.6 | 49674 / 6981.5 |
| ugp1_0124563_8_0 | 50904 / 7146.8 | 50828 / 7133.0 | 50738 / 7019.7 | — | 43391 / 19065 | 7086.1 | 346.1 | 6772.8 | 49696 / 6772.1 |
| ugp2_0124563_8_0 | 50081 / 7140.8 | 50072 / 7138.3 | 49988 / 7024.1 | — | 43370 / 18100 | 7083.7 | 349.9 | 6876.0 | 49677 / 6873.4 |
| ugp4_0124563_8_0 | 50091 / 7037.8 | 50078 / 7030.4 | 49989 / 6916.5 | — | 43372 / 18110 | 6977.3 | 347.6 | 6775.8 | 49685 / 6772.3 |
| ugp5_0124563_8_0 | 50305 / 7119.8 | 50448 / 7131.4 | 50351 / 7015.7 | — | 43397 / 18437 | 7070.0 | 346.9 | 6824.3 | 49684 / 6822.2 |
| ugp9_0124563_8_0 | 50109 / 7089.6 | 50099 / 7088.4 | 49969 / 6967.9 | — | 38872 / 22583 | 7024.8 | 347.6 | 6824.7 | 49688 / 6824.9 |
| up0_0124563_8_0 | 50726 / 7227.0 | 51002 / 7254.4 | 50937 / 7137.6 | — | 43399 / 19037 | 7195.3 | 349.9 | 6875.7 | 49692 / 6873.2 |

Returning credits from step 14 gets close to
50,000 cycles per iteration in some cases, cutting
hundreds of cycles from the readers. The elapsed
time depends on the sustained clock and on all the
blocks. The two tables below use uninstrumented
code. Changes use the mean of differences paired
within each round. The TOPS column reports the
median of the individual rates.

`RAND=23099 timeout -k3 91 /workspace/scope/rd11 26 16 0 ua0_0124563_8_0 ug0_0124563_8_0 ug1_0124563_8_0 ug2_0124563_8_0 ug4_0124563_8_0 ug5_0124563_8_0 ug6_0124563_8_0 ug7_0124563_8_0 ug8_0124563_8_0 ug9_0124563_8_0 ug10_0124563_8_0 ug11_0124563_8_0 ug13_0124563_8_0 ug14_0124563_8_0 ug15_0124563_8_0 ug16_0124563_8_0 ug17_0124563_8_0 uf5_0124563_8_0 uf6_0124563_8_0 uf7_0124563_8_0 uf8_0124563_8_0 uf9_0124563_8_0`

383 sensor samples for the job, median 975.0 MHz, median 308.99 W, maximum 70.0 °C, mask 0x4. Checksum `b39a24a128940482`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 935.42 | 56.00 | 3.02 | +0.000 | 0.000 |
| 1 | ug0_0124563_8_0 | 936.74 | 56.08 | 3.28 | -0.007 | 0.158 |
| 1 | ug1_0124563_8_0 | 934.20 | 55.92 | 2.66 | +0.040 | 0.105 |
| 1 | ug2_0124563_8_0 | 932.37 | 55.81 | 2.99 | +0.040 | 0.126 |
| 1 | ug4_0124563_8_0 | 933.08 | 55.86 | 3.05 | -0.092 | 0.190 |
| 1 | ug5_0124563_8_0 | 935.52 | 56.00 | 3.21 | +0.047 | 0.077 |
| 1 | ug6_0124563_8_0 | 933.59 | 55.89 | 2.94 | -0.200 | 0.121 |
| 1 | ug7_0124563_8_0 | 935.26 | 55.99 | 3.62 | +0.129 | 0.164 |
| 1 | ug8_0124563_8_0 | 933.80 | 55.90 | 2.66 | -0.239 | 0.140 |
| 1 | ug9_0124563_8_0 | 933.97 | 55.91 | 2.99 | -0.052 | 0.189 |
| 1 | ug10_0124563_8_0 | 931.46 | 55.76 | 2.87 | -0.208 | 0.192 |
| 1 | ug11_0124563_8_0 | 932.65 | 55.83 | 3.53 | -0.030 | 0.122 |
| 1 | ug13_0124563_8_0 | 934.79 | 55.96 | 2.98 | +0.077 | 0.135 |
| 1 | ug14_0124563_8_0 | 932.90 | 55.85 | 4.39 | +0.194 | 0.141 |
| 1 | ug15_0124563_8_0 | 930.33 | 55.69 | 3.77 | -0.352 | 0.122 |
| 1 | ug16_0124563_8_0 | 934.93 | 55.97 | 2.73 | -0.135 | 0.102 |
| 1 | ug17_0124563_8_0 | 930.88 | 55.72 | 3.84 | -0.341 | 0.123 |
| 1 | uf5_0124563_8_0 | 938.80 | 56.20 | 3.80 | +0.096 | 0.113 |
| 1 | uf6_0124563_8_0 | 933.56 | 55.89 | 4.29 | +0.093 | 0.147 |
| 1 | uf7_0124563_8_0 | 936.66 | 56.07 | 4.07 | +0.167 | 0.149 |
| 1 | uf8_0124563_8_0 | 931.65 | 55.77 | 3.96 | -0.221 | 0.114 |
| 1 | uf9_0124563_8_0 | 936.64 | 56.07 | 3.01 | +0.091 | 0.147 |

### Repeat on the three most promising variants

`RAND=18841 timeout -k3 50 /workspace/scope/rd11 36 32 0 ua0_0124563_8_0 ug14_0124563_8_0 uf7_0124563_8_0 ug7_0124563_8_0`

185 sensor samples for the job, median 945.0 MHz, median 309.12 W, maximum 70.0 °C, mask 0x4. Checksum `feea0e624b39b9fa`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 921.33 | 55.15 | 7.07 | +0.000 | 0.000 |
| 1 | ug14_0124563_8_0 | 921.58 | 55.17 | 8.65 | +0.192 | 0.368 |
| 1 | uf7_0124563_8_0 | 924.60 | 55.35 | 6.08 | +0.362 | 0.192 |
| 1 | ug7_0124563_8_0 | 922.62 | 55.23 | 7.73 | +0.238 | 0.324 |


Inconclusive. For ug14 the paired change was nearly
the same in both runs, but much smaller than the
variation among observations. Across the two tests
neither early return beat the separate polling of
uf7 convincingly. That version's gain in the repeat
was still below twice its standard error and the
spread across blocks of 36 calls exceeded 6% for
all four variants. Retain the timing observations
for the next change, keeping the worker unchanged.

