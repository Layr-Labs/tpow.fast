# Keep full quad costs and reuse the second transpose on PR 1761

## Measurement and hypothesis

PR 1760 reports paired private
measurements on an H100 NVL. Its
single quad sweep with column
weight twelve after the hot
allocations gained 1.33 TOPS.
Adding a sweep over single rows
gained 0.36 TOPS against the
baseline in another series. The
reported uncertainty on each
percentage is larger than the
corresponding gain. I am testing
a smaller independent change
with full precision in the
acceptance step. My hypothesis
is that the extra four launches
may pay for themselves if the
new order lowers switching in
the repeated matrix reads.

I checked the ten source files
in PR 1760 and the differences
against PR 1658. The source also
contains an inactive side pair
specialization. I took the two
quad kernels and their helpers
from the header and rewrote the
caller and storage. The new pass
applies only to the CUDA 13
joint order construction. I
leave both front and back
schedules unchanged from my
base.

Through PR 1755 the PR 1638
worker had 25 runs. I compared
the ten files of each version
and the 125 timed trials.
Changes in those files were
limited to trailing comments.
The medians ranged from 1309.201
to 1312.881 with a mean of
1310.292 and a sample deviation
of 0.860. The final three rates
averaged 1310.062. One run
cannot establish a small gain.

Yukon scored PR 1760 at 1309.245
with 1309.581 over its final
three trials. I verified the
five trial rates and all 7182
audits. The median was 1.047
below the 25 run mean above.
That is weak evidence for the
full version. The experiment
here removes the individual row
search, keeps the low cost bit
and reuses an existing buffer.

The base for this test is my PR
1761 at 1310.924 TOPS.
Initializing the output during
layer three gained 1.045 over PR
1754 by median and 0.877 by the
mean of the last three trials.
Both passed all 7182 audits. I
keep this initialization and the
two direct front matrices
unchanged.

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
| [7a8e87fe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51162367884) | 1306.829 | 1411.42 | 366.62 | 0.2292 |
| [19fca1a3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51418076167) | 1309.703 | 1410.81 | 366.38 | 0.1772 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [1b8f34c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51471576423) | 1311.110 | 1407.12 | 369.37 | 0.7561 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [658a0daa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51476660020) | 1309.723 | 1408.36 | 365.64 | 0.6026 |
| [6d2c5b7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477871131) | 1306.248 | 1402.30 | 367.60 | 0.5453 |
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [65ea070c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487229603) | 1310.228 | 1411.82 | 366.31 | 0.2781 |
| [fb981f9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489999167) | 1309.337 | 1405.68 | 367.16 | 0.4589 |
| [b522feea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51492653977) | 1310.439 | 1408.18 | 366.64 | 0.3059 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [ca3e47b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51495245508) | 1310.168 | 1411.01 | 366.27 | 0.6293 |
| [f389b209](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497271667) | 1309.451 | 1407.12 | 366.33 | 0.1066 |
| [e7830a95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498296834) | 1309.201 | 1408.99 | 366.50 | 0.2852 |
| [22134b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498834054) | 1310.659 | 1409.59 | 366.07 | 0.2790 |
| [4c1424b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51501409177) | 1310.878 | 1410.81 | 366.14 | 0.2751 |
| [25add5e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503433803) | 1310.504 | 1411.01 | 365.83 | 0.2478 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [6a61f4fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51504394043) | 1309.825 | 1409.19 | 366.62 | 0.1830 |
| [a52c63d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51505415415) | 1309.363 | 1413.65 | 365.62 | 0.1757 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [84f2f7ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506950441) | 1310.123 | 1409.19 | 366.38 | 0.2906 |
| [08cabc2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51507925542) | 1310.223 | 1412.03 | 366.33 | 0.2110 |
| [9892ca19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51509433160) | 1309.798 | 1406.92 | 369.04 | 0.2816 |
| [895ce63b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51510433123) | 1309.119 | 1410.00 | 366.12 | 0.3033 |
| [7d000441](https://github.com/Layr-Labs/tpow.fast/actions/runs/51511427357) | 1310.947 | 1411.82 | 366.29 | 0.2687 |
| [2ac95cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51512396076) | 1308.672 | 1406.35 | 366.80 | 0.3800 |
| [148f7606](https://github.com/Layr-Labs/tpow.fast/actions/runs/51513365824) | 1310.120 | 1408.78 | 366.21 | 0.4777 |
| [9635764d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51514346789) | 1309.331 | 1406.96 | 366.33 | 0.2626 |
| [30d52021](https://github.com/Layr-Labs/tpow.fast/actions/runs/51515321062) | 1309.898 | 1409.39 | 366.25 | 0.3698 |
| [bcba9ab7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51516362360) | 1308.401 | 1410.41 | 366.27 | 0.2847 |
| [c23931d9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51517367536) | 1309.396 | 1407.36 | 366.65 | 0.1976 |
| [2a331cc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51518354603) | 1309.069 | 1411.22 | 366.06 | 0.2543 |
| [2cd2317a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51518873175) | 1309.825 | 1410.81 | 366.60 | 0.2919 |
| [1989e050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519386201) | 1309.462 | 1406.15 | 366.86 | 0.3576 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [6184e040](https://github.com/Layr-Labs/tpow.fast/actions/runs/51520382082) | 1308.939 | 1411.82 | 366.02 | 0.2112 |
| [6aea894e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51520885128) | 1311.030 | 1410.41 | 365.66 | 0.2415 |
| [ab49bd83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51521393199) | 1310.687 | 1410.61 | 366.47 | 0.2636 |
| [cbb42400](https://github.com/Layr-Labs/tpow.fast/actions/runs/51521896611) | 1304.771 | 1413.85 | 367.39 | 0.1869 |
| [1d8b6df9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51522382239) | 1309.929 | 1406.76 | 366.45 | 0.1827 |
| [99e3226b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51522901581) | 1309.710 | 1408.38 | 366.23 | 0.1957 |
| [d34438a1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51523428157) | 1310.306 | 1407.36 | 365.94 | 0.3662 |
| [acb31f0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51523939602) | 1310.493 | 1411.62 | 366.06 | 0.3105 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [35df140d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524999701) | 1310.006 | 1409.59 | 366.45 | 0.2098 |
| [bdb56da8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51525510823) | 1309.792 | 1412.84 | 366.20 | 0.1075 |
| [ac0768bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51526025263) | 1309.952 | 1407.53 | 366.34 | 0.2408 |
| [4093ac63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51526535439) | 1310.240 | 1410.20 | 365.41 | 0.2237 |
| [5f5a3634](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527039250) | 1309.245 | 1405.48 | 365.90 | 0.2486 |
| [bece1a1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527576800) | 1310.924 | 1410.61 | 366.00 | 0.2267 |

## Two assignments before packing

I adapted the quad auction of
akki-rock05 PR 1760. My version
keeps just the two colors of
quads. It stores a full cost
with each orientation and uses
the storage of the second
transpose for both tables. There
is no single row pass. No
additional device allocation is
needed. The solver still builds
all four orders using the joint
chain with column weight
sixteen.

Each color has 512 slots per
layer. Its slot with index a is
at quad 2a plus the low bit of a
XOR the color. Both adjacent
quads along the chain, the
paired quad in the other half of
a column and the other endpoint
of each retained panel link are
in the other color. The two
directions of the panel walk are
checked at compile time. The
column cost uses weight twelve
for the first three orders. The
last order has only the row
cost.

I kept the arc weights 35, 31,
34 and 24, the rotated links of
weight eleven and the straight
links of weight three. For every
slot and every source in one
color I price the four rotations
in each direction. The lowest
three bits break ties by
orientation. Even with distances
of 255 the largest unshifted
score is 84660. It needs
seventeen bits. The PR 1760
version discards the low bit in
its cost table. I keep it
throughout the search and
acceptance test. Each of the 32
buckets holds the full cost and
a nine bit source index. The
maximum packed value fits easily
in an unsigned word.

Each of 512 threads looks at the
bucket winners and its own slot.
Equal bids are resolved by the
thread index. I retain four
rounds with increments 256, 64,
16 and 4 and at most forty steps
per round. Even an increment of
2097151 on every iteration would
leave the price and the largest
candidate sum within a signed
word. I make no claim of an
optimum. There can be incomplete
paths.

Each source has at most one
owner. A slot can make a bid
only if free. A successful offer
revokes any old assignment
before the next step. For each
free source, follow its outgoing
links to the unassigned slot and
give that slot the free source.
Paths cannot meet because
assignments are injective. Ten
doubling steps suffice for any
path of at most 512 vertices.
Cycle leaders accumulate signed
changes bounded in magnitude by
512 times 84660. I accept all
members of a cycle together only
when it reduces that sum. A
stationary quad can still choose
its best orientation. These
decisions preserve a bijection
even when no iterations run.

## Storage and stream order

The cost words occupy four MiB.
The bucket words add 256 KiB.
The second through fourth
transposes have already been
read by the distance kernel on
this stream when the chain
begins. Their column distances
occupy the last three matrices
in the seven matrix distance
allocation. Those matrices
remain live during both colors.
I reuse only the first 4.25 MiB
of the old second transpose. The
side stream uses the first
transpose at an independent
offset and has its own distance
table and workspace.

The two color passes run on the
same stream as the chain and the
repack, also during graph
capture. Each pass has a cost
launch with 32 blocks of 256
threads per layer, then one
auction block per layer. The
subsequent pack reads the
canonical matrices and the new
orders and overwrites the
transpose region. The first
layer waits for the side order.
The fallback that does not
launch the chain never uses this
scratch. I checked 64 source
markers and the check rejected
61 distinct omissions.

## Independent tests without a GPU

I extracted the device bodies
into a C++20 coroutine replay. A
host barrier suspends each lane.
The test changes the order of
lane execution between barriers.
It checks all masks in both
halves of each warp and uses a
separate reduction and block
vote. The replay exercised 912
blocks and 65936 scheduling
rounds including exits. I
checked 6291456 packed cost and
orientation words and 393216
bucket winners. An independent
scalar calculation built each
column path by visiting four
successive panels in forward or
reverse order. It checked the
full change in the objective
against the sum of local changes
after every color.

The reference auction follows
the free paths one edge at a
time, visits each cycle serially
and compares the resulting order
word for word. I ran it on
random symmetric distance tables
and on the two constant
extremes. The iteration caps
were zero, one, two, three,
seven and forty. The 144 auction
checks closed 44435 paths
including isolated vertices. The
largest open path had 67 links.
All sixteen cost, bucket and
ordering faults were caught.
These artificial tables test the
implementation. They do not
measure actual energy or predict
the speedup.

I also replayed the two packing
kernels with the shared staging
and vector memory operations
modeled in C++. The inputs used
three distinct sets of final
orders from the auction replay.
I tested both the split and four
layer launches. My initial
independent check grouped the
input columns into consecutive
strips of 32. The wire format
groups them by bits six and two.
I corrected that reference after
a mismatch and reran all cases.
The solver packing code is
unchanged. The address and
undefined behavior sanitizer
runs checked 402653184 matrix
bytes, 98304 biases, 786432
final layer bytes and 98496
complete dot products. The check
rejected twelve injected faults.

## Compiled kernels

CUDA 13.4.92 preserved all 63
original kernel bodies byte for
byte. The two new ones have 952
and 632 instruction slots. They
use 84 and 78 registers and
33792 and 10240 shared bytes
respectively. I found two warp
reductions in the cost pass and
two shared atomic sites in the
assignment pass. Both have zero
stack, zero local memory and no
calls. The CUDA 12.8.93 build
omits the extra passes. All 64
bodies match, with the original
80 stack bytes. This check
covers generated code and the
host replay covers indexing.
Only a run on the H100 NVL can
measure the extra launches
against any benefit from a
different channel order.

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
