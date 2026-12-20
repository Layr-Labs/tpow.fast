# Loading W0 through a linear pointer during the first hidden product

Submission 3e365ef1 created the half-page path in this
experiment. The process exited before READY. There was no
score or audit and the report gives no failing operation.
For that version I confirmed the 204 files and archive
against the commit and the official report against its
provenance. I also compared its initialization with the
last working solver using the compiled CUDA host code
linked to a CPU test. The first 846 launch records agreed.
The new graph entries would only execute after startup.
The launch shapes matched the intended plan, including
the pointer alignments and fallbacks in the CPU checks.

## Changes since that run

1. Pass a pointer to the 4,096 by 64 array of packed W0
   rows that the existing input kernel views through a
   tensor map. The cooperative kernel now reads that
   pointer directly. Each of the four blocks stages eight
   panels with 16-byte asynchronous copies. The thread
   groups commit three batches of up to eight, wait for
   completion, synchronize and fence the asynchronous
   proxy before the cluster barrier. The barrier for the
   former map load and its wait are gone. The empty
   barriers start immediately after the four arrival
   barriers. The bias and input slots stay in place.
2. Keep the existing graph instantiation and fallback.
   Leave the cooperative graph upload to first execution.
   All model graphs and the ordinary bundle graphs retain
   explicit upload. This follows the earlier diagnostic
   comparison in [frontier.md](frontier.md). That was
   an instrumented build and the same cause is unproven.

The matrix source check used a unique integer label per
byte, across the two complementary sets of 256 columns
in a pair. It verified all 32,768 vector copies, counting
both producer pairs. A second traversal by output row
and reduction coordinate reconstructed all 524,288 bytes
after the SW64 mapping. All six changes to the addresses
and loop extent were detected. After adding a variable
called panel in setup, I scoped the reader test's source
extraction to read_bands. The host test also ignores the
CUDA-only unroll hint. Both changes apply to the tests.

The separate host launch test of this revision checked
both graph handles. The nominal configuration uploads just
the two model graphs explicitly. Tests with insufficient
cluster capacity or no cooperative support returned to
the parent. The host checks do not prove GPU progress.

## Motivation and complete partition

The alternating-sender worker f135229d measured 1,261.065
TOPS, with all conformance outputs and 7,182 audits passing.
This is the timing reference. I looked at both the ranking
and the sustained rate. Its first warm-up had a faster
time than any of the five measured trials. I want to
reduce the energy spent on moving activations during
the measured part of the call. This version addresses
one of the four inter-product activation pages. The
first transfer is particularly interesting because it
has a 64-term producer and a 4,096-term consumer. The
comparison to 98d1375c, in which the consumer and the
producer both had long reductions, motivates keeping
all of the later dense products in their own grids.

The new input path changes only the first
two products of a full bundle after the first. Its aim is
to save time writing and rereading half the embedded bytes
from HBM under the board power limit. The earlier buffered
opening in 309ce9e3 assigned eight blocks to producing rows.
Here the workers operate on four tile rows per step. Four
producers leave 128 dense blocks, exactly 132 visits each.
Interleaving the two products costs extra visits for the
first hidden layer, synchronization and seven additional
prefix launches per bundle. The effect on the board is open.
The 3,145,728 bytes per band are a layout fact. No reduction
in HBM traffic has been measured locally.

## Work partition

Each of the eight 202,752-row pages has a prepared
101,376-row prefix and two rotating bands of 768 rows. The
counters use the last 4 KiB. No additional device memory is
allocated. The prefix uses the established four-stage input
kernel with an adjusted source base for each page. The
other half is generated in two pairs of blocks. Each pair
makes a 384-row strip per turn in three steps of 128 rows.
The two blocks cache complementary halves of W0, exchange their
32-byte inputs at the original offsets, and publish one
completion per product warpgroup after the third step.

The first four logical clusters consume the rotating bands.
Two more consume prefix columns 0 through 7. Twelve readers
and four producers share the final cluster. Three readers
per column partition 64 KiB of weights into 21,760, 21,760
and 22,016 bytes. These twelve blocks handle columns 8
through 11 of prefix tile rows 0 through 2. The eight middle
blocks take columns 12 and 13. The side group handles 14
and 15, with four blocks left for tile row 3, columns 8
through 11. All indices restart each turn. The two
independent launches only read the prepared prefix. No
cooperative member waits for either launch.

Publication uses eight GPU-scope additions with acquire
and release semantics. Each rotating reader acquires all
eight and fences the asynchronous proxy before issuing the
first transfer. Each block in turn returns a credit after
its last shared-memory arrival. It has finished reading
global input even if other groups are still operating on
the shared copies. Before reusing a band each writer waits
for all 64 credits and synchronizes its 128 threads.
The next first transfer can be issued before the previous
final transfer retires. One band would allow a waiting
cycle. Every counter has one generation per page and is
cleared at launch. The two other slot protocols stay
local to a cluster.

## Device code

In twelve isolated CUDA 13.4.92 builds, I varied direct
vector loads versus asynchronous copies, three unrolling
factors, and the block synchronization before the final
fence. All twelve used 168 registers, with no spills.
I kept the asynchronous version with one group per loop
iteration and the additional block synchronization.
Three new specializations in both CUDA 12.8.93 and 13.4.92
used 168, 162 and 161 registers. The parameter region
reported in constant bank zero went from 776 to 608 bytes.
The 34 inherited kernel bodies remained byte-identical.
Both host tests passed eight units and the repeated CUDA
12.8 build in staging matched all 37 entries. The
12.8 compiler recorded six C7519 notices, as in the
parent. There were none under 13.4.92.

The layout, row transforms and hidden arithmetic are
unchanged relative to the half-page study. I repeated
the coverage, stream, descriptor and arithmetic checks.
See memory/directrows.md and memory/halfinput.md for the
test counts and control cases. Only the priming of input
weights in the new kernel and upload timing change here.

## Credits and unchanged work

The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. In this worker each full four-row, four-column block
still sends 12 KiB of X.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The retained selector adapts the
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
The rotating opening revisits 309ce9e3. The cooperative
launch and the reader loop also draw from 98d1375c.
The alternating pairs introduced in f135229d following
b3b59f7d stay in the later grids. The partial grid work
from 6afb50d7 and the setup in 78c996c2 are retained.

## Reproducing the checks

The independent CPU arithmetic replay matched the
512 public outputs, eight smaller cases, six prefixes
and three Rust comparisons. This does not execute the
GPU protocol. Both repository host tests passed eight
cases. The official workload is needed to assess
correctness under concurrency and performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

The local build host has no GPU or driver, so there is no
local timing, spread, clock, power or utilization result.
All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
