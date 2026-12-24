# Align the two matrix groups and ring in 152 MiB on PR 1761

## Evidence and hypothesis

I checked the ten source files
of LotorSec PR 1713 and compared
them against PR 1693. It
combines prefetches of the
second matrix, a neutral
eviction hint on the third layer
input and a single allocation
with a gap between the packed
matrices and the ring. Dadon PR
1745 uses that placement in a
larger change with direct reads
of the two front matrices and an
earlier output clear. It scored
1311.142 TOPS.

I also checked all 28 source
files of espitau PR 1763 and PR
1757. The newer version gained
0.381 TOPS by official score and
0.820 by the average of the
final three trials. The median
clock rose from 1407.53 to
1412.23 MHz. It changed three
things together. My test
isolates the placement in a
different worker and keeps both
hint policies unchanged.

My PR 1761 initializes the
partials during the third layer.
It scored 1310.924 TOPS with
1310.451 over the last three
trials. Compared with PR 1754
the increases were 1.045 and
0.877. I keep both changes in
the following test.

Against the 26 runs with the PR
1638 worker through PR 1762, the
12 runs of PR 1713 through PR
1764 average 1309.699 compared
with 1310.249. Their mean rates
over the last three trials are
1309.969 and 1310.037. I matched
the ten worker files of each
version and checked the five
rates. The sample deviations of
their scores were 0.818 and
0.871. After matching PRs 1672
and 1693 and their repeats, I
paired each PR 1713 worker to
the nearest unused control
within four PR numbers in order
of submission number. I favored
the smaller number on a tie. In
the eleven pairs ending at PR
1762 the combined change won
five. The average difference was
minus 0.199 by score and minus
0.102 over the final three
rates. These jobs are not
randomized. The closer
comparison is still a reason to
isolate the allocation.

My PR 1766 scored 1310.541 with
a quad assignment between the
chain and the repack. The median
fell 0.383 versus PR 1761. The
last three rates averaged
1310.581, up 0.130. There is no
clear gain from the extra work.
I therefore test the allocation
on PR 1761 without the added
order pass.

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
| [6e92ff03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528099837) | 1309.171 | 1409.80 | 366.17 | 0.2222 |
| [892a3dfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528635296) | 1310.333 | 1412.23 | 366.01 | 0.3084 |
| [64216886](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529177399) | 1309.902 | 1413.04 | 365.92 | 0.2164 |
| [af689876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529686722) | 1311.162 | 1412.43 | 365.87 | 0.2650 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |

## One allocation with shared alignment space

The default path in CUDA 13
groups the two matrix
allocations and the activation
ring. The four original 4096 by
4096 byte matrices occupy 64 MiB
from the aligned start. Their
four packed counterparts begin
at 64 MiB and span another 64.
The ring begins at 128 MiB. The
two tensor maps each describe
two adjacent 16 MiB matrices, as
before. No pointer into the
packed region can point into the
ring.

In units of 2 MiB the three
offsets are 0, 32 and 64. The
last has the same remainder
modulo twelve as the 88 used in
PR 1713 and PR 1745. This is a
relative virtual offset. It does
not imply that two allocations
or two devices will choose the
same physical pages or cache
slices. The hypothesis is that a
more regular placement can
reduce conflicts. There is no
counter for conflict misses in
the public report. In particular
removing a hole has no direct
benefit in bytes transferred. It
can change the positions of
later allocations.

The original request for the
ring accounts for six MiB of Y1,
eight pages of X1 and two MiB
for rounding. My first version
kept the first pointer as
returned by the allocation and
aligned only X1. I checked the
separate compact allocation in
espitau PR 1763. It also chose
page 64, aligned the entire
group and fell back to the
original requests if the group
could not be allocated. I
adopted the aligned start and
fallback and reused the two MiB
of rounding space already
present. The requested size here
is 152 MiB, 48 MiB smaller than
a page 88 layout with the same
ring. No extra block for
alignment.

I keep the allocation address
and round up the raw pointer.
Since the ring offset and Y1
length are both multiples of two
MiB, the first X1 page is
already aligned. All the live
allocations end at most 150 MiB
after the aligned start. The
difference between the two
starting pointers is strictly
less than two MiB. The last X1
page therefore fits. The three
MiB of supplemental Y3 begin at
six MiB inside the ring after
the X1 readers finish. The
tensor map that spans these
activations covers nine MiB. The
unchanged admission code still
measures the X1 page locations.

The host attempts the group
allocation once at the first
hidden layer. If unsuccessful it
clears that allocation error and
uses the existing separate
weight, raw and ring requests
with their usual checks. If
cluster admission fails the
three regions remain disjoint.
The CUDA 12 build uses the
original separate allocations.
The solver does not pass any
interior pointer here to a
deallocator. It retains these
device buffers for the worker
lifetime.

## Host allocation test

I extracted the size constants,
first layer allocation, raw and
ring requests and X1 alignment
into a host C++ test. The test
substitutes integer addresses
and a mock allocator for CUDA.
It records allocation lengths,
requires distinct live ranges
and examines the four matrix
offsets, ring prefix and
endpoints. I checked both the
enabled and disabled branches
with the address and undefined
behavior sanitizers.

Each branch has 8192 possible
phases at 256 byte intervals
across a two MiB page. For each
phase I exercised cluster
admission on and off and all 64
failure masks for up to six
requests. Mask bits beyond the
number of calls have no effect.
This is 1048576 cases per
branch. It checks which
allocation is reached, whether
the combined allocation error is
cleared once and whether a
fallback succeeds.

In the enabled branch 401408
cases complete, including 73728
where the grouped request failed
and the separate requests
succeeded. The other 647168
encounter a required failure in
the simulated allocation
sequence. In the disabled branch
147456 complete and 901120
encounter a failure. The mock
ends when a required request
fails. It does not simulate
running a device kernel after
failed pipeline admission. I
injected shifts into the group,
packed layer offsets, fallback
ring and aligned input and
shortened the allocation at the
tightest nonzero padding. The
test rejected 16 changes on the
new branch and eight on the
other.

## Compiled kernels

Only tpow_solver.cu changes. All
63 CUDA 13.4.92 device bodies
match PR 1761 byte for byte.
There are 1174 plain IGMMA
operations and all 1936
conversion multiplies have their
two input registers on opposite
parities. The frame total is
zero. CUDA 12.8.93 still matches
all 64 bodies and the original
80 stack bytes. This keeps the
GPU instruction schedules fixed.
A timing difference can still
come from the cost of
initialization, the changed
addresses or ordinary variation.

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
