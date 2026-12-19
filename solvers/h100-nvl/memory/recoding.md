# Exact arithmetic screens for the hidden layers

## Reproduce

From the repository root on Apple Silicon, with assertions enabled, run

```sh
clang++ -O3 -mcpu=native -std=c++17 -Wall -Wextra solvers/h100-nvl/tests/pair_cost.cpp -o /private/tmp/tpow-pairs
/private/tmp/tpow-pairs
clang++ -O3 -mcpu=native -std=c++17 -Wall -Wextra solvers/h100-nvl/tests/local_sparse.cpp -o /private/tmp/tpow-local-sparse
/private/tmp/tpow-local-sparse
python3 solvers/h100-nvl/tests/sparse_count.py
clang++ -O3 -mcpu=native -std=c++17 -Wall -Wextra solvers/h100-nvl/tests/channel_order.cpp -o /private/tmp/tpow-channel
/private/tmp/tpow-channel
```

All C++ runs use the solver PRG. Sample s has seed byte i equal to i + 17s.
The Python calculation uses an independent uniform matrix model only.

## Can pairing the reduction dimension avoid Strassen corrections?

For Y = W X consider only (W21 + W22) X11 and (W11 + W12) X22
of the seven ordinary one-level products. Both sum matching K columns.
Use the same column pairing across output rows. Grant each column pair
its own choice of sum or difference and its own best interval of 256
consecutive integers, shared over all 4,096 rows. Charge nothing for
signs or window shifts. A common reordering of output rows changes none
of these counts.

For sample zero, test both signs for all 8,386,560 unordered column pairs
per layer by a sliding sum over 511 histogram bins. The test compares
the sliding sum to direct enumeration on four small cases. For column i
let d(i) be the least number outside the window over all partners.
Every perfect matching must pay at least half the sum of d(i), since
each matched edge has two endpoints. The total operand size for these
two products is n²/2 with n = 4096. Thus sum(d)/n² lower-bounds the
fraction requiring corrections even when the best partners disagree.

| Layer | Sum of d | Minimum fraction needing corrections |
|---|---:|---:|
| 1 | 3,761,452 | 22.42000% |
| 2 | 3,759,733 | 22.40975% |
| 3 | 3,758,607 | 22.40304% |
| 4 | 3,763,860 | 22.43435% |

In a direct implementation each correction contributes to half the output
columns. With one dense MAC equivalent charged per corrected scalar term
and perfect skipping of every other term, these two operands alone cost
at least 0.448335 half-size products on average (rounded down). Seven main products plus
that cost leave an ideal hidden ratio of 8/7.448336. Weighting by the
hidden share 2^31/2160066560 and holding the rest fixed gives 1.07360
overall. A 1.10 ratio allows only 0.268466 extra half-size products.
We ignored every other correction, operand addition and recombination.

This excludes this direct cost model for the target. It does not bound
wall time, fused or shared corrections, a different bilinear algorithm,
or encodings with row-dependent windows. In particular a carry is a
small signed value, so a cheaper implementation would change the model.

## Can extra byte lanes buy a 2:4 speedup?

Require exact preactivation on the entire input byte cube. Consider
independent local encoders f of k input coordinates into m = 4g bytes.
For each block require W x = V f(x) + c with one fixed signed byte matrix
V having at most two nonzeros per group of four. Setting all other inputs
to zero isolates the block. The encoder can depend on W. A 10% throughput
gain from skipping arithmetic needs k/(2g) at least 1.10 somewhere, even
granting free encoding and perfect sparse execution.

### Certificate on actual matrices for k = 3 and g = 1

Subtract the value at zero from the values on the three coordinate vectors.
Each output weight triple must be a linear combination of at most two
of four fixed difference vectors. Modulo seven this places every triple
in a union of six planes through zero. A plane has 49 points. Each
additional plane intersects the first in at least seven points, so the
union has at most 259 points. The test checks the cap using six planes
that attain it. In all four layers for each of samples 0, 1, 2, the
minimum number of distinct residues across all cyclic consecutive triples
was 341 or 342 out of 343. This rules out that local encoding on those
triples even with nonlinear features. It says nothing about untested triples.

### Counting check for arbitrary channel choices, g from 1 to 8

This part assumes independent uniform matrix entries. Do not assign this
probability to a deterministic seed or to a real benchmark run.

Let D contain the m by k differences f(e_i) − f(0). W = V D and every
entry of D has at most 511 choices. The residual R(x) = f(x) − f(0) − D x
satisfies V R(x) = 0 and |R_j(x)| ≤ 255(1+128k). There is one integer
vector r in the kernel of V whose nonzero coordinates are exactly the
non-affine features. Pick one residual witnessing each such coordinate,
at most m in total. Combine them with coefficients in 0 through m.
Each required coordinate excludes at most 1/(m+1) of all choices by
fixing one coefficient given the others. Some choice avoids all exclusions.
The magnitude of each entry of r is at most B = m² × 255(1+128k).

For fixed D and r there are two cases for each output row.

* An affine integer-valued byte feature on the full cube is a constant
  or a translated signed copy of one input. Its integer slopes have
  absolute sum at most one by the output range. Rows using only these
  features therefore have at most 2g nonzeros. At most
  A = sum over i = 0..2g of binom(k,i) × 255^i rows qualify.
* Otherwise the equation v r = 0 fixes at least one selected coefficient
  after the rest are chosen. Padding each group to two selected positions
  gives at most C = 6^g × 256^(2g−1) possible rows.

With n = 4096 the union bound for one matrix is at most
n^k × 511^(mk) × (2B+1)^m × ((A+C)/256^k)^n.
This permits choosing the input coordinates and the certificate after
seeing W. Take k = ceil(11g/5). Any larger encoder can be restricted to
that many inputs by fixing the remainder to zero and rebuilding D and r.
Summing the bounds for g = 1..8 using exact rational arithmetic gives
less than 2^−7100. The best remaining ideal ratio for these local block
sizes is at most 13/12. Larger coupled blocks, cross-block cancellation,
restricted activation sets and downstream corrections remain open.

## Can the seven wrapped products share repairs?

### Exact signed byte construction

For a sum or difference S in [−256,255], write S = a + 256u where a is
the signed low byte and u is −1, 0 or 1. Put f = a + 128u. This is also
a signed byte. Positive carry means a < 0 and negative carry means a ≥ 0.
Write T = b + 256v and g = b + 128v similarly. Then

    S T = a b + 256 (u g + f v).

The two corrections each absorb half the double carry. Of the seven
ordinary Strassen products, three have two combined operands and four
have one. This reduces 13 correction products to ten. The total is
17 half-size products against eight for direct multiplication. A 2048-term
product has magnitude at most 2048 × 256² and even four such products
fit INT32. The Metal test uses the same identities per K position,
with separate direct sums to detect errors before quantization.

### Sharing across products

Count one correction for a product F(weights) G(activations) times a fixed
four-coordinate output vector. F and G can be arbitrary separate functions.
Allow additive terms depending on just one side by subtracting a reference
row and a reference column and adding back the common entry. This centers
each product and removes the additive terms. Use exact rational linear
recombination. This model excludes nonlinear decoding of products.

For one paired K position, take four unit inputs and five witnesses on
each side. Each witness isolates one of the five carries with value +1.
Together the four raw coordinates and five carry functions form a basis
on those nine samples. Project each carry onto its corresponding raw sum
or difference divided by 256, preserving the raw coordinates. This kills
at least one operand of every wrapped term. Hence for any subset of the
seven terms the projected residual still computes ordinary 2×2 matrix
multiplication. This requires at least seven products by
[Winograd's lower bound](https://research.ibm.com/publications/on-multiplication-of-2-2-matrices).
The test checks the scaled projection on each coordinate and wrapped form.

For a stronger bound let R(x,y) be the four outputs still needed after
subtracting a subset with the standard coefficients. Form a matrix with
rows (x,k), columns (y,i,j) for i < j, and entries

    R_i(x,y) [j=k] − R_j(x,y) [i=k].

One separated product contributes rank at most three. Its dependence on
x,y is an outer product, and wedging its output vector with the four
coordinate vectors has that output vector in the kernel. A nonzero minor
modulo 101 is also nonzero over the rationals. With all seven products
the measured matrix rank modulo 101 is 29 in both orientations. Hence
at least ceil(29/3) = 10 repairs are necessary and the construction above
is tight for this model.

| Wrapped terms retained | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Minimum lower bound on remaining products across subsets | 7 | 7 | 7 | 7 | 7 | 8 | 9 | 10 |

Every nonempty subset therefore costs at least eight products. Leaving
all seven in place allows only 0.268466 extra dense equivalents for the
10% goal. Even a free choice of subset per independent lane misses it.

### Adapting to observed weights

For the twelve matrices of samples 0, 1, 2, pair channel p with p+2048
and K coordinate k with k+2048. Each k gives 2048 points in four weight
coordinates. All 24,576 sets passed both checks below.

* Determinants of groups of four differences from point zero have gcd
  one. By the adjugate formula each determinant times the slope vector of
  any integer-valued affine feature is integral. Thus the slopes are integers.
* Each coordinate spans at least 128. For every choice of signs and any
  pair of coordinates, some signed point is nonnegative in all four
  coordinates with the pair summing to at least 128. Choosing the signs
  of the slopes and then their opposites forces width at least 256 if two
  or more slopes are nonzero. A single slope of magnitude ≥2 also exceeds
  byte width. Only constants and translated signed coordinate copies fit.

This rules out even a replacement seven-product scheme on one such lane
with byte weight factors and activations of full affine span four. Require
all weight/activation pairings and one recombination per scheme. After
centering, projecting both sets of raw inputs back to four coordinates
gives ordinary matrix multiplication. In a seven-term scheme the seven
activation-times-output factors must be independent, since otherwise
one term could be absorbed into the others, contradicting Winograd's bound.
Extracting each weight factor by a linear functional therefore puts it in
the centered raw weight span. Before centering it must be affine, so the
checks above restrict it to one coordinate. Each of the four weight
coordinates multiplies two independent activation coordinates into distinct
outputs, requiring at least two products each. This gives eight.

### Mixing K positions in repairs

For 128 consecutive paired positions form the 2048 by 1153 weight matrix
of a constant and all 128 sets of four raw and five carry columns. All
192 groups across the twelve matrices had rank 1153 modulo two. Hence
even after centering, the weight features admit a left inverse over the
rationals. On the full activation cube use the nine activation witnesses
at one position at a time and zero elsewhere. After linear changes of
basis on both sides, the residual with all seven terms retained is a
direct sum over K positions with a common four-dimensional output. The
matrix above becomes block diagonal. Its rank is at least 128 × 29,
so even repairs mixing those K positions require at least 1238 separated
products in addition to the 896 main ones per output quartet. Dense
multiplication takes 1024. The rank test uses the specified pairing and
all 2048 output pairs. It does not cover arbitrary tile-specific
reorderings, mixing beyond each group, restricted activation support,
bit-level repair costs, or a nonlinear decoder. Product counts alone
do not establish H100 time or energy.

### Reproduce from solvers/h100-nvl

```sh
python3 tests/strassen.py
clang++ -O3 -mcpu=native -std=c++17 -Wall -Wextra tests/strassen_weights.cpp -o /private/tmp/tpow-strassen-weights
/private/tmp/tpow-strassen-weights
clang++ -O2 -fsanitize=address,undefined -mcpu=native -std=c++17 -Wall -Wextra tests/strassen_weights.cpp -o /private/tmp/tpow-strassen-weights-san
/private/tmp/tpow-strassen-weights-san
clang++ -O3 -std=c++17 -I. -DT8_EMULATE -DTPOW_AMX_BENCH -DTEST_METAL -fobjc-arc -framework Metal -framework Foundation tests/dual_model.cpp amx.cpp tests/metal.mm -o /private/tmp/tpow-metal-strassen
python3 tests/to_metal.py | /private/tmp/tpow-metal-strassen
(python3 tests/to_metal.py; cat tests/strassen.metal) | /private/tmp/tpow-metal-strassen
# Negative control, expected to fail at layer 1, group 0
(python3 tests/to_metal.py; sed 's/a.carry \* b.folded/a.carry * b.low/' tests/strassen.metal) | /private/tmp/tpow-metal-strassen
```

All 262,144 signed nine-bit pairs and 128 masks passed. Both host builds
agreed. The Metal harness used translated CUDA model expansion plus a
handwritten test kernel. All 1,835,008 hidden INT32 sums matched direct
multiplication. Both readers matched the seven reference digests starting
at 0, 2^40−1 and 2^59−3 with counts 1, 3 and 3. Removing half of the
double carry failed as expected. No CUDA execution or timing comparison.
