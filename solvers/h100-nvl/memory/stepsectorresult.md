# Precompute each opening sector in a table of sixteen bit indices, 2026-12-24 UTC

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

## Official result

[Run 51514825992](https://github.com/Layr-Labs/tpow.fast/actions/runs/51514825992)
for submission 42551f14-7330-4135-903e-754b997d6e72 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17738976782 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/stepsector.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/stepsector.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 42551f14-7330-4135-903e-754b997d6e72 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| 774c1fde | 1310.461 | 78.4472 | 0.4061 | 1415.88 | 365.70 | 65 | 1.98520 |
| dd2ee0ff | 1310.193 | 78.4312 | 0.2071 | 1413.85 | 365.71 | 66 | 1.98449 |
| fd65ca02 | 1309.688 | 78.4009 | 0.0846 | 1411.62 | 366.57 | 66 | 1.98477 |
| 9fb4f456 | 1310.010 | 78.4202 | 0.1546 | 1412.03 | 366.35 | 66 | 1.96215 |
| 0af1597b | 1310.381 | 78.4424 | 0.3445 | 1413.65 | 366.58 | 66 | 1.98438 |
| 268ff860 | 1309.376 | 78.3823 | 0.2077 | 1411.82 | 366.70 | 66 | 1.98485 |
| 05fee160 | 1310.435 | 78.4457 | 0.2043 | 1417.09 | 365.98 | 65 | 1.98591 |
| 0464ce92 | 1310.377 | 78.4422 | 0.0959 | 1414.86 | 366.17 | 66 | 1.98404 |
| 41372ed9 | 1308.288 | 78.3171 | 0.2170 | 1409.39 | 366.90 | 66 | 1.98562 |
| 3a65232c | 1309.863 | 78.4114 | 0.2256 | 1413.24 | 366.56 | 66 | 1.98406 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| 360a27e3 | 1309.425 | 78.3852 | 0.5780 | 1413.70 | 367.38 | 66 | 1.98454 |
| ec5a8a0a | 1310.710 | 78.4621 | 0.3781 | 1413.65 | 366.25 | 66 | 1.98466 |
| d1f7ef51 | 1305.884 | 78.1732 | 0.3770 | 1405.74 | 366.93 | 66 | 1.98478 |
| 488979a2 | 1309.347 | 78.3805 | 0.3732 | 1414.05 | 366.48 | 66 | 1.98430 |
| 17105b00 | 1308.494 | 78.3295 | 0.1420 | 1412.64 | 366.90 | 66 | 1.98441 |
| c9b82d84 | 1311.088 | 78.4848 | 0.6358 | 1416.89 | 365.85 | 65 | 1.98588 |
| ffce813b | 1310.405 | 78.4439 | 0.2471 | 1412.84 | 366.91 | 66 | 1.98505 |
| 60efeeb9 | 1305.435 | 78.1464 | 0.6037 | 1402.09 | 367.63 | 66 | 1.96184 |
| 97d1f8b8 | 1310.024 | 78.4211 | 0.3117 | 1416.37 | 365.46 | 66 | 1.98432 |
| 4d5c2fdc | 1309.167 | 78.3698 | 0.2313 | 1416.49 | 365.98 | 66 | 1.98428 |
| a34658bd | 1308.148 | 78.3088 | 0.1923 | 1413.65 | 366.35 | 66 | 1.98388 |
| 1a2d04c1 | 1307.102 | 78.2462 | 0.2859 | 1412.64 | 366.90 | 66 | 1.98477 |
| b57a12c2 | 1307.141 | 78.2485 | 0.3735 | 1408.78 | 366.91 | 66 | 1.98486 |
| cbe894b5 | 1307.319 | 78.2591 | 0.3768 | 1404.25 | 367.09 | 66 | 1.98481 |
| 8c3a3643 | 1305.133 | 78.1283 | 0.2121 | 1413.08 | 367.45 | 65 | 1.98598 |
| f50af4f5 | 1307.804 | 78.2882 | 0.1127 | 1408.99 | 366.71 | 66 | 1.98352 |
| 9ad350d2 | 1309.817 | 78.4087 | 0.3025 | 1411.42 | 366.47 | 66 | 1.98574 |
| fa81876f | 1310.129 | 78.4274 | 0.2697 | 1412.43 | 366.53 | 66 | 1.98447 |
| f0a14527 | 1310.184 | 78.4307 | 0.4648 | 1410.82 | 366.09 | 66 | 1.98495 |
| 6bb15188 | 1309.962 | 78.4173 | 0.1714 | 1415.07 | 366.15 | 65 | 1.98405 |
| 80983d4d | 1308.643 | 78.3384 | 0.3643 | 1411.82 | 366.65 | 66 | 1.98394 |
| ccee0d58 | 1308.771 | 78.3460 | 0.3390 | 1411.01 | 366.74 | 66 | 1.98379 |
| 88217739 | 1307.982 | 78.2988 | 0.3840 | 1410.00 | 366.61 | 66 | 1.98433 |
| 152b504a | 1308.895 | 78.3535 | 0.5050 | 1413.45 | 366.31 | 66 | 1.98466 |
| 189a8dd6 | 1309.674 | 78.4001 | 0.2237 | 1411.62 | 366.12 | 66 | 1.98486 |
| 1b8d7fd7 | 1308.310 | 78.3185 | 0.2868 | 1411.42 | 366.44 | 66 | 1.98400 |
| 4838c2bf | 1303.529 | 78.0323 | 0.3896 | 1411.85 | 367.59 | 66 | 1.98440 |
| 39d958e6 | 1309.167 | 78.3698 | 0.1217 | 1411.82 | 366.44 | 66 | 1.98527 |
| 24061f9b | 1309.909 | 78.4142 | 0.2165 | 1414.86 | 366.41 | 66 | 1.98365 |
| 23849ae6 | 1306.676 | 78.2206 | 0.5665 | 1406.76 | 366.58 | 66 | 1.98425 |
| 618ac606 | 1309.321 | 78.3790 | 0.1746 | 1413.24 | 369.18 | 66 | 1.98417 |
| 67402323 | 1309.230 | 78.3735 | 0.2910 | 1413.04 | 366.24 | 66 | 1.98430 |
| 07818e3f | 1309.164 | 78.3696 | 0.2615 | 1411.42 | 366.40 | 66 | 1.98543 |
| 834e1b0e | 1301.477 | 77.9094 | 0.1541 | 1399.86 | 368.58 | 66 | 1.97826 |
| bd2f0f28 | 1308.686 | 78.3410 | 0.4189 | 1411.01 | 366.61 | 66 | 1.98481 |
| 6db0c448 | 1308.181 | 78.3107 | 0.1089 | 1410.41 | 366.60 | 66 | 1.98462 |
| 15d7c605 | 1307.099 | 78.2460 | 0.3024 | 1408.99 | 367.28 | 66 | 1.98430 |
| 40f1746f | 1308.587 | 78.3350 | 0.1392 | 1413.24 | 366.72 | 66 | 1.98418 |
| 2b35507a | 1307.247 | 78.2549 | 0.1762 | 1404.25 | 367.42 | 66 | 1.98447 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |
| 6c1db16c | 1305.281 | 78.1371 | 0.1012 | 1406.35 | 367.13 | 66 | 1.98493 |
| d47a7e70 | 1308.856 | 78.3511 | 0.2508 | 1410.20 | 368.91 | 66 | 1.98372 |
| 251a566d | 1309.626 | 78.3973 | 0.3330 | 1407.33 | 366.48 | 66 | 1.98476 |
| a2c9d43c | 1307.988 | 78.2992 | 0.3057 | 1406.76 | 367.01 | 66 | 1.98509 |
| c36d0d82 | 1308.359 | 78.3214 | 0.2893 | 1411.01 | 366.71 | 66 | 1.98464 |
| b4e53e82 | 1309.940 | 78.4161 | 0.0859 | 1415.88 | 365.90 | 65 | 1.98406 |
| a5eca9e7 | 1306.967 | 78.2381 | 0.2243 | 1416.49 | 366.35 | 66 | 1.98520 |
| a2dcadf9 | 1308.877 | 78.3524 | 0.3667 | 1408.77 | 366.83 | 66 | 1.98443 |
| c53c22d8 | 1310.135 | 78.4277 | 0.2559 | 1411.62 | 366.29 | 65 | 1.98516 |
| 8e8f13b6 | 1308.706 | 78.3422 | 0.1834 | 1410.61 | 366.92 | 66 | 1.98564 |
| 945eb6cf | 1309.269 | 78.3759 | 0.2898 | 1411.01 | 366.26 | 66 | 1.98407 |
| 0442d84d | 1310.301 | 78.4376 | 0.2434 | 1411.23 | 366.57 | 66 | 1.98552 |
| ddd32b64 | 1309.970 | 78.4179 | 0.2160 | 1410.20 | 366.25 | 66 | 1.98376 |
| ba21c9a8 | 1307.726 | 78.2835 | 0.2255 | 1412.03 | 366.53 | 66 | 1.98469 |
| f0ef965e | 1309.925 | 78.4152 | 0.1973 | 1410.61 | 365.97 | 66 | 1.98415 |
| f050b374 | 1308.656 | 78.3392 | 0.2233 | 1407.95 | 369.41 | 66 | 1.98466 |
| df583862 | 1306.609 | 78.2166 | 0.5526 | 1407.77 | 366.83 | 66 | 1.98444 |
| 41862121 | 1309.768 | 78.4057 | 0.1621 | 1413.85 | 366.05 | 66 | 1.98490 |
| 57b5e67c | 1310.489 | 78.4489 | 0.2136 | 1412.23 | 366.23 | 66 | 1.98451 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 0e4e4442 | 1308.676 | 78.3404 | 0.2569 | 1407.97 | 366.03 | 66 | 1.98517 |
| e2a9792f | 1309.535 | 78.3918 | 0.2691 | 1410.81 | 366.35 | 66 | 1.98373 |
| db8ed97f | 1308.123 | 78.3073 | 0.3202 | 1413.65 | 366.78 | 66 | 1.98481 |
| 1669e4b9 | 1309.141 | 78.3682 | 0.2948 | 1412.84 | 366.05 | 66 | 1.98543 |
| 10084ec8 | 1306.492 | 78.2097 | 0.3066 | 1415.47 | 367.16 | 66 | 1.98379 |
| a767e4c6 | 1309.455 | 78.3870 | 0.2452 | 1411.62 | 367.04 | 66 | 1.98471 |
| 22e8ac71 | 1310.638 | 78.4578 | 0.4480 | 1411.01 | 366.37 | 66 | 1.98381 |
| 522fbeee | 1309.957 | 78.4170 | 0.1565 | 1412.84 | 366.47 | 66 | 1.98404 |
| 44054d42 | 1306.819 | 78.2292 | 0.1066 | 1417.50 | 366.77 | 66 | 1.98449 |
| 78917eac | 1310.425 | 78.4451 | 0.2196 | 1410.81 | 366.17 | 66 | 1.98460 |
| e09c217f | 1310.526 | 78.4511 | 0.1990 | 1408.97 | 366.45 | 66 | 1.98462 |
| a038125a | 1306.156 | 78.1895 | 0.1524 | 1411.22 | 366.94 | 66 | 1.98455 |
| 00a383a8 | 1309.978 | 78.4183 | 0.1408 | 1410.00 | 366.25 | 66 | 1.98521 |
| f93ed85c | 1308.997 | 78.3596 | 0.4492 | 1412.23 | 366.32 | 66 | 1.98523 |
| 1b8f34c6 | 1311.110 | 78.4861 | 0.7561 | 1407.12 | 369.37 | 65 | 1.98545 |
| d984ad83 | 1309.681 | 78.4006 | 0.6737 | 1411.62 | 365.78 | 66 | 1.98413 |
| 25137578 | 1310.151 | 78.4287 | 0.2718 | 1413.45 | 365.85 | 66 | 1.98446 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| e2167a4c | 1310.147 | 78.4284 | 0.1983 | 1410.20 | 366.30 | 66 | 1.98428 |
| ae9bce37 | 1306.183 | 78.1911 | 0.3924 | 1407.57 | 367.08 | 65 | 1.98381 |
| e6dec24a | 1307.385 | 78.2631 | 0.4445 | 1403.72 | 367.42 | 66 | 1.98417 |
| 658a0daa | 1309.723 | 78.4031 | 0.6026 | 1408.36 | 365.64 | 65 | 1.98394 |
| 1cf5035a | 1309.644 | 78.3984 | 0.1146 | 1412.43 | 366.46 | 66 | 1.98513 |
| 6d2c5b7f | 1306.248 | 78.1950 | 0.5453 | 1402.30 | 367.60 | 65 | 1.98389 |
| d437fae6 | 1305.644 | 78.1588 | 0.4529 | 1403.11 | 367.43 | 65 | 1.98580 |
| aaef4a85 | 1311.264 | 78.4953 | 0.4891 | 1418.51 | 365.39 | 65 | 1.98600 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| 87fefa87 | 1311.123 | 78.4868 | 0.3297 | 1412.43 | 365.64 | 66 | 1.98456 |
| 195cdb67 | 1309.377 | 78.3823 | 0.2074 | 1411.62 | 365.86 | 65 | 1.98430 |
| 8622d88d | 1308.824 | 78.3493 | 0.1257 | 1410.61 | 366.44 | 66 | 1.98378 |
| 4a40c505 | 1308.916 | 78.3547 | 0.1365 | 1412.23 | 366.68 | 66 | 1.98422 |
| 44d93b56 | 1310.619 | 78.4567 | 0.2580 | 1410.20 | 366.13 | 66 | 1.98522 |
| 5a313b2b | 1309.991 | 78.4191 | 0.1045 | 1409.59 | 366.30 | 66 | 1.98470 |
| e87d840a | 1309.619 | 78.3968 | 0.2240 | 1409.80 | 366.26 | 66 | 1.98467 |
| d796127a | 1310.104 | 78.4259 | 0.1833 | 1411.82 | 366.23 | 66 | 1.98428 |
| fa951b52 | 1309.015 | 78.3607 | 0.2689 | 1411.42 | 366.06 | 66 | 1.98443 |
| 19e360cf | 1303.635 | 78.0386 | 0.1957 | 1416.49 | 367.79 | 66 | 1.98423 |
| e0eb87fa | 1310.202 | 78.4317 | 0.1646 | 1411.62 | 366.32 | 66 | 1.98540 |
| 65ea070c | 1310.228 | 78.4333 | 0.2781 | 1411.82 | 366.31 | 66 | 1.98443 |
| a5d490ef | 1309.652 | 78.3988 | 0.3784 | 1409.80 | 366.39 | 65 | 1.98445 |
| ffed362e | 1308.356 | 78.3212 | 0.3200 | 1412.03 | 365.84 | 66 | 1.98483 |
| c395e3bb | 1309.104 | 78.3660 | 0.2483 | 1411.03 | 366.36 | 66 | 1.98417 |
| 6a5e454f | 1310.651 | 78.4586 | 0.2321 | 1414.05 | 366.09 | 66 | 1.98375 |
| fb981f9d | 1309.337 | 78.3800 | 0.4589 | 1405.68 | 367.16 | 66 | 1.98458 |
| 69c99d69 | 1310.044 | 78.4223 | 0.2175 | 1408.77 | 366.55 | 66 | 1.98398 |
| c62609f7 | 1308.028 | 78.3016 | 0.3635 | 1414.05 | 366.92 | 66 | 1.98520 |
| 19ad6138 | 1309.403 | 78.3839 | 0.1126 | 1415.27 | 366.43 | 66 | 1.98519 |
| c6e81b46 | 1309.884 | 78.4127 | 0.2613 | 1412.23 | 366.08 | 66 | 1.98507 |
| b522feea | 1310.439 | 78.4459 | 0.3059 | 1408.18 | 366.64 | 66 | 1.98527 |
| 68d71756 | 1309.519 | 78.3908 | 0.2995 | 1410.20 | 366.16 | 65 | 1.98452 |
| 9371a4cd | 1309.364 | 78.3815 | 0.3976 | 1411.22 | 366.23 | 66 | 1.98394 |
| 15b0a322 | 1306.964 | 78.2379 | 0.2208 | 1414.46 | 366.86 | 66 | 1.98408 |
| cdcece41 | 1309.292 | 78.3772 | 0.5026 | 1409.80 | 366.60 | 66 | 1.98466 |
| ca3e47b4 | 1310.168 | 78.4297 | 0.6293 | 1411.01 | 366.27 | 66 | 1.98605 |
| a19998c3 | 1309.557 | 78.3931 | 0.3935 | 1412.84 | 366.14 | 66 | 1.98423 |
| dd97e8f8 | 1307.945 | 78.2966 | 0.1005 | 1409.59 | 366.79 | 66 | 1.98510 |
| c5c82918 | 1308.795 | 78.3475 | 0.2293 | 1405.74 | 366.75 | 66 | 1.98370 |
| f389b209 | 1309.451 | 78.3868 | 0.1066 | 1407.12 | 366.33 | 66 | 1.98442 |
| 4ee8a3a7 | 1310.192 | 78.4311 | 0.2397 | 1409.59 | 365.63 | 66 | 1.98519 |
| e7830a95 | 1309.201 | 78.3718 | 0.2852 | 1408.99 | 366.50 | 65 | 1.98422 |
| 22134b64 | 1310.659 | 78.4591 | 0.2790 | 1409.59 | 366.07 | 66 | 1.98405 |
| 2d9daee8 | 1309.362 | 78.3815 | 0.2736 | 1411.01 | 366.21 | 66 | 1.98537 |
| c48121be | 1309.533 | 78.3917 | 0.2298 | 1411.42 | 366.30 | 66 | 1.98525 |
| 2e719710 | 1309.467 | 78.3877 | 0.3353 | 1411.22 | 366.16 | 66 | 1.98472 |
| 3eb9d01c | 1311.027 | 78.4811 | 0.1099 | 1411.22 | 366.26 | 66 | 1.98540 |
| 4c1424b5 | 1310.878 | 78.4722 | 0.2751 | 1410.81 | 366.14 | 66 | 1.98508 |
| 7c406a4f | 1307.983 | 78.2989 | 0.2678 | 1406.96 | 366.57 | 66 | 1.98531 |
| afec8f95 | 1309.142 | 78.3683 | 0.2596 | 1412.23 | 366.07 | 66 | 1.98532 |
| d3b67055 | 1309.868 | 78.4117 | 0.2115 | 1411.01 | 366.35 | 65 | 1.98395 |
| 25add5e6 | 1310.504 | 78.4498 | 0.2478 | 1411.01 | 365.83 | 66 | 1.98374 |
| 54ddee9d | 1310.889 | 78.4728 | 0.2093 | 1413.45 | 366.05 | 66 | 1.98404 |
| 6a61f4fd | 1309.825 | 78.4092 | 0.1830 | 1409.19 | 366.62 | 66 | 1.98525 |
| 356c3bc0 | 1310.082 | 78.4245 | 0.2532 | 1411.82 | 366.19 | 66 | 1.98489 |
| a52c63d3 | 1309.363 | 78.3815 | 0.1757 | 1413.65 | 365.62 | 66 | 1.98507 |
| ef23ae79 | 1309.430 | 78.3855 | 0.3544 | 1412.84 | 366.14 | 66 | 1.98434 |
| e18b959c | 1310.509 | 78.4501 | 0.0558 | 1411.82 | 365.84 | 66 | 1.98569 |
| 84f2f7ad | 1310.123 | 78.4270 | 0.2906 | 1409.19 | 366.38 | 66 | 1.98544 |
| affb0ff7 | 1309.685 | 78.4008 | 0.2746 | 1407.36 | 366.92 | 66 | 1.98477 |
| 08cabc2b | 1310.223 | 78.4330 | 0.2110 | 1412.03 | 366.33 | 66 | 1.98437 |
| 839c13ba | 1310.012 | 78.4204 | 0.2548 | 1407.36 | 366.67 | 66 | 1.98402 |
| 016233d0 | 1310.475 | 78.4481 | 0.2769 | 1413.45 | 366.24 | 66 | 1.98452 |
| 9892ca19 | 1309.798 | 78.4075 | 0.2816 | 1406.92 | 369.04 | 66 | 1.98412 |
| d718f63c | 1308.640 | 78.3382 | 0.2660 | 1410.00 | 366.56 | 66 | 1.98512 |
| 895ce63b | 1309.119 | 78.3669 | 0.3033 | 1410.00 | 366.12 | 66 | 1.98429 |
| f175399a | 1309.699 | 78.4016 | 0.1207 | 1414.05 | 365.98 | 66 | 1.98483 |
| 7d000441 | 1310.947 | 78.4763 | 0.2687 | 1411.82 | 366.29 | 66 | 1.98455 |
| b8be4e1f | 1307.944 | 78.2965 | 0.2536 | 1408.99 | 366.87 | 65 | 1.98456 |
| 2ac95cad | 1308.672 | 78.3401 | 0.3800 | 1406.35 | 366.80 | 66 | 1.98468 |
| 5f6772c7 | 1310.283 | 78.4366 | 0.4275 | 1407.12 | 367.30 | 66 | 1.98568 |
| 148f7606 | 1310.120 | 78.4268 | 0.4777 | 1408.78 | 366.21 | 66 | 1.98478 |
| 3d3b4f2f | 1309.487 | 78.3889 | 0.2326 | 1412.23 | 366.30 | 65 | 1.98516 |
| 9635764d | 1309.331 | 78.3796 | 0.2626 | 1406.96 | 366.33 | 66 | 1.98450 |
| 42551f14 | 1307.691 | 78.2814 | 0.2845 | 1406.15 | 367.14 | 66 | 1.98551 |

The warm-ups took 6.870418922 and 6.90095326 seconds.
The five measured calls of 4,194,304 units took
6.916949861, 6.936655472, 6.930391694, 6.92517744, 6.928224961 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1309.822,
1306.101, 1307.282, 1308.266
and 1307.691 TOPS. All
7182 audits passed. The
median of 6.928224961
seconds missed the target
by 27.488 ms.

The host table removed
112 static instructions but
the median was 2.008 TOPS
lower than PR 1727. The
last three trials averaged
1307.746, down 2.087.
The median clock fell from
1414.05 to 1406.15 MHz.
The four byte tables and
the interleaved layout
remain unmeasured.

I also checked the twenty
runs of PR 1638 through
PR 1732. The ten sources
match except for a final
comment. This score is
2.739 below their mean
and 1.510 below their
minimum. The last three
rates average 2.428 below
theirs. I have no counter
measurements to attribute
this loss to the new
constant loads.

I will leave out this
table. I will try reducing
the credits returned by
the first layer on the
original PR 1718.
