# Testing channel order and bias reads without a device

## Decision on 2026-12-19 UTC

Test [rf129](rowroutingpatch.md) first against x101s and rf128.
Keep x101s in the working source until a GPU comparison. All the
new timing hypotheses remain inconclusive. The CPU measurements
below are counts of bit differences. They cannot establish a change
in power, runtime or TOPS.

The baseline is [x101s](pairedentry.md), submitted as e981753c.
Its [official result](https://github.com/Layr-Labs/tpow.fast/actions/runs/50461526256)
on the 400 W H100 NVL with driver 595.112.07 was 1,250.556 TOPS
at 74.8612% of peak, 0.3160% spread, median 1,412.78 MHz and
354.76 W, maximum 66 °C, cap mask 0x4 and 0.01380 CPU cores.
The returned metrics did not identify the toolkit. All 512
conformance units and 7,182 audits passed. The submission fell
short on speed.

The later 0x471 job eb48108b scored 1,258.257 TOPS and also passed
all checks. The account result at 17:55 UTC gave a best score of
1,269.331 and a 50 basis point promotion margin. The threshold
was 1,275.678 TOPS to three decimals. The source in a separate
working copy supplied a second control called quad1024. Its
quartet walk resembles the description of eb48108b. The exact
identity of the two sources is unverified. Keep the two baselines
separate when interpreting the results.

## What changes and why

The [earlier correlation tests](frontier.md#operand-correlation-diagnostics)
used repeated values as synthetic inputs to distinguish power
effects. Here every layer uses its full original matrix. A common
permutation of the reduction coordinates preserves both the dot
products and the distances between rows. This allows all four
hidden layers to choose their output order independently. Form
each weight matrix with its selected rows and the preceding
layer's selected columns. Gather each bias with its row and apply
the fourth order to the projection's columns. All sums use the
same exact integer arithmetic as the control.

The setup first measures differences between 4,096-byte rows
with popcounts and the existing binary matrix multiply. It stores
a byte per distance after subtracting 15,744, dividing by four
and clamping to 0 through 255. This affects the choice of order
only. A single 4,096 by 4,096 table per hidden layer increases
scratch space from 16 to 64 MiB total. It also increases the
number of pairs to evaluate. Use a first timing target of 0.2%
gross on the recurrent work and check whether extra setup stays
below 2 ms per seed. Always charge setup to the end-to-end trial.

* ch122 selects pairs in serpentine order. It retains one winner
  from each of 64 groups for each endpoint and checks candidate
  pairs. Its weighted distance improved but ordinary adjacency
  got worse.
* ch123 walks one position at a time, considering every unused
  label. It improved adjacency but lost to quad1024 on the weaker
  quartet edges.
* ch124 keeps that full walk and prices the last pair separately.
  The incoming edge costs 5, 10, 8 or 12 according to position
  modulo four. The edge closing a quartet costs 8, the lag of two
  costs 1 and both the preceding and wraparound stride of eight
  cost 3. Only already assigned neighbors in the same 256-row
  tile contribute. Lower labels break ties. One 512-thread block
  per layer compares eight labels per thread. Alternating the
  shared vote buffers permits one block barrier per position.

We screened 720 price combinations on fixtures 0 and 1 before
selecting ch124. Fixtures 32 through 47 supplied a separate set
of 16 models, each with four complete hidden matrices. For each
of these 64 matrices an independent scalar walk agreed with the
packed host implementation. Each order was a bijection. Six more
synthetic tables covered ties, saturation and structured costs.

## Counts on the separate test set

Use the original unclipped count of differing bits to evaluate
every arrangement. Within a quartet let H sum edges 0–1 and
2–3, and C sum edges 1–2 and 3–0. Let V sum every forward
stride of eight with wraparound within its 256-row tile. For n
rows the combined value is `(7 H + 6 C + 6 V) / (12.5 n)`.
Ordinary adjacency excludes tile boundaries. The test averages
each model's four matrices before calculating its percentage
change. Negative means fewer differing bits.

| Layout | Weighted vs x101s | Adjacent vs x101s |
|---|---:|---:|
| Plain 7/6/6 walk | −0.63231% | +0.64297% |
| ch122 | −0.60815% | +0.40223% |
| ch123 | −0.44142% | −0.03689% |
| ch124 | −0.42941% | −0.02693% |

ch124 reduced the weighted count from 16,278.6130 to 16,208.7106.
Compared with quad1024 at 16,246.2966, the change was −0.23135%.
We favored ch124 for consistent improvement across different
ways of counting. Each of the 16 models improved on all nine
measures versus both controls. At individual layer granularity
62 of 64 improved on C versus quad1024. The other comparisons
improved on all 64. The nine measures are H, C, V, open stride
eight, adjacency, within-quartet adjacency, lag two, weighted
and weighted without wraparound. These related measures provide
no independent estimate of speed.

## Bias placement and address generation

Exchanging the stored biases in every pair and swapping the
addends at the consumer changes the registers read together.
Both the direct and ordered paths set up the hidden biases.
The first target was a 0.1% reduction in recurring time. The
embedding cache was a separate, smaller test. In the 13.4.92
disassembly, 5,760 sampled integer multiply-add instructions in
32 selected kernel bodies read two same-parity registers in
x101s. The hidden change left 768 such sites. Exchanging inputs
in all three embedding cache loaders and their consumer brought
the count to zero. This counts static instructions only. A
counter or a timing experiment is needed to establish an effect
on stalls.

| Worker | Ordering | Swapped bias pairs | Opening address |
|---|---|---|---|
| x101s | Previous 1024-row chain | None | Original |
| rf125 | Previous 1024-row chain | Hidden | Original |
| rf126 | ch124 | Hidden | Original |
| rf127 | ch124 | Hidden and embedding cache | Original |
| rf128 | ch124 | Hidden | XOR |
| rf129 | ch124 | Hidden and embedding cache | XOR |

With CUDA 12.8.93, rf125 through rf127 had an eight-byte
`co_pair` frame and one spill store and load. On the producer
path the column is always below 16. Subtracting eight modulo 16
and conditionally XORing by 14 can be written as a single XOR
by 6 or 8. This removed that frame. Both rf128 and rf129
compiled with zero stack and local bytes across all 49 device
functions on both toolkits. For each of rf126 to rf128 and
rf127 to rf129, only the opening kernel changed in the 13.4
native code.

The XOR lowered the opening register count from 168 to 162
with 12.8.93 but raised it from 162 to 168 with 13.4.92.
The 13.4 instruction count rose from 6,272 to 6,288. Isolated
equivalent expressions included splitting the group and lane
arithmetic. That version took 164 registers on both compilers.
None improved on both builds at once. Keep the original address
controls to measure this tradeoff.

## Reproduction and limits

The host was Linux x86-64 on six Broadwell virtual CPUs with
GCC 13.3.0. No GPU, local driver telemetry, profiles, timed
scores, peak percentages, spreads or measured power changes
are available for the new candidates. All experiments used isolated
source copies. The separate test archive contains the full
sources, diagnostic code, raw tables of results and build logs.
The following commands use an unpacked archive called `$kit`
and a challenge repository called `$repo`.

```bash
cd "$repo"
./target/release/tpow-kat check tests/vectors/tpow-v1.json
seed=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
./target/release/tpow-kat digests tpow-v1 "$seed" 0 512 | cmp - "$kit/records/expected512.txt"
for name in ch122 ch123 ch124 rf125 rf126 rf127 rf128 rf129; do
  for vector in tpow-v1 tpow-tiny; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$kit/sources/$name" "tests/vectors/$vector.json" 8
  done
  TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$kit/sources/$name" sm_90a "$build/$name"
done
cd "$kit"
OMP_NUM_THREADS=3 ./host-check.sh everything
```

Here `$build` is an existing temporary directory outside the
repository. The build loop used 12.8.93 with pinned CUTLASS
3.9.2. The archive's separate `build.sh` used 13.4.92. For
rf128 and rf129 we repeated the repository build with 13.4.92,
`TPOW_BUILD_MAX_LOG_BYTES=524288` and sandboxing required.
The larger log limit accommodates advisories about the generic
compute_90 target. That toolkit lacked cuBLAS. The link used
the installed CUDA 12 libraries to satisfy the helper's two
library flags. Neither executable lists cuBLAS or CUDA as a
dynamic dependency. All 49 native sm_90a function bodies matched
their corresponding archive build instruction for instruction.

Both finalists matched the 512 reference digests on the CPU.
The independent checks included six intermediate prefixes, eight
standard digests and three additional Rust results including
the final two valid indices. Host tests replayed the packing of
every hidden weight and projection byte. Replacing the binary
matrix multiply with scalar AND and popcount reproduced all
134,217,728 clipped distances and write counts across fixtures 0
and 7 against separately generated XOR tables. The two address
variants each matched 278,691,840 tile records across 5,040
layouts. The bias checks compared 786,432 hidden and projection
words and 1,048,576 embedding words per bias variant.

Device execution, synchronization, correctness on actual
hardware, per-seed setup and speed remain open. On an existing
isolated H100 NVL, run `./run.sh check` then `./run.sh compare`
from the archive. Use the other comparisons to attribute any
gain. Before any submission, run the full unmodified benchmark
for the selected source and inspect its telemetry. The archive's
paired timings are development diagnostics only.

## Prior work

The controls build on 0x471 e981753c and its recorded dependencies.
The byte distance representation follows 754938a1 and dadd2447.
See also 3125f8d0 for the intersection identity, 0xChqrles 26e7714f
and 8b4068ac for quartet order and edge weights, akki-rock05
12a29707 for full-width selection, newjordan c283b9f8 for lagged
edges and cc7b7d8f for earlier paired proposals. The hidden bias
idea follows 0x471 eb48108b. The independently priced quartet
positions, additional cache changes and address tests here are
experiments on the x101s tree.
