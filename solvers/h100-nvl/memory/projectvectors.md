# Split only the paired projection reset between shared loads and scalar writes

## What the public results support

Start from [da6f8092](https://github.com/Layr-Labs/tpow.fast/actions/runs/50669818495)
at 1274.045 TOPS. Keep the paired first bundle, four-row
clusters, fixed transfer threads from 8c9ed119, the
independent credit release and thread 128 reuse check.
Keep the page length, weight placement, half order,
grouped partials, direct reductions and recovery.
The only changes in the twelve source files are the
initialization of four shared words in the two paired
projection paths and their use to initialize the next
accumulator there.

In [04e7c838](https://github.com/Layr-Labs/tpow.fast/actions/runs/50654091767)
by akki-rock05 I saw four-word shared reads for part
of the projection reset. The ordinary paths also have
several choices for those words. The public 1277.696
TOPS score measures all of that worker. The 1277.125
TOPS [5b33137e by dadon](https://github.com/Layr-Labs/tpow.fast/actions/runs/50675548994)
uses a 16 plus 48 split for the words obtained with
vector reads in the two projection windows. It also
has polling and allocation changes. I reviewed those
two public implementations as well as our earlier
1261.121 TOPS fd36bad4 attempt with shared reads on
both ordinary and projection paths.

The earlier attempt lost speed relative to its parent.
A pure projection change leaves the single held word in
the ordinary paths of the large clusters, which was
useful in our later 66d5e713 measurement. Those paths
do the majority of the work. The projection paths have
a different instruction mix with a second series of
smaller tensor operations and 16 global reductions per
lane. The question is whether replacing some of the
scalar writes in that environment alone helps enough
to pay for the extra shared instructions.

## Assignment and ownership

The last 32 bytes of the 231,488-byte allocation include
an eight-byte barrier, the failure state and space for
four words at offset 0x38830. Thread zero writes four
copies of 0x00140000 there before the cluster barrier.
It also does this for the two-block cluster when that
cluster projects. Ordinary paths still read their
original values. The shared vector sits above the
activation, weight, stage barrier and bias regions. No
subsequent operation changes the four shared words.

In the direct projection, accumulator inputs for the
next iteration are independent of the current projected
sums once the quantized fragments have been formed.
In the source, after the small tensor group is committed,
the upper 32 words are filled in four groups of eight.
Each has one aligned load and four scalar assignments.
The explicit projection completion wait stays in place.
For each of the 16 reductions, the next six words are
assigned starting at six times the reduction index.
The first three reductions out of each four have a
vector read. At even indices the vector starts at
the beginning of the six words. At odd indices it
starts two words later. This always gives a multiple
of four. The scalar pair goes to the remaining two
words. Every fourth reduction uses six scalar writes.

This accounts for 4 plus 12 vector reads and 16 plus
48 scalar writes. With no repeated or skipped word
the next 128 registers all receive the 0x00140000
initial value. The compensating bias and the arithmetic
are unchanged. There are no new inter-block dependencies.

## Compiler observations

I tried 16 source variants of the projection. I changed
the two window sizes, interleaving and explicit volatile
semantics of the shared reads. The nonvolatile variants
allowed the compiler to combine reads. In the 13.4
screen I saw only one or two static vector reads of the
constant block per projection for those cases. I chose
explicit volatile reads, a 16 plus 48 split and the
contiguous groups of six described above. This differs
from grouping the first 64 separately from the next 32.
One vector instruction replaces four scalar assignments
in the source. It may still take several cycles to
execute or contend with other shared memory operations.

In full builds both toolkits reproduced 39 of 41
kernel bodies byte for byte relative to da6f8092.
Only the projected four-by-four kernel and the final
two-block kernel changed. The 13.4 disassemblies of
those kernels contain 3176 and 1480 instructions,
each down 40 including padding. They still use 158
and 156 registers. In both versions of each kernel
I located the projection loop and accounted for all
128 next destinations. Sixteen aligned vector reads
supply 64 registers, with 32 immediate and 32 uniform
register sources for the rest. I checked the order
of the writes in the disassembly as the compiler can
move independent writes across the tensor operations.
There are still 16 global reduction instructions after
the projection tensor group. I also checked all 640
destinations of the five held-word ordinary paths,
including the ordinary branch of the mixed kernel.

## CPU checks

A comparator extracted both assignment loops, replacing
the register operations with checked writes and shared
reads. Replacing the two loops and removing the helper
recovers the parent CUDA source exactly. Reversing the
guard on the initial store recovers layer_flow.cuh.
I checked 3,440,640 writes and 430,080 vector reads
in the projection test, including the boundary between
the two groups and the position in each six-word set.
Ten negative controls triggered the expected assertions.
The separate ordinary tests checked 6,881,280 words
and caught eight faults.

The paired placement and address checks cover 540,672
tiles, 8,650,752 K steps and 320 slot owners. Both
dependency graphs with 103,876,608 nodes each passed.
The queue simulation exercised 1,080 traces including
1,048 recoveries. Arithmetic replay on 17,024 tiles
checked 53,552,873,472 products, 13,074,432 intermediate
bytes, 104,595,456 projection products and 25,536 sums,
catching 15 faults. The separate output mapping checked
51,904,512 addresses and 117,037,568 ordered loads.
The compiled host dispatch code from each toolkit
ran with simulated CUDA operations in 19 scenarios
and five negative controls. These checks cannot time
the GPU or establish the dynamic instruction schedule.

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
