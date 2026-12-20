# Register panels for the four-row projection

## What changed

I started from f135229d at 1261.065 TOPS. The last
hidden product and the 32-output projection share a
kernel. Its two full four-row variants have a fixed
output column per block for all 128 visits. They need
one W5 tile of 8192 bytes at every visit. The parent
prefetches it into L1, then copies the same data
from global addresses into shared memory on each turn.
The experiments here move the global loads outside
the visit loop. Only the two projection kernels change
in the device comparison, with the other 32 functions
matching the parent.

An earlier two-row worker on this account used
sixteen 32-bit registers per thread of the last group
for holding W5. That required all 168 registers per
thread in the main kernel. Here I use groups one and
two to hold 4096 bytes each and keep the first group
free of W5 data. Each producing thread loads exactly
two 128-bit vectors at entry. The 120 full stationary
blocks request 124846080 fewer bytes per grid before
caches. There are still 8192 bytes of shared writes
per block per visit. If the previous loads hit in
L1 almost all the time, the reduction in downstream
traffic can be small. The hypothesis is 0.1 to 0.45
percent on the worker from cheaper staging, with the
risk of extra synchronization or register pressure.

## Where the vectors go

The column is the low four bits of the fixed block
index after dropping its two row bits. The index is
the logical one after the existing cluster assignment.
It is also fixed in the portable four-row launch.
Short and side work keep the old protocol.

Use the current packed W5 tile. It consists of two
128-byte swizzled planes of 32 rows by 128 signed
bytes. One plane supplies four of the eight 32-term
instructions. Lane l in each group of 128 loads a
vector at l times 16 and a second 2048 bytes later
within its own plane. The register array is local
to the block execution. The dense computation keeps the same operands,
term ordering and outputs on every invocation.

The final step of the main reduction uses the high
X half first. Its four instructions commit as a
separate group from the four consuming the low
half. Each participating warpgroup waits to depth
one and synchronizes its 128 threads. Its high X
segment is no longer live. Other groups can still
be using their own inputs, so use only the first
4096 bytes of each writer's private 8192-byte
segment. Group one publishes the first plane and
group two the second. Every writer issues a proxy
fence and makes one arrival. The barrier expects
256 arrivals. The three consumers finish their
independent quantization and wait for this phase
before reading either panel. All 32 projection
outputs are computed as before.

The first B descriptor selects the beginning of
the high segment of group one. The second plane
now starts 512 sixteen-byte units later. The four
positions within a plane are unchanged. The side
and short paths retain the original one-arrival
barrier and the spacing of 256 units between planes.
None of the changes touches the reduction warps,
the unsigned accumulation destinations, the final
drain or the slot returns. The next odd-slot refill
depends on all three current readers.

## Evidence before ranking

I compiled 78 isolated four-row main projections.
The first 30 varied a two-panel split and a
three-way split, the latter using 1 KiB tiles of
32-byte swizzled data. I tested different wait
points, arrival counts and producer pairs. A second
set of 48 compared the original panels with
alternate placement of the initial loads and
participation of the writer threads. The compiler
screen rejected 12 builds for spills or diagnostics.
I checked 12 finalists against both compilers on
the main projection and against CUDA 13 on the
middle projection as well.

The final build with CUDA 13.4.92 uses 166 and 162
registers. Repeated instruction counts are 505 and
510 against 528 and 519 in the parent. There are
32 wide integer tensor instructions and eight
register-input projection instructions in each
compiled body. Both compilers have two global
vector loads before the loop and the corresponding
two shared vector stores, with no repeated bulk of
four per-thread copies. CUDA 12.8.93 retains C7519
diagnostics found on the parent. CUDA 13 has none.

The host replay compared the actual packer, loads,
stores and descriptor expressions to an independent
byte reference across 128 indices, all visits and 29
shared base positions. Three byte-label cases and
17 random permutations gave 1187840 descriptors
and 1216348160 checked bytes. All nine corrupted
cases were detected. The 5347328-vertex projection
graph checked all 28672 producer retirements and
86016 observations, including the later reuse of
the high segments. Missing release and retirement
edges failed the controls. Both graph tests were
supplemented with the schedule replay, selector
tests and 811008 host schedules. Full details are
in twopanels.md.

## Credits and unchanged work

The previous single-writer run was 78c996c2. The
two-writer experiment in registertile.md used a
different pair with leader arrivals in a two-row
grid. The three recent i-habib runs 05680496,
94addd19 and eb65a81a provide timing comparisons for
other ways of loading W5. They are discussed in
twopanels.md. The present code retains the step 15
stagger and uses none of the new bulk-copy code.
This is a derivative of f135229d on this account.
I retained the alternating weight pair requests and
the real-activation placement test. The reduced
returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. In a full main cluster each rank sends 12 KiB of X.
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
