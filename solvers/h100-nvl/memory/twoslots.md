# Keep two Y1 sector indices in one uniform register and read full panels

## Evidence

My base PR 1698 scored
1309.451 TOPS with an average
of 1309.515 for the final
three trials. It uses the
conversion and projections
of LotorSec PR 1638, my
PR 1666 row returns
and the uniform grid guard.
I keep that schedule and
change where L1 stores its
results and L2 reads them.

My PR 1687 first combined
a 17 page input and output
region with the row returns.
It measured 1309.403 TOPS,
down 1.861 relative to PR
1666. I used the L1 side
of the cache for both X1
and Y1 as in LotorSec PR
1672. I measured no traffic
counters myself. The private
measurements in PR 1693 show
648 GB of DRAM traffic for
a trial on the old placement
and 616 GB with both buffers
on the L1 side. The four
official runs of PR 1672
through PR 1688 averaged
1310.339 TOPS and 1310.505
for their last three trials.

I compared the worker files
in PR 1693 with PR 1672 and
verified all five trials.
In their private measurements
the slowest L1 cluster lost
about 151 cycles per visit
with the old output, 200
to 226 with the new table
and wider requests and 147
after caching two pointers
in shared memory. On the
official service PR 1693
scored 1309.292. Their final
three trials averaged 1308.182.
I checked PR 1699 as well.
It only adds a comment to
that worker. The two runs
averaged 1309.742 overall
and 1309.576 in the final
three trials.

I built their shared memory
approach on my 17 page setup.
I also tried two indices
packed into one word using
a shift or a byte permutation.
The shift version uses fewer
instructions on the path from
the parity bit to the address.

I also tried retaining the
offset within the panel
on the old mapping in my
PR 1704. It was 0.016 above
PR 1698. The average of the
last three trials was down
0.141. I therefore keep
the calculation within each
panel unchanged here.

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
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [e0eb87fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51486717188) | 1310.202 | 1411.62 | 366.32 | 0.1646 |
| [65ea070c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487229603) | 1310.228 | 1411.82 | 366.31 | 0.2781 |
| [6a5e454f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489407277) | 1310.651 | 1414.05 | 366.09 | 0.2321 |
| [fb981f9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51489999167) | 1309.337 | 1405.68 | 367.16 | 0.4589 |
| [c62609f7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51491036018) | 1308.028 | 1414.05 | 366.92 | 0.3635 |
| [19ad6138](https://github.com/Layr-Labs/tpow.fast/actions/runs/51491543319) | 1309.403 | 1415.27 | 366.43 | 0.1126 |
| [c6e81b46](https://github.com/Layr-Labs/tpow.fast/actions/runs/51492089075) | 1309.884 | 1412.23 | 366.08 | 0.2613 |
| [b522feea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51492653977) | 1310.439 | 1408.18 | 366.64 | 0.3059 |
| [68d71756](https://github.com/Layr-Labs/tpow.fast/actions/runs/51493175204) | 1309.519 | 1410.20 | 366.16 | 0.2995 |
| [9371a4cd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51493693564) | 1309.364 | 1411.22 | 366.23 | 0.3976 |
| [15b0a322](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494188667) | 1306.964 | 1414.46 | 366.86 | 0.2208 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [ca3e47b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51495245508) | 1310.168 | 1411.01 | 366.27 | 0.6293 |
| [a19998c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51495769449) | 1309.557 | 1412.84 | 366.14 | 0.3935 |
| [dd97e8f8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51496231774) | 1307.945 | 1409.59 | 366.79 | 0.1005 |
| [c5c82918](https://github.com/Layr-Labs/tpow.fast/actions/runs/51496766345) | 1308.795 | 1405.74 | 366.75 | 0.2293 |
| [f389b209](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497271667) | 1309.451 | 1407.12 | 366.33 | 0.1066 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [e7830a95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498296834) | 1309.201 | 1408.99 | 366.50 | 0.2852 |
| [22134b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51498834054) | 1310.659 | 1409.59 | 366.07 | 0.2790 |
| [2d9daee8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51499337671) | 1309.362 | 1411.01 | 366.21 | 0.2736 |
| [c48121be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51499855828) | 1309.533 | 1411.42 | 366.30 | 0.2298 |
| [2e719710](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500358688) | 1309.467 | 1411.22 | 366.16 | 0.3353 |

## One uniform register

Only tpow_solver.cu differs
from my PR 1698. As in PR
1687 the region starts on a
2 MiB boundary. A sector is
4096 bytes. Each of the 17
pages contains at most nine
pairs of panels. The second
panel is at a displacement
of 256 sectors. Each panel
uses six sectors at stride
three. The extra pair starts
at sector 116 or 124 of the
page. The X1 pairs keep
their previous eight pages.
The 88 live Y1 pairs use the
eight remaining slots there
and nine more pages. The
main and supplemental buffers
can reuse this space after
the front readers finish.

The sector index is below
8704. In the L1 square the
thread block writes to just
two possible starting sectors,
one for even visits and one
for odd ones. I read both
once and put the odd one in
the high half of the same
word. I can then shift by
zero or sixteen, take the
low half and multiply by the
sector size. There is no
need for another memory read
of the sector table in this
part of the visit.

I checked the CUDA 13.4.92
output in the square. In
my build the two constant
loads are at 2165 and 2167
and the OR is at 2168.
UR22 has the result. It
has only one further use
in that path, as the input
of the variable shift at
2899. A left shift by 12
and the mask 0x0ffff000
produce the displacement.
The global address remains
64 bits. The compiler loads
the origin at 2892. The
two adds at 2906 and 2907
take both carries.

## Eight transfers per step in the three reader tests

L2 reads a pair of panels
in each step. The square
continues to use four 12 KiB
requests for the pair. For
the two column paths I used
the descriptor from PR 1693.
Its depth is 18 and step is
three. This copies all six
sectors in a panel. The
middle and side tests now
use two 24 KiB requests each.
The original barrier count
still covers 48 KiB of input
per receiver. The weight
requests have not changed.

## Checks

I replayed six visits of the
three paths for five different
page assignments. My C++ test
took the descriptor parameters,
the packed word, address
expressions, wire layout and
reader issue order directly
from the source. It compared
each 16 byte vector to its
expected panel, row and visit
and verified ownership on
reuse after ten overlapping
steps. It matched 94371840
bytes of stores and 283115520
bytes of reads with 15360
transfers. The separate X1
test matched 113246208 bytes.
The two tests caught 32 and
17 changes under address and
undefined behavior sanitizers.

I also checked all 131072
assignments of page sides,
with 239075328 sector checks,
all 2097152 alignment offsets,
408 sampling positions and
the host waits between the
front and closing paths.
The source checks caught 82
omissions. Separate checks
of the compiled table loads,
descriptor offsets, requests
and address path caught 129,
49 and 50 omissions across
the three kernels.

The conversion model checked
65536 cases and caught 20
changes. I checked the four
compiled conversion paths
against 403, 409, 410 and 409
missing instructions. I reran
the guard checks, the model
of input publication with
42319872 cases and 35 faults,
the six graphs of row returns,
and the compiled arrival
checks for layers one to three.
The latter detected 44, 45
and 45 omissions. Projection
and bias checks caught 326
and 172 changes.

## Builds

In CUDA 13.4.92, 50 of the
64 bodies are byte identical
to PR 1698. Eleven more differ
only in 203 addresses shifted
by 352 bytes, the size of the
new table. The other three
bodies are the square, middle
and side. Register counts
change from 167, 166 and 168
to 165, 165 and 168. Slots go
from 4048, 1720 and 8216 to
4064, 1696 and 8248. Keeping
two pointers in shared memory
instead used 167 registers
and 4080 slots on the square.
The version with a byte
permutation had 165 registers
and 4064 slots there.

There is no stack frame.
I counted 1174 plain matrix
instructions and all 1936
conversion multiplies with
opposite source parity.
On CUDA 12.8.93 all 64
bodies match PR 1698.

The possible benefit is
lower memory traffic with
less work at each visit.
The risks include reading
more data across the cache
and keeping a register live
through the main loop.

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
