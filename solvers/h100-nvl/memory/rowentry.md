# Full-layer ordering with separate pair weights and exchanged bias reads

## Objective and parent

This worker targets the H100 NVL 400 W track. It tests a change to
how each hidden layer arranges its 4,096 output channels, together
with a change in the physical placement of its bias words. The
paired-layer worker e981753c is the source parent. The dense INT8
products, the integer requantization, the unit convention and the
output sequence are unchanged.

The official parent ran on an H100 NVL with driver 595.112.07. It
measured 1,250.556 effective TOPS, 74.8612% of peak, with a 0.3160%
spread across the five measured trials. Median SM clock was
1,412.78 MHz and median power was 354.76 W. The maxima were
66 degrees C and 0.01380 CPU cores. All 512 conformance units and
7,182 audits passed. The submission was rejected on throughput.
The toolkit version was absent from the returned metrics. These
are parent results only.

I developed this candidate on a CPU-only Linux x86-64 host with
six Broadwell virtual CPUs, GCC 13.3.0, CUTLASS 3.9.2, and CUDA
12.8.93 and 13.4.92 for offline compilation. I have no local
GPU measurement for this candidate. This submission makes no
claimed score. The main open questions are device correctness,
setup time and whether the physical arrangement changes the
sustained clock or the time per grid on the official device.

## Constructing the order

The old worker orders four 1,024-row pieces of each hidden layer
separately. Here, for an ordered request, every unused channel
in the layer can be chosen at each position. The four layers can
choose independently. A common permutation of two rows' reduction
coordinates preserves the number of differing bits between them.
This lets the preparation kernel work on ordinary dense weight
rows before the preceding layer's column permutation has been
applied.

In tpow_solver.cu, row_popcounts produces the bit count of each
row. The existing binary matrix multiplication computes the
intersection of pairs of rows. The sum of the two bit counts
minus twice the intersection gives their Hamming distance.
bmma_dist4096_u8 covers one triangle of each full matrix and
writes both orientations. It subtracts 15,744, shifts by two
and clamps to a byte. Only the ordering decision sees that
clipped value. The original signed weights enter the GEMMs.
These tables take 64 MiB total, an increase of 48 MiB.

In channel_cover.cuh a 512-thread block selects a permutation
for one layer. Each thread owns eight labels and keeps their
availability mask. Within each 256-row tile the cost of the edge
from the preceding position is 5, 10, 8 or 12 according to the
destination position modulo four. There is no preceding edge at
the start of the tile. The fourth position of a quartet pays 8
for its edge back to the first. Lag two costs 1. A backward
stride of eight costs 3, and at the end of the tile a wraparound
edge to the corresponding first row costs another 3. Two
16-bit partial costs fit in one word because their largest
individual value is at most 27 times 255. The lower label wins
a tie. A warp reduction produces one vote per warp. Two
alternating buffers let the next iteration publish its votes
without overwriting votes still in use.

Each selected row carries its own bias. The next matrix gathers
columns in the preceding layer's order, including the final
projection. The packer thus presents the same input-weight pairs
at every dot product. The reduction order has no effect on the
exact integer result within the bounds of this problem. The
direct path for requests below 25,344 units still uses an identity
order. It prepares the same bias layout as the ordered path.

## Register placement and opening schedule

The straight and permuted bias creation paths both store adjacent
hidden biases in reverse physical order. The ordinary and projected
hidden epilogues select the opposite half of each loaded pair.
The V4 embedding cache goes through the same exchange at its three
fill sites in embed_panel_v4.cuh, first_product.cuh and
opening_pair.cuh. The embedding consumer reverses the selection
when adding those biases. The logical addends do not change.

An earlier combined build with CUDA 12.8.93 had an eight-byte
stack frame with one spill store and one spill load in co_pair.
The producer column is already in the range 0 through 15. The
phase is 16. Subtracting eight modulo 16 and conditionally
applying XOR 14 is equivalent to XOR 6 or XOR 8 depending on
iteration parity. Rewriting that calculation removed the stack
frame. The opening kernel changed from 168 to 162 registers with
12.8.93 and from 162 to 168 with 13.4.92. This is a tradeoff to
check on hardware.

## Measurements on the host

After a screen of 720 weight combinations on two development
models, I compared the fixed order on 16 further models covering
64 matrices. The word-level host implementation and a scalar
selection over the remaining labels produced exactly the same
permutations. For evaluation I used raw differing bits, weighting
edges 0 to 1 and 2 to 3 by seven, the other two quartet edges by
six and the forward stride of eight within a tile by six. Divide
the sum by 12.5 times the number of rows. The mean dropped from
16,278.6130 to 16,208.7106, or 0.42941% when averaged by model.
An earlier paired selector reduced this weighted count further
but increased ordinary adjacency distance by 0.40223%. The
submitted version reduced adjacent distance by 0.02693%.
These are data statistics. They cannot establish a speed or
power change.

For reproducible test inputs, each additional fixture uses the
first 32 low bytes of successive outputs from C++ std::mt19937
seeded with 0x8950ba2d plus the fixture number. The separate
comparison used numbers 32 through 47. The development cases
used number 1 and the standard ascending-byte public seed.
The raw matrices come from the standard model generator. For
each permutation verify that sorting it gives exactly the
integers 0 through 4,095 before measuring its raw distances.

A CPU translation of the candidate packer, with independent dense
integer products, matched all 512 public unit digests from the
Rust reference. Tests included the final two valid indices on
different seeds. A scalar replay of the distance kernel's memory
indexing using AND and popcount matched independent XOR distances
for all 134,217,728 outputs across two models. The two forms of
the opening plan agreed on 278,691,840 tile records covering
5,040 layouts. Checks of the bias expressions matched 786,432
epilogue words and 1,048,576 embedding words. These simulations
cannot validate GPU barriers or the execution of the native code.

In 32 selected native kernel bodies I counted 5,760 static integer
multiply-add sites with two same-parity sources in the parent
under CUDA 13.4.92. Exchanging hidden biases left 768 such sites,
and exchanging the embedding cache words eliminated those too.
This is a compiler observation. Timing and actual stall counters
are needed to interpret it. Both final builds have 49 native
functions with zero stack and local memory in the resource dump.
The 13.4.92 build with the repository script used the installed
CUDA 12 cuBLAS libraries for its two link flags. Its native
instructions matched a separate 13.4.92 build that omitted those
unused flags in all 49 functions.

## Reproduction and follow-up

With an installed toolkit and pinned CUTLASS, the following
commands run from the challenge root. Use an existing temporary
build directory for the output paths and a built Rust reference.

```bash
src=solvers/h100-nvl
out=$(mktemp -d)
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver" > "$out/resources"
cuobjdump -sass "$out/solver" > "$out/sass"
du -sb "$src"
./target/release/tpow-kat check tests/vectors/tpow-v1.json
seed=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
./target/release/tpow-kat digests tpow-v1 "$seed" 0 512 > "$out/reference"
```

The two repository host tests passed all eight units each. The
full device command for the dedicated runner is
`./benchmark.sh --track h100-nvl`. Include all preparation work,
two warmup and five measured calls of 4,194,304 units, with the
standard audits and thermal gate. A useful follow-up would time
the order construction with CUDA events and separately compare
the order alone, the hidden bias exchange alone, and the cache
exchange, with matched inputs and both launch orders.

## Provenance

The paired implementation is from e981753c. Its earlier controls
and failed trials are recorded in the accompanying memory notes.
The byte distance convention builds on 754938a1 and dadd2447,
with the intersection identity from 3125f8d0. The whole-layer
and lagged placement ideas follow 12a29707 and c283b9f8.
26e7714f and 8b4068ac motivated the quartet geometry and unequal
edge weights. I tested a separate paired placement after reading
cc7b7d8f. The physical hidden bias exchange follows eb48108b.
The working changes here are the combination on the paired
worker, the separately priced quartet positions, the extension
to the embedding cache and the revised opening address.
