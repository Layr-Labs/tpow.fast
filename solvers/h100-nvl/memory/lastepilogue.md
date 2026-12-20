# Completing half of the ordinary output before the last wait

## Objective

Reduce the interval between consecutive 192 by 256
output tiles. The four-row base 3f595331 on our
account scored 1257.295 TOPS under the H100 NVL
contract. It reached 1393.52 MHz on the reported
samples, higher than in several faster entries.
The median of the five products of measured time
and sampled mean clock reached 10,041.2 million
cycles, versus 9,932.7 for 24873f7c and 9,968.7
for 8ce8442d. These are whole-request estimates on
different inputs. They motivated a test of the
remaining serial work after the K loop. The other
comparisons, provenance checks, limitations and
timings are in compactbandsresult.md.

In an older 310 W trace recorded in frontier.md
a product took 49,750 cycles per output tile versus
the 49,152 arithmetic floor. Allowing for the
different board and schedule, that suggests that
even hiding a substantial fraction of the output
work would only yield a modest total improvement.
The full-layer tests in panels.md gave no reason
to adopt narrower instructions throughout. Prior early
conversions in the pg41 through pg43 tests used
a dedicated producer and a deferred return schedule.
Those controls were already slower. This version
changes the final K256 stage of two warpgroups in
the ordinary full four-row products. All other
kernels match the preceding worker.

## Ordering and arithmetic

On visits 0 through 14 keep one 256-column product
per K32. In groups zero and one the preceding
group has fully retired before the warpgroup
fence on step 15. Issue a batch of eight 128-column
by K32 operations on the first half of the columns.
Then issue a second batch on the remaining columns.
The input descriptors are identical. In the 32-byte
planes of the weight operand the second group of
128 channels begins 4096 bytes later. Register
positions 0 to 63 and 64 to 127 receive the same
integer sums as on a full-width instruction. All
previous terms and the initial positive offset
are retained. The bound of 4096 times 16384 plus
the offset is below the positive signed limit.

A wait for at most one batch leaves the first 128
columns ready for conversion. Perform each exact
integer multiply-add with its corresponding packed
bias. Store the usual 16-byte vectors into their
original activation planes and reset the retired
registers. A warp rendezvous separates those stores
from the wait for zero batches. This is how I keep
the first 64 conversions early in both compiled
versions. No second-half registers are used until
the corresponding batch has retired. The mbarrier
for reusing shared storage receives its normal
vote only after the final drain.

Group two still has step 14 in flight at the
start of the final stage. Keep the 256-column
width here. Commit the last eight multiplies,
arrive at the existing stagger gate, wait until
step 14 retires, and vote on the even slot before
draining step 15. The corresponding credit on the
odd slot is in each branch for 4 by 4 and after
the join for 4 by 2. This gives one vote in both
layouts. The different source placement avoids
compiler serialization. The untouched projection
still borrows the final 8 KiB of the high activation
slab and uses the first 24 KiB for the reduction.

## Evidence

Among 153 isolated 4 by 4 builds, 35 compiled
without spills or C75xx diagnostics with CUDA
13.4.92. n2535 passed the smaller build but
serialized and spilled in projection. n2584
serialized a different shape with each compiler.
n2588 was clean on both. n2635 simplifies the
special step and isolates the location of the
final credit. The generated instructions contain
all four early stores and all 64 IMADs between
the two waits. In the complete 31-kernel builds,
the remaining 29 instruction bodies match 3f595331
under both CUDA versions. See earlycolumns.md for
the screen, checks and compiler details.

The isolated host test uses the same descriptor,
commit, release and epilogue expressions. The
simulated register batches become visible on
their respective waits. The test matched 3,145,728
output bytes after 805,306,368 separately checked
terms and caught six faults. The new dependency
graph detects all six deliberate cycles. I corrected
the graph model's earlier pitch for the W5 location
and replayed the previous design with the correct
pitch. The source and transfer replay already used
the correct location. The placement and transfer
tests inspected 64,438,272 stage requests with
15 caught faults. The extracted stream schedule
passed 811,008 cases with ten caught errors.

## Credits and unchanged work

The four-row results from ce089314 and f70e021d
motivated the tests above. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
public comparisons above, cdd72e2a, 7893d8de and f88881c6.
The fixed order of whole clusters follows the prior
measurements in panels.md and placement.md. The gate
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
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 31 kernel bodies with 12.8.93.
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
