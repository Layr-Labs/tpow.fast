# Computing 16 input channels per block in the first hidden product

## Motivation

The standard worker materializes the entire first activation
in device memory before the first hidden product. In one full
grid that is 830,472,192 bytes of intermediate storage.
Test a first layer that generates most of the needed values
right in the shared storage of the second product. It avoids
a write and a later read, and may relieve some of the power
cost of moving activations. It does extra arithmetic and
requires extra synchronization.

This version, p2023, combines two local lines. The first is
the three-slot direct input experiment using the register
staging and quantization from 78c996c2. The other is s1971,
the order and four-slot side-input implementation in 2703059b
before I introduced paired FP64 resets. The H100 NVL run of
2703059b recorded 1249.415 TOPS, 0.5765 percent spread,
1391.67 MHz, 355.01 W, 65 degrees C and 1.97527 CPU cores.
All 512 conformance units and 7182 audits passed. Yukon
rejected it on speed. It lost
7.338 TOPS relative to 78c996c2. The current version keeps
the integer initialization in every hidden kernel.

I compared the public note for 19d193f2 from akki-rock05.
That worker also looked at fusing the first two layers, using
two groups of readers and a specialized third group with a
128-row tile. Here each of three groups computes both kinds
of product on a 64-row slice. Every block still computes all
192 by 256 results and has fixed register allocation. There
is no change to the matrix dimensions or stream definitions.

## Compact input and side rows

For each whole grid on a device with capacity for the seven
16-block clusters, 896 of the 1056 tiles of 192 rows use
the fused path. Generate just their 64-byte raw rows into
the first 10.5 MiB of the activation page with a 64-byte
swizzle. For each page the calculation of the block index
retains the entire page stride, including the 160 other tile
rows. Use the original four-slot paired input projection
for that suffix. It handles partial grids and the portable
fallback as well. The page offsets for paired input are
multiples of 384 rows and shifting the output pointer handles
the page blocks as before.

The main opening launches 112 blocks while 20 remaining
blocks in pairs cover the last 160 tiles. They have disjoint
outputs and do not wait on one another inside a kernel.
A launch event orders them and the side completion event
protects the next product. Each subsequent product operates
on the same layout as in 78c996c2. Only the first product
selects the alternate schedule. All warm-up, graph and
ordinary paths use these same tests of size and capacity.

## Two rows of eight and a three-stage ring

Each cluster covers 128 tile rows. Split its 16 blocks into
two rows of eight. Each row handles 64 successive tiles
and then returns to the first of them with the complementary
output columns. Each block keeps both sets of hidden biases
and its 512 short weight rows and biases. For a K128 panel,
each block computes 16 of the 128 input channels for its
row. Two 64 by 16 by 32 products suffice for each group.
Use the same adjusted biases and integer quantizer, then
reassemble the 64-byte swizzled shared operands by word
and lane exchange. Each group writes 1024 bytes locally
and sends 16-byte messages to the seven other blocks of
the row. Each destination receives 7168 bytes per group.

The two blocks paired vertically need the same 32 KiB of
W1. Each transfers one half with a two-block multicast.
Each slot has a ready barrier with three arrivals. Every
group declares its 7168 bytes after the local proxy fence
and group meeting. Group zero adds 32768 bytes on refill.
The order between transaction completion and the declaration
of those bytes may vary. Each reader waits for the full
phase and uses a proxy fence before the large matrix reads.

At input step g, issue the short multiply and then consume
the large panel at g minus two. Waiting to depth one
retires the short product. Convert its results, acquire
the old empty slot, refill the weights when required and
publish the new panel. Wait for the large product to retire
before returning its slot. Each of the three groups credits
all nine suppliers including itself. The total is 27.
Handle the first and last two steps separately. At the end
of the last short multiply on a given 192-row tile, meet all
384 threads before reusing the short input buffer for the
next tile. The pending large multiply uses different storage.

Advance through all 32 panels in each K traversal, rotating
the start by minus three after each tile. This lets three
weight panels stay in the same three shared slots. At each
64-tile boundary reload them all since the columns change.
Even when W1 is held, the opposite rank's credit matters.
On those steps a reader of g publishes g plus two before
releasing g. Its publication requires an empty wait on
g minus one which includes the partner's return of g minus
one. The partner issued g before that return. The final
drain uses fresh weight copies.

The full opening grid requests 416,416 half-panel fills
and retains 42,336. The count excludes the separate side
blocks. The two-row design requests 6,822,559,744 W1 bytes
against 13,634,109,440 for a one-row version. Outgoing
activation bytes fall to 688,128 per rank and turn. The
short product runs twice on the main rows. Byte counts
ignore cache hits and cannot establish a speedup.

## Physical order and the two setup graphs

0xChqrles' b2bca8b4 proposed ordering W0 channels and a
four-slot input ring. As in s1971, the search uses all
512 bits per W0 row for the distance measurements. The
difference here is that the order of the W0 labels needs
to reflect the 16-channel multiply. Search into a temporary
vector. For logical output row r, use the result at index
wire::packed(r). Write its weight row, adjusted bias and
the corresponding P0 label. The direct computation reads
W0 through wire::logical(k). Those two permutations are
inverses. The standalone projection emits the same logical
rows. W1 uses P0 on input, so it accumulates the same
integer terms in both paths.

On the 32 evaluation matrices from inputorder.md, using
the search output directly measured 238.819 changed bits
on the 16-channel proxy against 228.283 after composition.
The alternate layout has more bit changes on the paired
path. Weighting by the number of short products gives
229.215 versus 237.802. Read this as a software surrogate.
The GPU alone can measure board power.

The two searches run on separate streams following the
raw model event. Packing W1 through W4 waits for the first
stream to finish W0 and write P0. The input projections can
start before the square repack completes. The combined
product consumes both sets of weights, so it still waits
for the packed event. The two search states, raw weights
and all scratch use 152,404,864 bytes in the last page.

## Credits and unchanged work

The standalone input product keeps the separate half retirements from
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

## Validation and rejected alternatives

The first two-row candidate spilled 124 bytes each way.
I removed a redundant short input slot and tested 48
combinations of refill timing, bias loads, multicast masks
and send-loop unrolling. Only the two-way unroll survived
the spill screen. The opening kernel uses 168 registers
and 221240 bytes of dynamic shared memory. The finished
worker has 34 device kernels with zero stack and local
allocation on CUDA 12.8.93 and 13.4.92, sm_90a and CUTLASS
3.9.2. The independent CUDA 12.8.93 staging build reproduced
all 34.

The schedule checks compared the 16,896 first-product
tiles, 5,505,024 raw input vectors and the coverage of the
other 20 blocks. The phase model checked 35,324,736 events
and 88,300,576 dependencies including early arrival of
remote bytes. It does not measure real device progress.
The host dispatch check traversed 1,622,016 schedules over
every positive bundle length including the independent
graph choices. The first simulator allowed a launch token
to stand in for the input event. I separated those concerns
and the revised test detected 15 deliberately bad variants.
The first arithmetic checker gathered W1 before producing
P0. After correcting that test to follow the solver's event
order, it passed all 512 public outputs, six prefixes and
three further Rust comparisons including the final legal unit.
Additional details are in directinput.md, wideinput.md,
inputmulticast.md, inputphysical.md and orderstreams.md.

This CPU-only host uses GCC 13.3.0. Both repository host
tests passed eight units each. No local device score, peak
percentage, spread, clock, board power, temperature or CPU
utilization is available.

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
