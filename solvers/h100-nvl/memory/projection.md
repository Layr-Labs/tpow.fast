# Returning the final stage of the projection

## Plan before changes, 2026-12-18

See [panels.md](panels.md) and [frontier.md](frontier.md) for
the previous cycle measurements on the 310 W NVL and the
earlier projection attempts. The full grid using four-row
clusters has room for about 1,200 cycles of improvement in
the final tile beyond the hidden product and its final 32
columns. The last 24 KiB of partials for each CTA are
contiguous in shared memory and at the destination. Three
warp groups currently reduce 8 KiB each. Each group waits
for the reduction to read its source and all three must
signal before the next odd stage can start. The next even
stage is already in flight.

Compare one reduction per CTA with the three, and compare
starting the even stage before scheduling the odd transfer.
Also postpone the local read waits and odd release until
after committing the first four or eight instructions on
the even stage. The first iteration has no previous read.
On the final iteration wait for global completion on every
issuing lane. Never use stage one until after all readers
return it. The target saving of 300 to 500 cycles would
give 0.6 to 1% in this layer. Leave pointwise quantization,
all projection math, accumulator width and the order of
the 512 outputs per unit unchanged. Compare the entire
25,952,256-byte array of partials on several fresh inputs
before timing. Use the same assignment and the same
13.4.92 compile command as the half-panel tests.

## Compiled kernels and lifetime checks

The reference is sx0. In uh0, uh1 and uh2, one lane of the
CTA issues 24 KiB. They first synchronize the CTA, the three
leading warps after local group barriers, or all the warps with
one warp waiting, respectively. uh3 and uh4 issue the next
odd transfer after committing four or eight multiplies of the
even stage. uh5, uh6 and uh7 defer the preceding read wait
and release to just before the even multiply or after four or
eight multiplies. uh8 and uh9 add this overlap to uh2 and uh1,
respectively. uh10 and uh11 split a group across two or four
issuing lanes. uh12 uses two lanes with a late release. uh13
uses the last warp for all 8 KiB and returns its completion
through a group barrier.

Each issuing lane waits for bulk completion at the end of
the loop. In the late versions the first iteration has no
pending read and the final one never reuses the odd slot.
All the intermediate iterations use the same seven-credit
protocol as sx0. The output address is 2,048 bytes per
warp, hence 8,192 per group or 24,576 per CTA. The start
of each subrange is offset by exactly the same number of
bytes in the shared slab and in the output.

All 14 compiled with no spills or extra waits reported by
ptxas. The 4 by 4 projection requires between 154 and
159 registers per thread. Repeat with one clock read per
128 threads per output, recorded in the unused destination
for the ordinary product, using clk13. The cycle tests
are sc0 for sx0 and ut with the same suffix as uh. As
in tailgroups.md, report cycles per iteration across steps
2 to 126, first averaging within a grid. Use the median of
the means and the median of the maximum across ten runs.

### Hardware and fresh control

H100 NVL at the provider default of 310 W, Xeon Platinum
8452Y, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. These and the other tests in
projection.md and six.md ran on the same board. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. The AMX assist was enabled.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 74 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q16ctl | orig | 2 | 1005.864 | 60.21 | 0.34 | 982.5 | 308.53 | 48 | 0x4 | 1.7412 | +0.000 | 0.000 |

The full worker started with the 512-unit reference check.
The following commands compare the final product including
the projection, without host scoring. Use CUDA events for
rates, the cycle counter for the separate scheduling test
and 200 ms telemetry. Pairs have reversed order and the
order is shuffled again before each new pair. Report
end-to-end rates only for the fresh control. The other
scores in this note are single-layer rates.

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=59718 timeout -k2 36 /workspace/scope/rd9 1 28 1 sx0_0124563_8_0 uh0_0124563_8_0 uh1_0124563_8_0 uh2_0124563_8_0 uh3_0124563_8_0 uh4_0124563_8_0 uh5_0124563_8_0 uh6_0124563_8_0 uh7_0124563_8_0 uh8_0124563_8_0 uh9_0124563_8_0 uh10_0124563_8_0 uh11_0124563_8_0 uh12_0124563_8_0 uh13_0124563_8_0
RAND=39465 timeout -k2 42 /workspace/scope/clk13 8 10 1 sc0_0124563_8_0 ut0_0124563_8_0 ut2_0124563_8_0 ut3_0124563_8_0 ut4_0124563_8_0 ut5_0124563_8_0 ut6_0124563_8_0 ut7_0124563_8_0 ut8_0124563_8_0 ut9_0124563_8_0 ut10_0124563_8_0 ut11_0124563_8_0 ut12_0124563_8_0
```

All 14 variants matched all 25,952,256 bytes on each of
28 fresh inputs. The clock-instrumented builds agreed on
`8ef4e38c0221ed1a`. The table shows median mean and
median maximum cycles per tile.

| Projection | Probe | Main | Middle | Side | Last four |
|---:|---|---:|---:|---:|---:|
| 1 | sc0_0124563_8_0 | 50867 / 50981 | 50888 / 50891 | 50903 / 50911 | 50955 / 50967 |
| 1 | ut0_0124563_8_0 | 51280 / 51379 | 51322 / 51325 | 51391 / 51396 | 51407 / 51409 |
| 1 | ut10_0124563_8_0 | 50883 / 50984 | 50910 / 50913 | 50955 / 50962 | 50969 / 50980 |
| 1 | ut11_0124563_8_0 | 50899 / 50991 | 50961 / 50965 | 50972 / 50984 | 50979 / 50987 |
| 1 | ut12_0124563_8_0 | 51323 / 51406 | 51391 / 51396 | 51348 / 51365 | 51319 / 51352 |
| 1 | ut2_0124563_8_0 | 51667 / 51694 | 51666 / 51670 | 51455 / 51483 | 51521 / 51524 |
| 1 | ut3_0124563_8_0 | 50908 / 51059 | 50918 / 50921 | 50924 / 50943 | 51051 / 51059 |
| 1 | ut4_0124563_8_0 | 51049 / 51068 | 51042 / 51046 | 51040 / 51043 | 51184 / 51187 |
| 1 | ut5_0124563_8_0 | 50883 / 50932 | 50888 / 50890 | 50899 / 50908 | 50886 / 50906 |
| 1 | ut6_0124563_8_0 | 50778 / 50831 | 50783 / 50790 | 50786 / 50791 | 50803 / 50819 |
| 1 | ut7_0124563_8_0 | 51373 / 51403 | 51340 / 51347 | 51268 / 51270 | 51330 / 51367 |
| 1 | ut8_0124563_8_0 | 51635 / 51652 | 51527 / 51530 | 50967 / 51014 | 51006 / 51018 |
| 1 | ut9_0124563_8_0 | 52150 / 52218 | 52168 / 52170 | 52161 / 52162 | 52228 / 52237 |

The single-copy versions took more cycles. The best
four-row average, ut6, saved 89 cycles against sc0,
short of the intended 300 to 500. Check the rates of
the versions with the counters removed.

`RAND=37731 timeout -k3 62 /workspace/scope/rd9 24 16 1 sx0_0124563_8_0 uh0_0124563_8_0 uh1_0124563_8_0 uh2_0124563_8_0 uh3_0124563_8_0 uh4_0124563_8_0 uh5_0124563_8_0 uh6_0124563_8_0 uh7_0124563_8_0 uh8_0124563_8_0 uh9_0124563_8_0 uh10_0124563_8_0 uh11_0124563_8_0 uh12_0124563_8_0 uh13_0124563_8_0`

214 sensor samples for the job, median 1065.0 MHz, median 308.165 W, maximum 57.0 °C, mask 0x4. Checksum `7376edc963bc5288`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1053.38 | 63.06 | 2.99 | +0.000 | 0.000 |
| 1 | uh0_0124563_8_0 | 1056.02 | 63.22 | 1.98 | +0.071 | 0.258 |
| 1 | uh1_0124563_8_0 | 1048.46 | 62.76 | 2.98 | -0.842 | 0.274 |
| 1 | uh2_0124563_8_0 | 1038.82 | 62.19 | 2.95 | -1.629 | 0.365 |
| 1 | uh3_0124563_8_0 | 1045.91 | 62.61 | 4.27 | -0.541 | 0.445 |
| 1 | uh4_0124563_8_0 | 1056.92 | 63.27 | 2.88 | -0.084 | 0.229 |
| 1 | uh5_0124563_8_0 | 1051.98 | 62.97 | 3.19 | -0.279 | 0.334 |
| 1 | uh6_0124563_8_0 | 1049.38 | 62.82 | 3.03 | -0.318 | 0.445 |
| 1 | uh7_0124563_8_0 | 1056.23 | 63.23 | 2.24 | -0.178 | 0.270 |
| 1 | uh8_0124563_8_0 | 1047.82 | 62.72 | 3.05 | -0.861 | 0.285 |
| 1 | uh9_0124563_8_0 | 1044.54 | 62.53 | 4.75 | -0.800 | 0.392 |
| 1 | uh10_0124563_8_0 | 1055.56 | 63.19 | 3.26 | +0.039 | 0.289 |
| 1 | uh11_0124563_8_0 | 1054.17 | 63.11 | 2.99 | -0.131 | 0.319 |
| 1 | uh12_0124563_8_0 | 1061.65 | 63.55 | 2.74 | +0.220 | 0.263 |
| 1 | uh13_0124563_8_0 | 1057.55 | 63.31 | 4.09 | +0.226 | 0.361 |


`RAND=10858 timeout -k3 47 /workspace/scope/rd9 32 26 1 sx0_0124563_8_0 uh6_0124563_8_0 uh10_0124563_8_0 uh12_0124563_8_0 uh13_0124563_8_0`

150 sensor samples for the job, median 1035.0 MHz, median 308.53 W, maximum 59.0 °C, mask 0x4. Checksum `d11c6e1a7fdd2590`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1043.92 | 62.49 | 7.19 | +0.000 | 0.000 |
| 1 | uh6_0124563_8_0 | 1040.47 | 62.28 | 4.74 | -0.096 | 0.324 |
| 1 | uh10_0124563_8_0 | 1038.84 | 62.19 | 4.43 | -0.433 | 0.173 |
| 1 | uh12_0124563_8_0 | 1045.68 | 62.60 | 6.26 | +0.424 | 0.513 |
| 1 | uh13_0124563_8_0 | 1047.58 | 62.71 | 3.71 | +0.464 | 0.341 |


`RAND=105954 timeout -k3 42 /workspace/scope/rd9 52 34 1 sx0_0124563_8_0 uh13_0124563_8_0`

124 sensor samples for the job, median 1050.0 MHz, median 308.38 W, maximum 59.0 °C, mask 0x4. Checksum `f7e7a306e4c1a337`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1058.57 | 63.37 | 8.74 | +0.000 | 0.000 |
| 1 | uh13_0124563_8_0 | 1057.83 | 63.32 | 5.10 | -0.599 | 0.427 |


uh13 was the fastest in each of the first two
comparisons. The paired advantage of 0.226% and
0.464% reversed to a loss of 0.599% in isolation.
The smaller cycle count for ut6 also did not lead
to higher rates in uh6. Revert all the changes.
Keep the three independent 8 KiB transfers, each
posted by the first warp in its group.

