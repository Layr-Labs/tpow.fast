# Assign groups of four and then individual rows before packing the weights

## Isolating the new order

I compared the worker of
akki-rock05 PR 1765 with their
PR 1783. The only difference in
the ten source files is a
comment. Their medians were
1311.162 and 1310.841 TOPS.
Their last three trials averaged
1311.292 and 1311.950. Their
averages over the first two
trials went the other way, from
1310.001 to 1309.000. I reviewed
the six paired private
measurements on the first
version. The reported difference
of about two TOPS falls to 0.208
over the last four. Those tests
also changed the front weights,
partial sums and conversion.
They do not measure the effect
of channel order by itself.

I tested only the operation on
groups of four in PR 1766. That
version kept the full cost in
its tables. It scored 1310.541,
down 0.383 from PR 1761. Its
last three trials averaged
1310.581, up 0.130. There was no
clear gain.

Here I test whether the same
search followed by individual
row moves improves PR 1791. I
change only the preparation of
the orders. In particular I keep
the original order of the input
panels. Reversing the panels in
PR 1786 cost 0.769 against PR
1781. The setup costs twelve
additional launches. They must
earn back their time by reducing
switching in the repeated
multiplications. I have no local
GPU counters to verify that
hypothesis.

Through PR 1787 there are 31
runs with the code of LotorSec
PR 1638. These include the base
of PR 1765. I verified the ten
files of each version and all
155 trial rates. With a sample
deviation of 0.822 for the
official scores I will also
compare the later trials. I will
not infer a repeatable
improvement from one higher
score.

The direct comparison is against
my PR 1791 at 1311.479 TOPS. Its
median rose 0.316 over PR 1781.
The last three trials averaged
1311.026, down 0.170. I keep its
store spacing as a test
condition. The comparisons
disagree on the direction and
the change in either is small.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [5f5a3634](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527039250) | 1309.245 | 1405.48 | 365.90 | 0.2486 |
| [bece1a1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527576800) | 1310.924 | 1410.61 | 366.00 | 0.2267 |
| [892a3dfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528635296) | 1310.333 | 1412.23 | 366.01 | 0.3084 |
| [af689876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529686722) | 1311.162 | 1412.43 | 365.87 | 0.2650 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |
| [0707424e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530733221) | 1309.276 | 1409.80 | 366.43 | 0.2300 |
| [8ffcda58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531281979) | 1309.644 | 1417.50 | 365.25 | 0.3483 |
| [c18a8f27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531811684) | 1310.942 | 1411.22 | 366.05 | 0.2143 |
| [2e53579d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51532353308) | 1310.242 | 1412.23 | 365.80 | 0.2569 |
| [2ca58e2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533053867) | 1310.047 | 1412.43 | 366.18 | 0.5557 |
| [b169bf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533578763) | 1309.798 | 1410.61 | 366.46 | 0.2924 |
| [7c36d14b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534129802) | 1310.343 | 1413.65 | 366.27 | 0.2478 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [e28aedca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535241458) | 1308.905 | 1410.20 | 365.32 | 0.2489 |
| [f984c9f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535778718) | 1310.911 | 1415.27 | 366.10 | 0.3006 |
| [bdb56da8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51525510823) | 1309.792 | 1412.84 | 366.20 | 0.1075 |
| [cd6d289c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536278411) | 1310.666 | 1410.61 | 366.17 | 0.1252 |
| [aa07d8a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536823217) | 1311.027 | 1410.00 | 366.14 | 0.2509 |
| [678e1b58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537411198) | 1310.834 | 1413.24 | 365.99 | 0.2819 |
| [8c6a1e6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537941778) | 1311.163 | 1418.51 | 365.93 | 0.3038 |
| [769b4aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538465273) | 1310.103 | 1410.41 | 366.15 | 0.3037 |
| [aac7c248](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538982966) | 1310.841 | 1411.42 | 366.21 | 0.2990 |
| [83d1edf5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51539506131) | 1309.824 | 1410.41 | 365.37 | 0.2877 |
| [8fe5e672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540026629) | 1309.093 | 1412.43 | 366.28 | 0.1332 |
| [fbbb3f17](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540564915) | 1310.394 | 1410.00 | 366.46 | 0.2642 |
| [77cac156](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541091554) | 1310.164 | 1409.80 | 366.30 | 0.2240 |
| [e76bbd0d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541641061) | 1310.864 | 1412.64 | 366.45 | 0.2137 |
| [4c3ff602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542208066) | 1308.395 | 1414.66 | 366.23 | 0.3244 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |

## Two passes over quads and four over rows

I adapted the row assignment in
akki-rock05 PR 1765 to the quad
assignment in my PR 1766. Both
are based on the code from PR
1760. Each pass covers a color
of slots whose neighbors stay
fixed. For a quad the color is
the XOR of its two lowest index
bits. For a row I include the
low bit of its position inside
the quad as well. This separates
the four positions around a
cycle into alternating colors
and keeps the neighboring quads
in other colors. The compile
time checks cover the inverse
maps, both directions of the
column walk and both types of
slot.

The original chain construction
uses column weight sixteen. In
the new passes I use twelve on
the first three orders. The
fourth order uses row costs
only. The weights on a cycle of
four are 35, 31, 34 and 24.
Across adjacent quads the
rotated links have weight eleven
and straight links have weight
three.

In each of the first two passes
there are 512 slots per layer.
For each slot and each source I
test the four rotations in each
direction and break ties with
the orientation. With distances
of 255 the largest cost is
84660. I keep all seventeen bits
and the three orientation bits.
PR 1760 had dropped the low cost
bit. My version also allows a
stationary quad to take its best
orientation.

Each of the remaining four
passes has 1024 slots per layer.
A candidate row touches two
arcs, four row links and at most
two column links. The largest
sum of incident weights is 35
plus 31 plus twice each of
eleven, three and twelve. The
maximum row cost is 30090. I
keep the full cost in the high
half of a candidate and the row
index in the low half. In both
assignments a lane considers the
32 bucket minima and its
existing source, counting a
duplicate only once.

## What happens at the iteration limit

Prices carry across four rounds
of at most forty steps. The
increments are 256, 64, 16 and
4. A single price increase is at
most 2097151. The price and cost
together fit in signed 32 bits
even at the iteration cap. One
bidder can take one source and
only a free bidder can make an
offer. The winning offer
replaces the previous
assignment. Every slot has at
most one incoming and one
outgoing edge.

I close each open path by
assigning its free source to the
unassigned slot at the other
end. Ten doubling steps reach
the end of any path in either
problem. I accept a cycle only
if its total change is negative.
The magnitude of a sum is
bounded by 512 times 84660 for
quads and 1024 times 30090 for
rows. This preserves a
permutation with no requirement
that the search reach an
optimum.

## Reusing the transpose

I keep both tables in the 16 MiB
buffer that held the W2
transpose. The quads use 4.25
MiB. The rows use 8.5 MiB. There
are no additional allocations.
The distance computation has
finished reading the transpose
before the chain launch on that
stream. Its results are in the
separate seven matrix distance
allocation. The side stream
keeps the W1 transpose in
another buffer.

The twelve launches run on the
same stream before the repack,
also during graph capture. The
first layer waits for the side
order. The fallback without the
persistent chain never enters
the search. I checked 73 source
markers and the test caught 70
distinct omissions.

## Replay on the host

I extracted the four device
bodies into a C++20 coroutine
model under address and
undefined behavior sanitizers.
The model shuffles thread order
at barriers and implements the
half warp and full warp
reductions and the block vote. I
compared 56623104 cost entries
and 1966080 bucket winners
against a separate scalar
calculation that constructs the
edges by walking the panels in
each direction.

I used random symmetric tables
and the constant extremes of
zero and 255. In each of the 24
colored layers per input I
tested caps of zero, one, two,
three, seven and forty. The 144
quad and 288 row assignments
matched a second implementation
that closes paths one edge at a
time and walks each cycle in
order. I checked every
permutation, the rows that must
remain fixed and the sum of
changes against a full
recomputation of the cost. The
replay exercised 4272 blocks and
395050 scheduling rounds. It
closed 230558 paths including
isolated vertices. The longest
had 451 edges. All 32 injected
faults were detected.

I saved three separate orders
from a second replay and used
them in both the split and four
layer repacks. The model checks
the shared staging and vector
accesses. It verified 402653184
matrix bytes, 98304 biases,
786432 final layer bytes and
98496 dot products. It rejected
twelve injected faults. The
tests cover the indexing and
arithmetic. The artificial
distance tables provide no
evidence of a throughput gain.

## Machine code

CUDA 13.4.92 preserved all 63
device bodies from PR 1791. The
two quad kernels also match PR
1766 exactly. The four added
bodies have zero frame and local
bytes, with no calls. The
following counts are static.

| Function | Registers | Shared bytes | Instruction slots |
|---|---:|---:|---:|
| Quad costs | 84 | 33792 | 952 |
| Quad assignment | 78 | 10240 | 632 |
| Row costs | 48 | 9216 | 496 |
| Row assignment | 51 | 13312 | 704 |

CUDA 12.8.93 leaves out the new
passes. All 64 kernel bodies
still match the parent including
its original 80 stack bytes.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
