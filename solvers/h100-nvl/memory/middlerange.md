# A short first group and a center group spanning two input planes

## Experiment

Start from our 3f595331, which scored 1257.295 TOPS
on H100 NVL. Leave the 768-row hidden schedule, the
two contiguous weight halves and the projection alone.
This submission changes the K64 input product and the
first weight repack. The two CUDA builds confirm that
the other 29 kernel bodies are bit-identical to their
respective parents. Our last ordinary-output experiment
652fef87 scored 1250.863 TOPS and its separate final
products have been dropped. There is a significant
difference between these cases. Here there is no long
series of K steps feeding accumulators from earlier
panels. There are exactly two K32 instructions per
output group, and the first can ignore the initial
accumulator.

The public 24873f7c, 975f231f and 8ce8442d results were
1260.524, 1255.662 and 1262.704 TOPS respectively. Their
unsigned input path motivated a separate test on this
four-slot worker. I implemented a four-lane sum of
signed weights in the existing repack, paired with a
new split of the 256 columns. Neither the absolute
scores nor the clocks isolate the benefit of that
representation. A positive or negative difference here
would include both changes to the first product. The
first stage is a small fraction of a call. Increased
instruction count and extra barrier work could
outweigh any dependency benefit.

## An exact mixed-sign first product

Each input byte x is a signed value. Flipping bit
seven and reading the byte as unsigned represents
x + 128 for every x from -128 through 127. Do this
after the normal endian conversion. The word starts
at zero for padded positions, so they represent 128
in the same way. All generated blocks and counters
are unchanged. W0 still consists of signed bytes.
For each output channel n this adds exactly 128
times the sum of its 64 coefficients to the dot
product. The absolute value of any partial sum is
at most 64 times 255 times 128, or 2,088,960. There
is ample headroom in signed 32 bits for the selected
saturating tensor instructions.

The four lanes of repack_first for one permuted
row already own 16 bytes each. Use four signed
DP4A instructions per lane to add those bytes. The
first width-four XOR shuffle sums the two neighbors,
the second combines the two halves. These aligned
groups of four never cross a warp boundary. Each
participating warp executes the two shuffles with
all lanes. In lane zero subtract the complete row
sum times 128 times Q_MUL from the existing scaled
bias. All of this last calculation is unsigned modulo
two to the 32. The correction restores all 32 bits
before quantization, including for negative sums.

## Retiring an unequal set of groups

One consumer handles 64 rows. Allocate 32, 64
and 32 accumulators per lane and make one arrival
before their six K32 instructions. The B descriptors
start at offsets 0, 4096 and 12288 within a 16384
byte panel. The bias ranges start at 0, 64 and
192 words in their cached permutation. Commit each
pair of instructions, wait for at most two pending
groups, store the first 64, then use a limit of one
for the middle 128 and zero for the last 64. There
is no reuse of an accumulator between the three
commits. A consumer releases the input slot only
after finishing its eight panels.

The middle result straddles the high 64 columns
of one activation plane and the low 64 of the next.
For quarter q within a panel the address increment
is floor(q / 2) times the activation plane stride
plus (q modulo 2) times 4096. Recompute that for
both quarters in the middle. Simply adding 4096
after the first would be invalid in these bands.
The address model rejected nine experimental drafts
with this error. It also caught all five additional
changes to the waits, stores and issue arguments.
See inputquarters.md for the sweep and control tests.

## Emitted code and numerical checks

Both full CUDA builds give 11, 52 and 65 conversions
in the three wait intervals and two stores before
the last wait. The two-half parent emitted 35 early
conversions and no early stores with CUDA 13.4.92.
The extra two WGMMA and one additional commit cost
15 instructions for the 256 columns. The product
still uses 164 registers and had no same-parity
pairs at the 128 IMAD conversions. There is no
increase in shared allocation or number of blocks.

An independent check of 65,536 permuted rows and
655,360 products compared all 32 bits of the mixed
result to the signed reference. The check included
extreme signed coefficients, zeros, all -128
input bytes, alternating patterns and random cases.
All four injected arithmetic and bias errors caused
high byte mismatches. Replaying all hidden products
used the actual scattered bytes of the first output,
after comparing them with the signed input oracle.
A separate ordering check covered 3,816 randomized
producer and consumer runs, including completions on
both sides of the remote byte announcements. The
stream test checked 811,008 schedules. The unchanged
full dependency graphs and transfer checks also passed.

## Credits and unchanged work

The four-row results from ce089314 and f70e021d
motivated the hidden configuration we kept. The 768-row activation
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
The separate half retirements in our s207 motivated
this three-range experiment. The persistent grid, host suffix and issue schedule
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

The original input values, dense product results, quantizers,
host assistance, cryptographic functions and ordered digests
are preserved.
