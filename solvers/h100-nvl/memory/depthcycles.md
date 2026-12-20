# Timing deeper slots and four-block clusters, 2026-12-19 UTC

## Hypothesis before adding probes

The [capacity](deeperrows.md) and [four-block](fourblocks.md)
experiments both affect the same two products. An improvement
on one group can be obscured by slower execution in the other.
Measure the elapsed cycles of both, with identical instrumentation
to [the original measurement](shortcycles.md). Check for changes
of 400 cycles per iteration or more in one of the larger groups,
and for at least 40 microseconds saved in the total time of the
two four-block visits. Look for an opportunity to combine
changes with gains in different groups. Keep all probes out of
the timed kernel comparisons and the solver.

## Cases

Each timed block uses one thread to record two pairs of samples,
one just before issuing the first activation transfer and one
after the last iteration. The global timer provides start and
finish relative to the first block, and the cycle counter
gives mean and maximum cycles per visit within each group. Use
248 visits for groups 0 (writers), 1 (cooperative readers) and
4 (independent readers). Groups 5 and 6 are the two launches of
four blocks, 124 visits each. Read the last call of nine in each
of twelve shuffles. The last column subtracts the latest writer
finish within the same call. Report medians of the twelve values,
with times in microseconds. Use cp96l as the reference.

| Probe | Kernel |
|---|---|
| cp96l | sc95a |
| cp96p | dr108b |
| cp96q | dr108e |
| cp96r | dr108f |
| cp96s | dr108k |
| cp96t | ax109c |
| cp96u | ax109f |
| cp96v | ax109g |
| cp96w | ax109h |
| cp96x | ax109i |
| cp96y | ax109j |

## Results

NVIDIA H100 80GB HBM3 at the default 700 W, driver 595.112.07, Intel Xeon
Platinum 8480C. Development tests only. Initial control from the
unmodified solver on CUDA 13.4.92, using `REPS=1 UNITS=4194304 WARM=0
GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig`. Both calls
passed. Median 1,675.706 TOPS or 84.67% of nominal peak, spread 0.280%,
1,627.5 MHz, 698.41 W, 51 °C maximum, mask 0x4, maximum 1.7373 CPU cores.
The assignment sweep `timeout -k3 62 /workspace/scope/weights8 10 6
1087537 1 48` picked 0124563 on all ten rounds.

Probes used CUDA 12.8.93, CUTLASS v3.9.2, sm_90a and the same
compilation as [the capacity tests](deeperrows.md). In addition
to cp96l, ten probe builds compiled cleanly without stack use,
spills, WGMMA serialization or suspect uses of uniform registers
in the divergent paths. The combined kernels used 159 registers.
All twelve workers including prhead0 matched on the original input
and four more complete 25,952,256-byte comparisons. No CPU,
power or temperature samples on the clock measurements.

```
VERIFY=1 RAND=1105219 timeout -k2 68 /workspace/scope/rd96p 1 4 1 prhead0_0124563_8_0 cp96l_0124563_8_0 cp96p_0124563_8_0 cp96q_0124563_8_0 cp96r_0124563_8_0 cp96s_0124563_8_0 cp96t_0124563_8_0 cp96u_0124563_8_0 cp96v_0124563_8_0 cp96w_0124563_8_0 cp96x_0124563_8_0 cp96y_0124563_8_0
STAMPS=1 RAND=1105237 timeout -k2 68 /workspace/scope/rd96p 9 12 1 cp96l_0124563_8_0 cp96p_0124563_8_0 cp96q_0124563_8_0 cp96r_0124563_8_0 cp96s_0124563_8_0 cp96t_0124563_8_0 cp96u_0124563_8_0 cp96v_0124563_8_0 cp96w_0124563_8_0 cp96x_0124563_8_0 cp96y_0124563_8_0 >data
```

| Probe | Group | Samples | Start | End | Cycles | Max cycles | MHz | Last vs writer |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| cp96l | 0 | 12 | -0.1 | 7952.1 | 52032.2 | 52072.2 | 1623.0 | 0.0 |
| cp96l | 1 | 12 | -0.3 | 7927.2 | 52003.6 | 52032.3 | 1626.0 | -24.7 |
| cp96l | 4 | 12 | 0.5 | 7930.8 | 51954.4 | 52034.0 | 1624.5 | -22.5 |
| cp96l | 5 | 12 | 1.0 | 3968.3 | 52040.6 | 52041.4 | 1624.0 | -3979.2 |
| cp96l | 6 | 12 | 3972.4 | 8009.1 | 52901.6 | 52902.0 | 1625.0 | 50.2 |
| cp96p | 0 | 12 | 0.0 | 7848.0 | 51496.3 | 51512.1 | 1629.0 | 0.0 |
| cp96p | 1 | 12 | -0.2 | 7830.4 | 51433.1 | 51461.1 | 1630.5 | -17.6 |
| cp96p | 4 | 12 | 0.4 | 7834.5 | 51427.7 | 51498.2 | 1630.0 | -9.5 |
| cp96p | 5 | 12 | 0.8 | 3910.4 | 51521.5 | 51522.1 | 1633.0 | -3932.5 |
| cp96p | 6 | 12 | 3914.0 | 7933.5 | 52743.1 | 52743.4 | 1627.0 | 94.4 |
| cp96q | 0 | 12 | -0.0 | 7893.8 | 51301.8 | 51320.7 | 1609.5 | 0.0 |
| cp96q | 1 | 12 | -0.5 | 7892.1 | 51343.9 | 51426.3 | 1611.5 | -1.6 |
| cp96q | 4 | 12 | 0.3 | 7906.7 | 51318.8 | 51466.6 | 1610.5 | 17.4 |
| cp96q | 5 | 12 | 0.7 | 3960.0 | 51437.1 | 51438.7 | 1611.0 | -3933.8 |
| cp96q | 6 | 12 | 3964.0 | 8016.8 | 52736.7 | 52737.0 | 1611.5 | 122.0 |
| cp96r | 0 | 12 | -0.1 | 7862.8 | 51377.3 | 51386.3 | 1620.5 | 0.0 |
| cp96r | 1 | 12 | -0.2 | 7868.9 | 51488.5 | 51499.2 | 1621.0 | 6.1 |
| cp96r | 4 | 12 | 0.3 | 7875.7 | 51460.4 | 51522.8 | 1620.5 | 17.1 |
| cp96r | 5 | 12 | 0.8 | 3947.7 | 51590.1 | 51591.0 | 1619.5 | -3912.8 |
| cp96r | 6 | 12 | 3951.2 | 7985.6 | 52788.2 | 52788.7 | 1622.5 | 126.4 |
| cp96s | 0 | 12 | -0.1 | 7795.0 | 50986.5 | 51026.9 | 1621.5 | 0.0 |
| cp96s | 1 | 12 | -0.4 | 7856.9 | 51548.6 | 51562.5 | 1626.0 | 61.9 |
| cp96s | 4 | 12 | 0.3 | 7867.6 | 51466.0 | 51565.8 | 1624.0 | 71.0 |
| cp96s | 5 | 12 | 1.0 | 3944.7 | 51679.9 | 51680.9 | 1623.5 | -3853.7 |
| cp96s | 6 | 12 | 3948.0 | 7979.0 | 52792.9 | 52793.3 | 1624.0 | 183.0 |
| cp96t | 0 | 12 | -0.0 | 7935.3 | 51972.8 | 51994.3 | 1625.5 | 0.0 |
| cp96t | 1 | 12 | -0.4 | 7910.1 | 51903.3 | 51945.8 | 1626.5 | -25.2 |
| cp96t | 4 | 12 | 0.4 | 7911.9 | 51861.8 | 51939.9 | 1626.5 | -23.3 |
| cp96t | 5 | 12 | 0.7 | 3890.7 | 50995.8 | 50996.2 | 1626.5 | -4046.4 |
| cp96t | 6 | 12 | 3893.9 | 7850.9 | 51877.7 | 51878.4 | 1626.5 | -88.7 |
| cp96u | 0 | 12 | -0.0 | 7862.0 | 51932.7 | 51963.9 | 1638.0 | 0.0 |
| cp96u | 1 | 12 | -0.2 | 7837.2 | 51891.8 | 51923.3 | 1641.0 | -24.9 |
| cp96u | 4 | 12 | 0.7 | 7838.2 | 51826.4 | 51913.5 | 1639.5 | -23.2 |
| cp96u | 5 | 12 | 0.8 | 3882.5 | 51321.4 | 51321.8 | 1639.5 | -3982.4 |
| cp96u | 6 | 12 | 3886.1 | 7805.2 | 51860.7 | 51862.0 | 1639.5 | -58.7 |
| cp96v | 0 | 12 | -0.0 | 7950.4 | 51909.0 | 51924.3 | 1618.5 | 0.0 |
| cp96v | 1 | 12 | -0.2 | 7925.5 | 51792.9 | 51807.8 | 1619.0 | -25.1 |
| cp96v | 4 | 12 | 0.4 | 7926.4 | 51767.7 | 51803.3 | 1619.0 | -23.5 |
| cp96v | 5 | 12 | 1.1 | 3917.4 | 51137.8 | 51138.9 | 1619.0 | -4033.6 |
| cp96v | 6 | 12 | 3921.2 | 7887.7 | 51825.2 | 51825.8 | 1619.0 | -62.7 |
| cp96w | 0 | 12 | -0.0 | 7857.6 | 52003.0 | 52030.8 | 1637.5 | 0.0 |
| cp96w | 1 | 12 | -0.3 | 7832.8 | 51955.3 | 51995.6 | 1645.0 | -24.7 |
| cp96w | 4 | 12 | 0.6 | 7835.0 | 51895.7 | 51985.0 | 1640.5 | -22.4 |
| cp96w | 5 | 12 | 0.8 | 3930.6 | 51979.7 | 51980.0 | 1639.0 | -3927.0 |
| cp96w | 6 | 12 | 3934.5 | 7903.4 | 52572.9 | 52573.7 | 1641.0 | 37.9 |
| cp96x | 0 | 12 | -0.1 | 7762.2 | 52034.4 | 52054.4 | 1663.5 | 0.0 |
| cp96x | 1 | 12 | -0.3 | 7737.6 | 51953.2 | 51966.5 | 1664.0 | -24.5 |
| cp96x | 4 | 12 | 0.5 | 7739.1 | 51927.6 | 51966.0 | 1664.0 | -23.0 |
| cp96x | 5 | 12 | 0.7 | 3827.2 | 51316.4 | 51317.1 | 1664.0 | -3935.0 |
| cp96x | 6 | 12 | 3830.9 | 7703.1 | 51950.5 | 51951.9 | 1664.0 | -61.5 |
| cp96y | 0 | 12 | -0.0 | 7898.8 | 51995.8 | 52010.1 | 1634.0 | 0.0 |
| cp96y | 1 | 12 | -0.3 | 7873.9 | 51922.6 | 51944.3 | 1634.0 | -24.8 |
| cp96y | 4 | 12 | 0.4 | 7875.1 | 51869.1 | 51944.1 | 1634.0 | -23.5 |
| cp96y | 5 | 12 | 1.7 | 3874.5 | 51066.2 | 51066.5 | 1634.0 | -4022.8 |
| cp96y | 6 | 12 | 3878.2 | 7811.2 | 51839.8 | 51841.1 | 1634.0 | -86.3 |

## Decision

The 32-column case q lowered the writers from 52,032 to 51,302
cycles per visit and readers from 52,004 to 51,344. Its last four
blocks finished 122 microseconds late compared with 50.2 on l.
Going to 64 columns put the writer even farther ahead of all
the other groups. In contrast in t the last blocks finished 88.7
microseconds early. The 1 by 4 and 2 by 2 schedules saved
about 1,000 cycles per visit on the last hidden product of those
blocks but left the central writers close to 52,000 cycles.
Test both changes together, including the 1 by 4 case with
32 columns. These are isolated samples on the high-clock GPU.
Measure uninstrumented graph rates to check the prediction.
