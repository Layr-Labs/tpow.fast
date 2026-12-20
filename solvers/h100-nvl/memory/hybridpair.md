# Combining four-row producers with the two-row readers

## Hypothesis before changes, 2026-12-18

The new design in [fourpair.md](fourpair.md) changes
both producer and consumer tile shapes in the schedule
of [partitions.md](partitions.md). A 4 by 4 group
saves 10 KiB of unique data per fresh step per block
compared with a 2 by 8. However, the three consumer
groups cannot cover four rows every iteration. They
change columns at least three times in four. Compare
only the producer change with pe0. Combine the two
old producing pairs of clusters into one four-cluster
strip of four rows. The low two rows pass through
one two-row ring every step. The high two alternate
between a separate ring and the final pass. Use the
original short assignments of 198, 198 and 196
steps for the three consuming clusters. The first
two consumers now always read the same columns,
including when they change rows. Opening and closing
use the same four-row approach as the new design.

Separate the readers with one publication and return
counter per row. Keep 16 writer blocks per row and
the dependency on 16 returning reads per row, each
with one signaling lane per block. In particular
the extra reader posts eight completions per row
per iteration and must visit both halves. Check the
same occupancy, address, credit and acyclicity
conditions as in fourpair.md. Aim to save 0.4% on
the pair over the original pe0 with firm controls
against two consecutive independent layers.

### Static checks

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 links24.cpp -o check24 && ./check24`

The first six distinct address schedules at 35
possible selections gave 210 cases, 7,096,320
output tiles, 113,541,120 transfer stages and
48,535,200 peer checks. The host model used the
same dependency graph as in fourpair.md, with
two different depths for the overwrites. It checked
each ring address, source and destination, ready
and empty counts, absence of cycles, retained
operands and multisets of input and output columns.
All passed. There are 586 ring rows. The last pass
starts at 256 and covers 214.

The initial four-step unroll with one publication
per warp group used 32 bytes of spill stores and
32 bytes of reloads. A block publication, changing
the accumulator reset placement or using two-step
unrolling each removed that traffic when tested on
its own. Compare step-14 waits and three-slot rings
on the variant with block publication. Run the same
host model for the additional ring depth.

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 links24b.cpp -o check24b && ./check24b`

With the seventh distinct schedule the host checks
passed 245 cases, 8,279,040 output tiles, 132,464,640
stages and 56,624,400 peer checks. The builds use
the same toolchain as fourpair.md. Versions vj0,
vj2, vj6–13, vj20 and vj23 had 20–40 bytes of
spills and reloads and were excluded. The other
ten used 161–163 registers with no spills or C751
diagnostics and no findings from the limited check
in handoff.md applied to co_pair. They are

| Code | Difference from vj0 |
|---|---|
| vj1 | Publish per block |
| vj3 | Unroll two |
| vj4 | Reset registers after quantization |
| vj5 | Three slots for the two main readers |
| vj21 | Block publication and unroll two |
| vj22 | Block publication and wait at step 14 |
| vj24 | Block publication and both reader phases zero |
| vj25 | Late reset and wait at step 12 |
| vj26 | Late reset and reader phases 0 and 4 |
| vj27 | Late reset and rings of four and three slots |

The default is two slots of each kind with publication
per warp group, overwrite check at step 2 and readers
starting at panels 16 and 24. Both controls and driver
as in [fourpair.md](fourpair.md).

### Device comparison

Hardware and reference worker in
[firstside.md](firstside.md). These are isolated
measurements covering the two 4,096 by 4,096
hidden matrices with 202,752 input rows. CPU work
and other layers are excluded.

```sh
VERIFY=1 DIRECT=1 RAND=97254 timeout -k2 44 /workspace/scope/rd23 1 8 0 pairfour_0124563_8_0 pairtwo_0124563_8_0 vj1_0124563_8_0 vj3_0124563_8_0 vj4_0124563_8_0 vj5_0124563_8_0 vj21_0124563_8_0 vj22_0124563_8_0 vj24_0124563_8_0 vj25_0124563_8_0 vj26_0124563_8_0 vj27_0124563_8_0
```

Both controls and all 10 variants produced the
same initial checksum `66ba6ea594163ba2`. Every
byte of the final result agreed for the initial
input and eight more with randomized prior buffer
contents, 830,472,192 bytes each. Changes use
pairfour as the reference. Each shuffled round
is followed by one in the reverse order.

`DIRECT=1 RAND=11893 timeout -k3 81 /workspace/scope/rd23 16 14 0 pairfour_0124563_8_0 pairtwo_0124563_8_0 vj1_0124563_8_0 vj3_0124563_8_0 vj4_0124563_8_0 vj5_0124563_8_0 vj21_0124563_8_0 vj22_0124563_8_0 vj24_0124563_8_0 vj25_0124563_8_0 vj26_0124563_8_0 vj27_0124563_8_0`

215 sensor samples for the job, median 990.0 MHz, median 308.63 W, maximum 63.0 °C, mask 0x4. Checksum `9f0878fe14b077a9`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairfour_0124563_8_0 | 999.12 | 59.81 | 1.60 | +0.000 | 0.000 |
| 1 | pairtwo_0124563_8_0 | 990.19 | 59.28 | 1.47 | -0.977 | 0.170 |
| 1 | vj1_0124563_8_0 | 994.70 | 59.55 | 2.74 | -0.555 | 0.217 |
| 1 | vj3_0124563_8_0 | 989.87 | 59.26 | 2.63 | -0.839 | 0.276 |
| 1 | vj4_0124563_8_0 | 994.51 | 59.53 | 3.09 | -0.404 | 0.303 |
| 1 | vj5_0124563_8_0 | 990.36 | 59.29 | 3.09 | -0.841 | 0.217 |
| 1 | vj21_0124563_8_0 | 991.36 | 59.35 | 1.27 | -0.756 | 0.177 |
| 1 | vj22_0124563_8_0 | 991.34 | 59.34 | 2.11 | -0.606 | 0.179 |
| 1 | vj24_0124563_8_0 | 993.87 | 59.50 | 2.63 | -0.430 | 0.363 |
| 1 | vj25_0124563_8_0 | 990.57 | 59.30 | 2.34 | -0.957 | 0.221 |
| 1 | vj26_0124563_8_0 | 991.85 | 59.37 | 1.54 | -0.857 | 0.180 |
| 1 | vj27_0124563_8_0 | 990.46 | 59.29 | 1.37 | -1.023 | 0.167 |

Revert the hybrid. It regained much of the loss of
the four-row consumer against the control, but
still gave a negative comparison for every variant.
The two closest cases were vj4 and vj24. At this
scale their difference from the control is uncertain
and the earlier two-row schedule also loses.

The [additional device checks](innerorder.md) on
vj1, vj3 and vj4 passed memcheck. Each
complete result matched the reference in that test.

