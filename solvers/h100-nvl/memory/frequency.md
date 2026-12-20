# Product cycles across clock rates

## Hypothesis before measuring, 2026-12-18

The regular products in [projection.md](projection.md)
and [tailgroups.md](tailgroups.md) lose very few
cycles on the sustained 310 W developer GPU. However,
the median of the official per-trial mean SM clocks
in the result for 313e3305 was around 1,399 MHz.
This differs materially from the sustained state in
a development comparison. A trial average is also
different from a measurement within a single kernel.

Add global timer and SM cycle samples to the same
two-row and four-row products using the diagnostic
method from tailgroups.md. Check if either kernel
loses its margin as frequency rises during short
bursts. A change of 200 cycles in the slowest group
is worth about 0.4% on the relevant product if it
translates to a wall-time change. Examine both mean
and worst group and repeat for the last layer. Vary
the panel phase and layout with no clock, power or
device setting changes. Exclude all counters, probe
loops and artificial test buffers from workers.

### Test design

Use the H100 NVL and the fresh control from
[splitinput.md](splitinput.md), same driver and compiler.
The three variants add a global timer sample next to
the cycle sample already taken from each of three groups
in each block on every iteration. For every group take
differences from iteration 2 to 126, divide by the 124
intervals, and keep the average and largest counts. The
clock estimate is 1,000 times the sum of SM cycle counts
divided by the sum of elapsed nanoseconds for the same
groups. Classify launches using the frequency in the
112 main blocks, since these account for most of the
work. The side groups can have different estimates when
the clock changes during execution. Take only the last
launch in each group of repeats. There is a 600 ms pause
before each eighth round, including round zero. The order
of modules is shuffled and reversed on alternating rounds.
The first command uses two launches per measurement. In
a separate test use one and give the device a five-second
break before each layer test.

* vb0 uses the original two-row main clusters at increment
  12 in the current scheduling header. Its runtime layout
  argument is ignored.
* vb1 follows the mainline four-row clusters, increment 16,
  12 or zero in panels as selected by 8, 6 or 0 in the name.
* vb2 uses the four-row groups with the change in sx2
  of [tailgroups.md](tailgroups.md).

The same shared object flags as in slices.md were used.
All three builds had no spills or C751 warnings. The
standalone diagnostics report cycles, not scored TOPS.

```sh
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -Xptxas=-v --cudart shared clk28.cu -L "$root/lib" -ldl -o "$tmp/bin134/clk28"
for head in 0 1;do
echo "head $head"
RAND=319428 timeout -k2 30 /workspace/scope/clk28 2 48 "$head" vb0_4012356_8_0 vb1_4012356_8_0 vb1_4012356_6_0 vb1_4012356_0_0 vb2_4012356_8_0 | awk -v head=$head '{print head,$0}' >> data
done
for head in 0 1;do
echo "head $head"
sleep 5
RAND=45308 timeout -k2 30 /workspace/scope/clk28 1 40 "$head" vb0_4012356_8_0 vb1_4012356_8_0 vb1_4012356_6_0 vb1_4012356_0_0 vb2_4012356_8_0 | awk -v head=$head '{print head,$0}' >> data
done
```

### Results

Within each of the four tests all five checksums
agreed. For 48 rounds they were `97d9da6290559f6e`
and `e87cb0c3e9604ea6` for the ordinary and last
products. For 40 rounds they were `fac44928d74eed9f`
and `1f3c1d8f6b11582b`. Group the measurements from
both runs by main frequency, using 1,200 MHz and above
as high. The individual columns are medians, so the
median of the overall maximum need not equal any one
median in the last column. Each maximum refers to the
slowest average group through steps 2 to 126.

| Head | Module | Clock | Samples | MHz | Main mean | Overall max | Max for main / mid / side / last four |
|---|---|---|---:|---:|---:|---:|---|
| 0 | vb0_4012356_8_0 | low | 77 | 1065 | 49764 | 49889 | 49822 / 49789 / 49854 / 49889 |
| 0 | vb0_4012356_8_0 | high | 11 | 1304 | 49773 | 49866 | 49840 / 49804 / 49824 / 49866 |
| 0 | vb1_4012356_0_0 | low | 74 | 1065 | 49681 | 49825 | 49744 / 49751 / 49776 / 49825 |
| 0 | vb1_4012356_0_0 | high | 14 | 1277 | 49747 | 49946 | 49920 / 49762 / 49813 / 49946 |
| 0 | vb1_4012356_6_0 | low | 74 | 1065 | 49684 | 49826 | 49781 / 49767 / 49780 / 49826 |
| 0 | vb1_4012356_6_0 | high | 14 | 1279 | 49751 | 49959 | 49951 / 49852 / 49861 / 49959 |
| 0 | vb1_4012356_8_0 | low | 78 | 1065 | 49682 | 49829 | 49757 / 49775 / 49781 / 49829 |
| 0 | vb1_4012356_8_0 | high | 10 | 1279 | 49743 | 49960 | 49933 / 49862 / 49855 / 49960 |
| 0 | vb2_4012356_8_0 | low | 76 | 1065 | 49660 | 50116 | 49701 / 49742 / 50059 / 50116 |
| 0 | vb2_4012356_8_0 | high | 12 | 1273 | 49764 | 50145 | 49968 / 50018 / 50090 / 50121 |
| 1 | vb0_4012356_8_0 | low | 76 | 1110 | 50869 | 50935 | 50914 / 50895 / 50902 / 50935 |
| 1 | vb0_4012356_8_0 | high | 12 | 1344 | 50884 | 50964 | 50944 / 50869 / 50924 / 50960 |
| 1 | vb1_4012356_0_0 | low | 75 | 1110 | 50893 | 50970 | 50964 / 50915 / 50965 / 50960 |
| 1 | vb1_4012356_0_0 | high | 13 | 1307 | 50871 | 50961 | 50941 / 50922 / 50961 / 50928 |
| 1 | vb1_4012356_6_0 | low | 74 | 1110 | 50900 | 50975 | 50974 / 50931 / 50961 / 50965 |
| 1 | vb1_4012356_6_0 | high | 14 | 1308 | 50876 | 51002 | 50973 / 50930 / 50964 / 50940 |
| 1 | vb1_4012356_8_0 | low | 75 | 1110 | 50896 | 50977 | 50973 / 50923 / 50966 / 50967 |
| 1 | vb1_4012356_8_0 | high | 13 | 1307 | 50878 | 51009 | 50976 / 50922 / 50958 / 50938 |
| 1 | vb2_4012356_8_0 | low | 77 | 1110 | 50847 | 50908 | 50886 / 50862 / 50876 / 50908 |
| 1 | vb2_4012356_8_0 | high | 11 | 1302 | 50870 | 50957 | 50929 / 50865 / 50877 / 50933 |


The maximum for the vb1 ordinary product at increment
16 rose from 49,829 cycles in the low group to 49,960
in the high group. This was 94 cycles above vb0 in
the high group. With projection the difference from
vb0 at high clock was 45 cycles. Neither difference
reached the 200 cycle target. The two-row kernel
did see higher effective frequencies immediately
after the pauses. In the 11 rounds right after
them the median time per graph was 4.961 ms versus
5.055 ms with vb1 increment 16, and 4.930 versus
5.052 ms with projection. In the next round both
orders reversed. In rounds two to seven of each set
the corresponding medians were 6.009 versus 6.002
and 5.888 versus 5.892 ms.

Inconclusive for the 400 W device. The intervals
have different lengths in the high-clock group and
these are instrumented kernels on a 310 W GPU.
Retain the four-row layout from the much longer
matched worker checks in [validation.md](validation.md).
No diagnostic code is retained.

