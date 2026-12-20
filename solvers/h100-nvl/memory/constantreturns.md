# One request per main block per step, 2026-12-20 UTC

## Design

The [earlier checkerboard split](lastread.md) required a
separate parity for the weight transfers because the first
two requests after an ordinary turn omitted W entirely.
The [four-cycle](routedinputsresult.md) and [active pair
exchange](activeslicesresult.md) each sent an activation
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
in place. This uses the [line refresh](linehandoff.md)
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
[incorrect output](frontier.md#rejected-the-one-sender-protocol-on-correctness).
These alternatives use all remote returns for the actual
payloads at every use of a slot. The old asymmetric two-row
protocol was not reused.

I adapted the [issue ordering model](issuedelay.md). It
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

```bash
python3 s53gen.py
python3 b53gen.py
bash fprobe.sh s5293 13
bash fprobe.sh b5445 13
bash fprobe.sh b5445 12
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror s53sim.cpp -o s53sim
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror b53sim.cpp -o b53sim
./s53sim 0 196 >s53sl0
./b53sim 0 196 >b53sl0
python3 b53stats.py
bash s53graph.sh s5293
bash b53graph.sh b5445
bash b53check.sh b5445
bash b53dense.sh b5445
bash b53desc.sh b5445
bash w35test.sh b5445
bash xsel41.sh b5445
bash b41wrap.sh b5445
```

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
