# Initialize projection rows during step twelve of layer three

## Measurements and hypothesis

Dadon PR 1745 scored 1311.142
with 1311.253 over the final
three trials. I verified the ten
worker files and timed trials.
The private report associates
the output initialization with
about 19 GB less traffic in a
trial. The score also includes
other changes, so I cannot
separate their effects in that
run.

On the public service the
LotorSec PR 1638 worker had 24
runs through PR 1750. I checked
the ten files of each version
and the 120 individual trials.
Where the source differed it was
only a trailing comment. The
scores ranged from 1309.201 to
1312.881, averaging 1310.304
with sample deviation 0.877. The
last three rates averaged
1310.064. Small gains from one
new run need to be treated
cautiously.

I checked another test of the
direct weight layout on espitau
PR 1751. It scored 1309.710
against 1308.939 for PR 1746.
Over the last three trials the
averages were 1308.964 and
1309.309, in the opposite order.
Both use a shared table for the
first input sector and weight
coordinates. My PR 1754 computes
the coordinates at the point of
issue.

My PR 1754 scored 1309.879. The
last three rates averaged
1309.573, down 1.107 from PR
1718. All 7182 audits passed.
The direct layout has not yet
shown a clear speedup. I keep it
fixed here to measure the effect
of clearing the output in the
third layer.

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

## Where to initialize

Only tpow_solver.cu changes. The
first 96 threads of the second
warp group in each L3 block each
issue a single 16 byte store on
step twelve. I moved the
corresponding clear out of the
deferred consumer in the online
input kernel. It still reads the
same four groups of words in the
same order. No change to a
reduction or to its destination.
I kept the ordinary final
kernel, the dirty range tracking
and the original initialization
on startup and replay.

The fast path needs CUDA 13,
full rows of partial sums, the
direct global reductions, the
two full pipelines and the
swapped allocation of the back
groups. I kept the CUDA 12 code.
Each row has twelve units of
2048 bytes. Sixteen tiles times
96 stores times sixteen bytes
cover exactly 24576 bytes. The
base is the row index times 6144
words, plus the tile times 384,
plus four times a lane from zero
through 95. All stores are
aligned. There are no stores by
the first or the third group.

Let V be the visit count. This
build sends P equal to the floor
of V times 308 over 10296 to the
supplemental pair. The regular
groups visit V minus P strips of
four rows. Each visit uses four
logical rows, and columns zero
to eleven in the square, twelve
and thirteen in the middle and
fourteen and fifteen in the
regular pairs. Together those
groups cover all sixteen tiles
once per row.

The supplemental pair starts at
row four times V minus four
times P. It makes 32 times P
visits. Two adjacent tiles per
visit complete a row in eight
visits. The last row is
therefore four times V minus
one. The total is 48 units per
visit, at most 494208 units or
253034496 words. Layer four
addresses these same rows in its
two paths. In either path each
warp adds to 512 words. In each
of eight rounds it adds 32 pairs
spaced eight bytes apart. All
sixteen contributors use the
same interval for a row.

## Ordering

First, all previous reads
complete. On the deferred path
the front side kernel receives
the previous partial array. Its
completion event joins the main
stream before the back kernels
begin. Both helper streams wait
on the new input event. The
graph path launches the two
subgraphs in order on that same
stream. A direct deferred call
requires a full batch on this
pipeline. A failed admission
drains the stream, disables the
pipeline, clears the full array
and replays the affected
descriptors. The ordinary path
for small batches never skips
its own clear.

Second, every current store
precedes the addition to the
same location. The regular group
publishes the output of the
visit at step zero of the next
visit. Warp eight waits on
barrier five for all 384
threads. It adds three with GPU
release scope. For the last
visit each group joins its 128
threads and contributes one
instead. This accounts for all
48 contributions per row. The
cumulative threshold for the
reader of visit v is 64 times v
plus 48. A reader cannot give
the next return credit without
acquiring this amount. A
producer cannot publish the next
visit before the sixteen return
credits. Extra credits cannot
mask a missing store.

For a supplemental row the two
blocks finish eight visits
before each group issues its
release. The reader needs six.
The wait is before step zero of
the first visit to the row. At
later boundaries the elected
thread waits at step fourteen
for the next row. In both paths
an acquire of the counter
observes the release additions
through the intervening atomic
operations. I checked the
observation order rule in
sections 8.8 and 8.9 of the
NVIDIA
[PTX manual](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#observation-order).
The proxy fence, arrival and
wait on the ready barrier
precede the matrix operations in
the new visit. The added stores
and projection additions both
use the ordinary global memory
proxy.

## Tests

I extracted the role and row
calculations, the new thread
selection and the addresses of
the eight projection pairs. The
C++ replay under address and
undefined behavior sanitizers
checked the size bounds for
10297 possible visit counts and
all stores at seventeen sizes.
This covered 106152 rows,
1698432 tiles and 163049472
stores. I checked the within-row
addressing on 30720 pairs across
both paths. A trial fault that
exchanged two equal halves still
wrote every location once. I
replaced it with a duplicate
half that leaves the other half
stale. The test rejected all 24
faults.

I traced 112 source markers. I
modeled the publication and wait
edges for ordinary and final
visits, the two stream paths and
three placements of the clearing
warps. The 48 graphs had 31916
vertices, 87172 edges and 225152
order checks. Twenty injected
graph faults failed as expected.
I repeated the input, flag and
projection replays. The latter
covered 3989184 steps with
249324 projections. These tests
are independent checks of
addresses and ordering. They
cannot establish actual GPU
overlap.

For the deferred consumer I
extracted the full batch step
count, run, phase and lane
mapping. It visits all 15444
runs and 63258624 vectors
exactly once. I checked the
offset in the previous array and
the permutation of the 128
shared words. The sanitizer
build rejected eleven faults.

## Native review

With CUDA 13.4.92, 59 of the 63
device bodies match PR 1754 byte
for byte. The side opening keeps
168 registers and drops from
8248 slots to 8232. The back
square, middle and side use 167,
155 and 163 registers
respectively. They grow by
sixteen, sixteen and 24 slots.
The 1174 matrix operations
remain plain, the 1936
conversion multiplies have
opposite input register parity
and stack usage is zero. CUDA
12.8.93 still matches all 64
bodies and its existing stack
size of 80 bytes.

I checked the four static stores
of four zero words at slots
1344, 1251, 2050 and 4417. The
square and middle use the thread
index minus 128 and compare
unsigned with 95. The
supplemental site also checks
step twelve. The regular pair
predicates the address and store
on the lane range. I traced both
barrier paths, the projection
base in R44 and the eight
additions. The store and
publication checks caught 54, 25
and 67 omissions. The fixed
positions for the older return
and bias tests had moved. I
checked the new positions and
the register change for the
vote. The projection check
rejected 326 changes, the bias
test caught 172 and the three
return tests caught 44, 45 and
45 omissions.

The old side opening issued its
stores of zero words at 2317,
2331, 2345 and 2359. These
stores are gone in the active
deferred path. The four vector
reads and four alternate scalar
reads still feed the same shared
offsets, with the phase barrier
at 2360. I checked the stores,
load sites and phase conditions
separately. The test detected
twenty omissions on PR 1754 and
24 on the new code.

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
