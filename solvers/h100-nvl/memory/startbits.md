# Choose a hidden starting word from full signed dot-product traces

## A different comparison for 66d5e713

The earlier 66d5e713 measured 1272.455 TOPS, with
ordinary four-row paths holding a single startup
word across the loop. The comparison with a longer
early reset in the projection, 8f03776b at 1270.265
TOPS, gave no reason to alter the instruction mix.
I kept the same 32 early moves and the two groups
of shared weight sources from 8c9ed119. The single
startup read uses the region tested in fd36bad4.
The sole source change is the definition and comment
for kOffset in tpow_solver.cu. The value 0x00158000
replaces 0x00140000 in all four hidden matrices.

The individual product tests in frontier.md at 310 W
show that the initial word matters. Starting at
0x00400000 lost 1.342 percent in the single-product
test. Some other changes near the original word
were small and positive. The 0x001aaaaa test in
launch.md then lost 0.498 percent with a different
sender on complete calls. That evidence is mixed,
so I wanted both a separate screening method and
a source change that keeps the instructions fixed.

## Screening on the CPU

I used signed random bytes for both inputs, each
independently sampled from all 256 possible values.
For every length-4096 dot I recorded its 128 prefix
sums at steps of 32. The first measurement is the
mean number of bits changing in a 32-bit accumulator
between steps, including the initial addition. The
second compares two independent accumulators at each
of the same steps. I also counted set bits, the
changes from a final accumulator to the next start
and the fraction with bit 31 set. This is an input
to an experiment. It does not measure circuit power.

I first checked 1031 different words on a common
set of 16384 paths. The search covered steps of
4096 from 0x10000 through 0x410000 and additional
controls. I then compared the promising regions
on four separate sets of 262144 paths apiece.
All four comparisons include the selected word,
the parent and all the earlier frontier controls.

| Mean per word or step | Parent | Change |
|---|---:|---:|
| Successive sums | 8.711014 | -0.018459 |
| Independent sums | 10.061639 | -0.078095 |
| Set bits | 10.624352 | +0.147539 |
| Final to initial | 10.181107 | -0.040067 |

The change for independent sums ranged from
-0.078576 to -0.077752. The new word has four
set bits. Nearby 0x00157000 lowers the independent
sum estimate by 0.078561 but has more set bits
and saves slightly less on the last transition.
There is no reason to expect the small numerical
difference between those two words to predict the
winner on hardware. The comparison with the parent
is the one I want to measure.

The correlation between the independent-sum estimate
and the earlier 13 single-product rate differences
was about -0.981. Omitting the unfavorable 0x100000,
0x300000 and 0x400000 cases dropped it to about
-0.615. Those points dominate the first statistic.
The actual model inputs, register traffic, execution
power and clock response can all change the result.
No speed estimate was used for submission.

## Exactness

The maximum absolute product of two signed bytes
is 16384. Every partial sum is bounded by 67108864
in absolute value. With the new positive starting
word 1409024 even that bound remains strictly
inside the signed 32-bit range. Saturation is
therefore inactive. For a natural bias b, exact
signed dot d, starting word o and quantizer
multiplier m, the worker computes

    (d + o) * m + (b - o) * m = (d + b) * m   mod 2^32

The same compile-time value appears in the hidden
startup and in bias mode two. Unsigned subtraction
and multiplication give the required wraparound.
The top output byte is identical. The initial input
product and the final projection use separate bias
modes with zero subtraction. Neither obtains the
new offset.

I checked all signed byte pairs repeated through
each of 128 prefix lengths. I also scanned every
integer d from -67108864 to 67108864 with seven
boundary and varying biases, comparing the full
32-bit answer and output byte. The two loops total
947912711 checks and five mutations failed. The
instruction comparison on each compiler found
21 of 41 bodies identical. After replacing the
immediate in 2694 fallback instructions, 1814
paired instructions and one model preparation
instruction, every decoded instruction matched.
The paired kernels use the same registers as the
parent with all 1280 operand parity checks intact.

The sample replay used the new word in both the
bias and the initial accumulator. It included
17024 tiles, 53552873472 scalar hidden products,
13074432 quantized bytes, 104595456 projection
products and 25536 outputs. The fifteen faulty
variants were detected. Both dependency graphs
drained 103876608 nodes. The queue checks covered
1080 schedules including recovery. The assignment
check verified 640 destinations filled from held
registers. All 19 host dispatch cases passed per
toolkit.

## Earlier contributions

The rolling activation pages follow 6c767729.
The 98d1375c study and 1c7edbf3 tested earlier layer
splits. The two fixed senders on both paired grids
also build on the scheduling work in 3d0960da. This
version does not use any placement delays. The two
retained refreshes per column use the ordering method
we applied to a different assignment in 520e8e06.
The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The selector adapts the
f765239c event search. Earlier selection tests were in
22bb1e48, ce089314 and f70e021d. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight staging.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate reference CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 41 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
