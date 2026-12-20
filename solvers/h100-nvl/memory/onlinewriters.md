# Independent 64-row writers in the opening pair

## Reason for revisiting four input blocks

[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755)
was promoted at 1285.687 TOPS. I read its implementation
and comparison notes. Its four input blocks replace
the supplemental work on the opening pair for later
full bundles. It makes both horizontal halves of each
192-row region available in the existing side grid.
It also discusses the risks of retained weight panels.
I revisited those ordering edges in retainedorder.md.
Its comparison with our 1259.515 TOPS d82e7c4b made
the existing launch, the absence of a prefetched prefix
and the finer publication unit worth testing together.

I started again from the twelve source files of our
[1274.045 TOPS da6f8092](https://github.com/Layr-Labs/tpow.fast/actions/runs/50669818495).
Only embed_panel_v4.cuh, layer_flow.cuh and tpow_solver.cu
change. I retain the fixed issuers and refresh edges
from 8c9ed119, input release from 69e0378f, ordinary
starting registers from 66d5e713 and writer waits from
ce010fd7. The input implementation keeps our existing
two independent consumer groups, four shared stages,
remote byte completions, signed tensor operations and
separate 128-column halves. The projection paths and
initial paired exchange are unchanged. The projection
reset experiment 8174b982 lost speed.

## Delivery plan

The first full bundle already prepares input while the
model is being packed. Keep it and the original partial
and replay paths. On later full bundles use seven
four-by-four clusters, a four-by-two cluster and six
two-block clusters, with four of the last twelve blocks
producing the first activation. There are 64 L1 and
64 L2 blocks. Each makes 2112 visits for 135168 tiles
per product. The output of L2 is contiguous in the
second bank and compatible with the original L3
addressing. Relative to the prefilled path we spend
more time in each fixed block and eliminate the
standalone embedding launch and long reuse distance
of its 6,643,777,536 bytes.

Each input block pair takes three steps on 384 adjacent
rows per visit. There are two pairs. The step index
selects a 128-row tile and each of the two computing
warpgroups writes 64 rows. The middle step straddles the
boundary between two 192-row regions. In that step the
first group finishes the previous region while the
second starts the next. The idea is to let the first
group publish without waiting for reuse permission on
the next region. The extra traffic is two more release
increments per region relative to the promoted design.

The first group opens on steps zero and two, and
finishes on steps one and two. The second group opens
on steps zero and one and finishes on zero and two.
These numbers are modulo three. On first touching
a region each group waits for the 16 returns from
the previous occupant if there was one. Each group
publishes once after its final store and local barrier.
Four releases cover all rows and columns. Both groups
also release the shared input slot to both producers
as before. Each L1 issuer acquires the four releases,
fences for the asynchronous proxy and issues its
copies. Thread 128 returns a credit after the last
incoming transfer has completed. The next activation
acquire is at step 14 of the current hidden tile. The
output reuse wait for the other ring is at step 13.

## Failure and replay

S.page is independent of the existing L1 to L2 ring.
The input occupies eight 192-row slots. Slots 16 through
23 provide separate writer space, and 32 through 39
provide separate initialized reader space. Timeouts use
the same bounded polling and abort flag as the other
pair. A failed input writer redirects its subsequent
writes and stops publishing. Each consumer group has
its own state word in the padding following the input
barriers. A failed L1 issuer uses the separate read
range. No retry can overwrite the output before the
host observes the status. The host can regenerate the
whole input from the descriptor still owned by that
slot and issue a serial replay before emission. This
avoids depending on simultaneous launch for correctness.

## Validation

The first compiler attempt at this schedule spilled
eight bytes on the side path. All eight L2 side ranks
are stationary. Clearing the sweep bit after the
warp shuffle expresses that fact to the compiler. I
checked the bit for all eight stations. The revised
code had no spills in either build. Both produced
44 kernels. All 41 kernels common with da6f8092
remained identical in each respective toolkit.
CUDA 13.4 used 157 registers on the live main kernel,
158 on the middle and 168 on the side. I checked the
source register parity of 640 quantizing operations
in the three new kernel bodies on each compiler.

A test extracted the input mapping, permission tests
and output expressions and checked 3,244,032 input
chunks and 415,236,096 vector writes per full bundle.
It tested both normal and drain addresses and caught
seven mutations. The new dependency graph had
104,020,224 vertices and 179,137,276 edges with no
cycle or count error. A separate model covered 226
input schedules including 215 with retries, with
63,005,184 events and six negative controls. The
existing exchange tests covered 1080 schedules and
1048 retries.

In a first test of the arithmetic replay, a deliberately
misplaced input write escaped detection because the
test had already filled the input at its original
position. I removed that test prefill and initialized
the short buffer separately. The revised test compares
17472 tiles with 54,962,159,616 signed products,
13,418,496 quantized bytes, 104,595,456 projection
products and 25536 output sums. All sixteen negative
controls were detected. Compiled host dispatch tests
with simulated CUDA operations exercised 23 scenarios
and eight negative controls on each toolkit. Those
tests cover graph and direct launches, permissions,
input and output arguments, event dependencies, retry
and allocation failures. Only a GPU run can measure
the dynamic schedule.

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
Staging reproduced all 44 kernel bodies with 12.8.93.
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
