# One request per main block per step, 2026-12-20 UTC

## Design

The earlier checkerboard split required a
separate parity for the weight transfers because the first
two requests after an ordinary turn omitted W entirely.
The four-cycle and active pair
exchange each sent an activation
slice to a row other than the one the sender used.
Both were below the 1261.065 TOPS alternating pair result.
Try preserving short, constant return paths without
cross-row activation delivery or a conditional weight phase.

Only the full 4 by 4 main products use this protocol.
Give rank r in column c role r xor c, where both indices are
between zero and three. Role zero supplies the low weight
half to its column. Role two supplies the high half.
The remaining roles supply the first and second activation
halves to their rows. Each rank is its own reader and
has three remote readers on every step.

With an ordinary weight load each of the two publications
is 32 KiB. When retaining W, each publication refreshes
the first 128 real bytes of that same half. Hence there
is a direct data dependency from each sender to each
destination, even if the remaining 32,640 bytes stay
in place. This uses the line refresh
principle. Shared storage still has the sequence X0,
W0, W1, X1. The activation transfer is 24 KiB per
publisher per step.

In a full ordinary grid the activation and weight requests
total 229,376. They carry 2,818,572,288 activation bytes
and 3,293,825,024 weight bytes. The latter includes
1,820,672 bytes of refreshes. The 112 first bias copies
remain private. The return counts are 688,128 for each
ordinary product and 687,792 for the projection. Every
sender uses a constant count of three. Local retirement
is protected by the same 96-thread gate. There is still
one producer warp in group zero. On the final ordinary
stage all credits can be returned. The projection still
drains the last partial reductions without another return.

## Splits considered

I also checked a 64 KiB single weight publication per column
with the same constant return count. Three readers in every
row publish 24, 12 and 12 KiB of input. Its one weight
sender has 896.25 KiB of work on a subsequent visit, versus
192 KiB at two other positions. In the equal split the
weight positions have 448.25 KiB and the activation positions
384 KiB. An older two-row implementation had an intermittent
incorrect output.
These alternatives use all remote returns for the actual
payloads at every use of a slot. The old asymmetric two-row
protocol was not reused.

I adapted the issue ordering model. It
represents one cluster with sixteen streams of block events,
two reusable slots, three warpgroups per block and a finite
issue queue per block. Each dense operation reserves
128 cycles in the model. I varied base transfer latency,
queue depth, control and return costs and jitter over
196 settings. Each was exercised on each product type and
six hypothetical sender byte rates. There are 2,352
comparisons per change. I added a serialization term of
request bytes divided by the rate, and varied the assumed
saving in issue preparation between zero and 32 cycles.
The rate is a sensitivity parameter. It does not measure
the hardware. The comparisons omit board power and clocks.

With 16 cycles of assumed savings, distributing the
weight across two publishers beat a single large request in 2,346 of 2,352
cases. At 32 bytes per cycle the single weight option
had a median 2.520 percent loss versus the control.
The corresponding split had a median 0.101 percent gain.
At 128 bytes per cycle the corresponding changes were a
0.028 percent loss and 0.031 percent gain. The one-sender
test was dropped before ranking. The two-sender test
needs the device to determine whether the instructions
saved or the extra refresh traffic matter at sustained
power.

## Development checks

See constantreturns.md for development commands.

The scratch compiler comparison used 64 cases per family.
On CUDA 13.4.92, representative single-publisher loops
had 386 and 455 static instructions. The two-publisher
candidate has 392 and 461, versus 465 and 528 in f135229d.
Both have four bulk instructions in the unrolled loop,
versus eight. The final candidate needs 159 registers in
the ordinary kernel and 156 in projection. On 12.8.93
the counts are 408 and 482 instructions. Six full and
short four-row bodies differ in each build. The other
28 bodies were unchanged. Both full builds fit without
stack or spill. I found six familiar C7519 notices on
the older toolchain and none on the new one. All 1,536
quantizing IMAD instructions on each compiler passed the
register parity test.

The ordinary and projection dependency graphs check
5,046,272 and 5,246,976 events respectively, each with
687,456 remote waits and 916,608 previous-use checks.
Removing the weight refresh in the two-publisher model
broke 4,064 orderings per tested cluster. The tests also
caught two dependency cycles, missing prior returns and
a missing final activation delivery. The address and
count checks, including 25 injected errors, cover
8,960 layouts and 64,438,272 transfer steps. A separate
test covers 368,640 descriptors and 98,304 masks.

The byte replay assembled 24,449,589,248 delivered
activation and weight bytes across the seven main
clusters. It accumulated 45,097,156,608 signed products,
checked the sums against an independent layout and
matched all 11,010,048 sampled quantized bytes. It
rejected nine intentional corruptions. I used the CPU
development machine with no GPU driver. No local speed,
clock, temperature, power, peak fraction, spread or CPU
usage result is available.

## Prior work and unchanged behavior

This version uses the activation and weight delivery pattern from ca4edc28. The refresh is from df9fcf38. Separate parity in ca4edc28 and the load-balanced r4270 (4fd7dbff) are replaced with a single return sequence. The two more recent experiments, c77d3a7c and 24da69d7, led me to keep X within its own row for this measurement. The starting worker is f135229d. The fixed publication paths in c6783d7c by AbdelStark were another motivation.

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

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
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
