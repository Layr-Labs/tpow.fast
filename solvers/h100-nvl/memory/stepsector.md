# Precompute each opening sector in a table of sixteen bit indices

## Evidence

I started from my PR 1727,
which scored 1309.699 TOPS.
The final three trials
averaged 1309.834. It kept
the sector pair of PR 1711
and the counter of PR 1718.
Both earlier runs scored
just over 1310.5. I verified
the worker files, all five
trials and 7182 audits for
each of these three runs.

Truemachinery used the
otherwise idle bias space
in PR 1722. At the start
of each square block, a warp
prepared 32 words with the
activation sectors for two
visit parities. The five
rates were 1309.748, 1308.720,
1312.059, 1310.012 and
1310.559 TOPS. That averages
1310.877 on the last three.

I can prepare those numbers
when the host assigns the
pages. This avoids shared
writes and a dependency
on the startup barrier for
this table. The tradeoff is that
constant memory use grows.

I compared the ten files
and timed trials of nineteen
runs of the worker of PR 1638,
allowing a terminal comment.
The range was 1309.201 to
1312.881. The average was
1310.447 with a sample
deviation of 0.925. Their
last three trials averaged
1310.158. Small differences
between single runs are
hard to interpret.

My PR 1731 tried two wide
requests on steps zero and
one. The median rose to
1310.283 TOPS but the last
three rates averaged only
1308.850. Here I keep four
narrow requests in every
step of the square and use
PR 1727 as the control.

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
| [4ef05503](https://github.com/Layr-Labs/tpow.fast/actions/runs/51003568918) | 1299.831 | 1403.72 | 368.38 | 0.6398 |
| [7a8e87fe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51162367884) | 1306.829 | 1411.42 | 366.62 | 0.2292 |
| [05fee160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399243961) | 1310.435 | 1417.09 | 365.98 | 0.2043 |
| [19fca1a3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51418076167) | 1309.703 | 1410.81 | 366.38 | 0.1772 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [78917eac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467941827) | 1310.425 | 1410.81 | 366.17 | 0.2196 |
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [00a383a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469537599) | 1309.978 | 1410.00 | 366.25 | 0.1408 |
| [1b8f34c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51471576423) | 1311.110 | 1407.12 | 369.37 | 0.7561 |
| [25137578](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472842457) | 1310.151 | 1413.45 | 365.85 | 0.2718 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [658a0daa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51476660020) | 1309.723 | 1408.36 | 365.64 | 0.6026 |
| [6d2c5b7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477871131) | 1306.248 | 1402.30 | 367.60 | 0.5453 |
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [e87d840a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51484617867) | 1309.619 | 1409.80 | 366.26 | 0.2240 |
| [65ea070c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487229603) | 1310.228 | 1411.82 | 366.31 | 0.2781 |
| [fb981f9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489999167) | 1309.337 | 1405.68 | 367.16 | 0.4589 |
| [19ad6138](https://github.com/Layr-Labs/tpow.fast/actions/runs/51491543319) | 1309.403 | 1415.27 | 366.43 | 0.1126 |
| [b522feea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51492653977) | 1310.439 | 1408.18 | 366.64 | 0.3059 |
| [15b0a322](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494188667) | 1306.964 | 1414.46 | 366.86 | 0.2208 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [ca3e47b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51495245508) | 1310.168 | 1411.01 | 366.27 | 0.6293 |
| [f389b209](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497271667) | 1309.451 | 1407.12 | 366.33 | 0.1066 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [e7830a95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498296834) | 1309.201 | 1408.99 | 366.50 | 0.2852 |
| [22134b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498834054) | 1310.659 | 1409.59 | 366.07 | 0.2790 |
| [2d9daee8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51499337671) | 1309.362 | 1411.01 | 366.21 | 0.2736 |
| [c48121be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51499855828) | 1309.533 | 1411.42 | 366.30 | 0.2298 |
| [2e719710](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500358688) | 1309.467 | 1411.22 | 366.16 | 0.3353 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [4c1424b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51501409177) | 1310.878 | 1410.81 | 366.14 | 0.2751 |
| [7c406a4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51501935702) | 1307.983 | 1406.96 | 366.57 | 0.2678 |
| [afec8f95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51502434546) | 1309.142 | 1412.23 | 366.07 | 0.2596 |
| [d3b67055](https://github.com/Layr-Labs/tpow.fast/actions/runs/51502930626) | 1309.868 | 1411.01 | 366.35 | 0.2115 |
| [25add5e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503433803) | 1310.504 | 1411.01 | 365.83 | 0.2478 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [6a61f4fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51504394043) | 1309.825 | 1409.19 | 366.62 | 0.1830 |
| [356c3bc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51504911251) | 1310.082 | 1411.82 | 366.19 | 0.2532 |
| [a52c63d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51505415415) | 1309.363 | 1413.65 | 365.62 | 0.1757 |
| [ef23ae79](https://github.com/Layr-Labs/tpow.fast/actions/runs/51505912340) | 1309.430 | 1412.84 | 366.14 | 0.3544 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [84f2f7ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506950441) | 1310.123 | 1409.19 | 366.38 | 0.2906 |
| [affb0ff7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51507452290) | 1309.685 | 1407.36 | 366.92 | 0.2746 |
| [08cabc2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51507925542) | 1310.223 | 1412.03 | 366.33 | 0.2110 |
| [839c13ba](https://github.com/Layr-Labs/tpow.fast/actions/runs/51508438477) | 1310.012 | 1407.36 | 366.67 | 0.2548 |
| [016233d0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51508937818) | 1310.475 | 1413.45 | 366.24 | 0.2769 |
| [9892ca19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51509433160) | 1309.798 | 1406.92 | 369.04 | 0.2816 |
| [d718f63c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51509932718) | 1308.640 | 1410.00 | 366.56 | 0.2660 |
| [895ce63b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51510433123) | 1309.119 | 1410.00 | 366.12 | 0.3033 |
| [f175399a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51510929011) | 1309.699 | 1414.05 | 365.98 | 0.1207 |
| [7d000441](https://github.com/Layr-Labs/tpow.fast/actions/runs/51511427357) | 1310.947 | 1411.82 | 366.29 | 0.2687 |
| [b8be4e1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51511910429) | 1307.944 | 1408.99 | 366.87 | 0.2536 |
| [2ac95cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51512396076) | 1308.672 | 1406.35 | 366.80 | 0.3800 |
| [5f6772c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51512883048) | 1310.283 | 1407.12 | 367.30 | 0.4275 |

## Table construction

Only tpow_solver.cu changes.
X1 and Y1 share seventeen
pages of two MiB. The host
already gets two arrays
from the chosen page order.
One has 16 panel pairs per
row group for X1. The other
has 22 for Y1. Two sets of
sixteen pairs share ten
positions.

In the square both layers
have four row groups and
four local columns. For
each of these sixteen roles
I put the sixteen sectors
for the even visit first,
then the sixteen for the
odd visit. The second layer
starts at entry 512. The
first layer uses pair t
on even visits. On odd ones
the panel would flip by 28
and the input producer
already flips by 24. That
is an XOR by two on the
pair number. In layer two
I use XOR by fourteen on
odd visits. The old ring
origin shifts by six pairs
for even visits. I verified
the choice against the
transfer function for both
directions of the turn.

Columns zero through three
add 0, 9, 256 and 265
sectors. Each reader takes
three sectors at stride
three. All 8704 sectors
are addressable with a
sixteen bit unsigned index.
I check the page count,
four sweeps and the use
of retained panels at
compile time. Setup returns
on failure to upload the
new table. Neither the
graph nor the order of the
loads changes. The other
two groups in layer two
still use two requests of
24 KiB. Each square still
uses four of 12 KiB.

## Address checks

I extracted the new table,
the existing placement code
and the request addresses
into a host replay. For
all 131072 page assignments
I checked 239075328 sector
positions and compared
134217728 entries to the
original address calculation.
I checked for aliasing and
for the same index on the
last pair of visits. In a
second test I checked all
10296 visits for six page
patterns, including 94887936
individual sector accesses.
The test caught 36 table
faults including each bit
of an address, each bit of
an index, swapped roles,
truncation and the two ends
of the table.

The Y1 replay checked
94371840 bytes of stores
and 283115520 bytes of
reads in 15360 requests.
It caught 32 faults. The
X1 replay checked 9216
requests over 36 visits.
Both used address and
undefined behavior sanitizers.

I checked all eighteen
static sites for the square
activation loads in the
CUDA 13 code. Each uses
a uniform sixteen bit load
into UR12. I checked the
other two coordinates, the
map address, the increments
and the carry. The output
sectors of PR 1711 load at
2104 and 2106 and combine
in UR22 at 2107. Its only
later use is at 2816. The
base address loads at 2808.
The two additions at 2823
and 2824 propagate both
carries. The checks caught
181 individual omissions.
My initial test expected
R6 as the result of the
XOR at 2821. I inspected
the next multiply and
corrected the test to R5.

## One word per row

I kept the counters of
PR 1727. On CUDA 13
the two input columns each
signal two rows when the
first half of an input is
ready. They do so on the
existing counter for output
of the first layer. Input
zero still uses its own
flags. The second half of
every input keeps the old
flags and the check at step
six of layer one. Returns
of input halves are unchanged.

Each input block already
joins the 256 writers after
the second sweep. When it
finishes the first half of a
later visit, threads zero and
one issue a release addition
of one to separate counters.
Each counter describes one
group of 192 rows. The
first warp of the first
layer checks the counter
with one scalar GPU acquire
on step fourteen. It fences
the asynchronous proxy and
signals the ready barrier.
Both conditions must hold
before this barrier opens.

## Why the count is unambiguous

Number visits from zero.
For visit v the start
threshold is 66v plus two
if a further visit exists.
The read threshold for
layer two is this value
plus 48. Each completed
nonfinal visit accounts for
two input signals, 48
output credits and sixteen
reader returns. The final
visit has no following input.

The start check admits both
input signals and every
previous reader return, in
any order. Consider the
first block to pass this
check. No output credit
of its visit can yet have
been added. The following
first half cannot be replaced
again until all 32 readers
return it after use. This
requires those readers to
pass the current start check
first. Hence there are no
later counts available to
hide a missing return.

After the start, every
nonfinal block adds three
only after its 384 threads
meet at the publication
barrier. Before all sixteen
blocks finish, at most 45
output credits have arrived.
Even allowing two early
input signals for the next
turn gives at most 47.
Layer two needs 48. It
cannot return anything until
it passes that check and
finishes the overlapping
prefix. On the final visit
the three warp groups publish
separately. There are no
future input signals then.
All 48 increments are needed.

All increments to this
word are aligned 32 bit
GPU release additions. The
acquires read the same word.
I checked the observation
order through intervening
atomic operations in sections
8.8 and 8.9 of the NVIDIA
[PTX manual](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#observation-order).
The stream clears these
words before the launches.
At 10296 visits the largest
count is 679534.

## Progress

The new step fourteen wait
can require the next first
half. Its writers can reuse
the old half after the
readers finish step seven.
They do not require the
step fifteen return of the
other half to fill this
first half. The previous
output is published on step
zero and the read prefix is
ten steps. Neither requires
the next first half to be
available first. I kept
the two separate return
paths and the arrival order
of the regular row releases.

## Checks

I checked both thresholds
at 53008956 pairs of visit
and count through 10296.
For each count I separately
tested the boundary visits
with all combinations of
previous returns and input
signals. I allowed either
column to signal early
while blocks publish their
results. This included
1574940 start checks and
1379511 read checks, of
which 504504 were final.
The test caught 28 faults.

I extracted the new producer
and waiting code into a
host replay. I substituted
recorders for the acquire,
fence, release and arrival.
The test covered 1320896
checks, 6830682 loads with
retries, 82472 input signals
and 660480 arrivals. It
caught 23 faults. The
separate test of the other
input flags and returns
covered 52862976 cases and
caught 35 faults. I checked
26121216 transfer steps
and 113246208 bytes of X1.
The X1 test caught 17 faults.
These tests ran with address
and undefined behavior
sanitizers.

Seven graphs with two
writers and both rows of
readers covered 22260 nodes,
39676 edges and 28828
required orderings. I
tested the exact source
order and the graphs with
57 omissions and 36 faults.
The compiled checks caught
86, 50 and 72 omissions in
the square, middle and side
paths. I checked the retry
addresses including those
that first reload a pointer.

I checked the producer
separately. I traced the
input sweep index, returns,
old flag address, new row
signal and two releases of
the source slot across
123552 iterations. Another
115 instruction omissions
were detected.

I checked the four compiled
conversion paths with 403,
409, 410 and 409 omissions,
and the guard on each with
142. The conversion model
tested 65536 cases and
caught 20 faults. The row
arrival checks caught 44,
45 and 45 omissions. The
projection and bias tests
caught 326 and 172 changes.

## Builds

In the CUDA 13.4.92 square,
slot 3142 multiplies the
visit by 66 and adds the
selected zero or two. The
acquire at 3145 feeds the
test at 3148. On failure it
retries at 3143. Success
fences at 3150 before the
arrival at 3151.

I compared all 64 bodies.
Fifty are identical to my
PR 1727. Thirteen differ
only by 240 constant offsets.
I checked each binary field
and the decoded operands.
All 202 loads and 38 moves
shift by 2048 bytes. The
square goes from 4048 to
3936 slots at 164 registers.
There is no stack frame.
I counted 1174 plain matrix
instructions and all 1936
conversion multiplies with
opposite source parity.
On CUDA 12.8.93 all 64
bodies match PR 1727.

I also compiled a four
byte table and swapped the
row and column order in
another build. Both gave
the same static length as
this one. Interleaving the
even and odd visits gave
4032 slots. I chose the
shorter code with the
smaller table. Wall time
depends on how much the
dependent constant load
costs in this loop.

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
