# Preserve the cache priority of square L3 inputs on the two-sector opening

## Evidence

I started from my PR 1711.
It put the two sectors for
a column of the first layer
in one register. The median
was 1310.504 TOPS, and the
last three trials averaged
1310.673. Its layout uses
seventeen pages for the first
input and output. It keeps
both buffers on the same
side of the cache.

I inspected the changes
in LotorSec PR 1713 relative
to PR 1693. They measured
608 to 610 GB of memory
traffic for one trial on
another H100 NVL. For the
same workload their earlier
layouts in PR 1638 and PR
1693 measured 648 and
616 GB respectively. They
kept the layout of PR 1693
and changed the following.

* They prefetched weights
  on the second layer.
* They asked the square
  readers of layer three to
  leave the eviction priority
  of their inputs unchanged.
* They put the weights and
  the rings in one allocation.

The authors reported 4.4 GB
less traffic from the hint
alone. They measured the
combined change in seven
pairs on a separate machine.
The first three pairs were
down 0.19 and the last
four up 0.26 TOPS on
average. The service measured
1310.889 for PR 1713
and 1309.363 for PR 1716.
I verified that only a
comment differs between
those workers. Their mean
is 1310.126. The first
three runs of the
PR 1693 worker averaged
1310.170 TOPS.

I checked the bytes and
five rates of sixteen runs
of PR 1638 through PR
1714, allowing a trailing
comment. They averaged
1310.476 TOPS, with a
sample deviation of 0.987.
Their last three trials
averaged 1310.082. A single
measurement here will have
little power to distinguish
a small speedup from noise.

I also tried sharing the
row counter in my PR 1718.
That scored 1310.509 TOPS
with a minimum of 1310.290
and all 7182 audits passed.
Here I keep separate flags
as in PR 1711 to isolate the
cache policy on that layout.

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

## Which transfers change

The only change is in
tpow_solver.cu inside
issue_l3. On CUDA 13 the
routed square uses the
fractional L2 policy with
evict_unchanged at fraction
one. The other roles keep
evict_first. I checked the
primary priority values in
the NVIDIA [PTX reference](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-createpolicy).
The cache hint changes
neither the input coordinates
nor the ordering of loads.

The question is whether a
clean input can keep its
priority without pushing
more weights out of the
cache. I keep the allocations
and the weight requests of
PR 1711. If its weight lines
survive for a different time
than in PR 1693 the effect
of the hint could reverse.

## Compiled difference

I compared resources and
instruction bytes across
all 64 functions. In CUDA
13.4.92 exactly two bits
changed in the entire
instruction stream. Both
are in the 4432 instruction
square for layers three and
four. It keeps 167 registers
and has no stack frame.

* Slot 181 sets UR5 to
  0x100 in place of 0x120.
  Slots 182 to 184 combine
  it with the address bits
  to form the descriptor
  in UR4 and UR5. The first
  request is at 196. A new
  policy is set at 207
  before the first weight
  request at 215.
* Slot 302 makes the same
  change to UR39. Slots 303
  to 305 form the pair in
  UR38 and UR39. I found
  exactly ten references
  to this pair before the
  last input request ends.
  They are the requests at
  457, 612, 749, 867, 1006,
  1139, 1282, 1400, 1529
  and 1673. The weight
  requests in this loop use
  a different descriptor.

I traced both policies and
checked the low bits for
1024 selector inputs. Only
bit 25 in the upper word
changes after the shift.
This check detected 32
instruction omissions. I
also compiled the same
edit on PR 1666 and PR
1502. Both had the same
two changes in their square,
at different positions in
the older worker.

## Other checks

I reran the two placement
tests under address and
undefined behavior sanitizers.
The first checked 113246208
input bytes and caught 17
faults. The second checked
131072 page assignments,
239075328 sector positions,
94371840 store bytes and
283115520 read bytes. It
caught 32 faults. The input
flag model ran 42319872
cases and caught 35 faults.
The conversion test checked
65536 cases and caught 20
changes.

The compiled map checks
rejected 129, 49 and 50
omissions in the three
opening paths. I traced
the retained row credits
on layers one through three
and repeated the projection
and bias checks. The latter
detected 326 and 172 changes.

I counted 1174 plain matrix
instructions and 1936
conversion multiplies with
opposite source parity in
CUDA 13.4.92. All 64 CUDA
12.8.93 bodies match PR
1711. I have no local
traffic or timing samples.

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
