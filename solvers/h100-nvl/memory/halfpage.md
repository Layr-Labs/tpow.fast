# Preparing half the first activation during its consumer

The alternating-sender worker f135229d measured 1,261.065
TOPS, with all conformance outputs and 7,182 audits passing.
This is the direct parent. I looked at both the ranking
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

## Development checks

A CPU-only workstation with GCC 13.3 built the sm_90a code
using CUTLASS 3.9.2, CUDA 12.8.93 and CUDA 13.4.92. No
device, driver, GPU profile, speed, peak ratio, clock,
temperature, power, spread or CPU measurement is available
here. The two compilers each retained all 34 original
kernel bodies byte for byte. The new main, middle and side
entries used 168, 162 and 161 registers. No entry used
local stack or spilled. CUDA 12.8 emitted six C7519 notices
as for the parent. They are absent in the 13.4 log. The
main specialization has 20 static integer matrix instructions
in the disassembly, with 16 in each additional specialization.
Both builds retain two strong GPU atomic additions, the GPU
fences and cache invalidation operations in the main kernel.
The staged build matched all 37 entries of the research
build on CUDA 12.8.

The producer and dense layout are in half_input.cuh and
half_kernel.cuh. The host checks cooperative launch support
and active cluster capacity. The path requires seven
16-block clusters. It is also conditional on successful
capture of the full bundle graphs. The original code handles
the first bundle, tails, smaller grids and fallback. The
logical cluster order uses the parent's activation selector.
Every layer still operates on each row at full width. There
are no startup delays or changes to the protocol.

## Validation

The detailed checks are in memory/halfinput.md. The initial
descriptor array caused 52 bytes each of spill stores and
loads. Two compact descriptor bases eliminated them. The
layout check enumerated all 35 cluster orders, covering
591,360 tile positions. The producer test compared 207,618,048
16-byte output vectors across all eight pages with their
unbuffered locations. It matched 184,320 descriptor pairs.
A progress model checked both directions of the handoff,
including the case where the first warp posts the next
request before releasing the current one. The stream check
exercised 2,433,024 schedules across all allowed bundle sizes,
including the two graph slots, fallbacks and tails.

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

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
