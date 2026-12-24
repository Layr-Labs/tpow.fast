# Keep the thread offset in one register across visits to the first layer

## Evidence

My base is PR 1698. It adds
my row returns from PR 1666
and uses the grid row to
simplify the uniform branch
in the four opening conversion
paths of LotorSec PR 1638.
The median in my PR 1698
was 1309.451 TOPS and the
last three rates averaged
1309.515. I checked the
504 files and 7182 audits.

I checked the ten source
hashes and the five trials
for thirteen runs of PR
1638 through PR 1694.
Only a final comment differs
on the worker side of some
copies. The medians average
1310.593 TOPS with a sample
deviation of 1.010. The
final three trials average
1310.071. The highest median
was 1312.881, just short of
the promotion threshold.

My PR 1687 moved the L1
output to the same cache half
as the writer. I reviewed
the report in LotorSec PR
1693 that looking up the
output sector every visit
was associated with a gap
of 200 to 226 cycles, up
from 151, on another NVL.
Keeping the two
possible pointers in shared
memory brought that measure
to 147. They also combined
two requests where each
sender handles a full panel.
The official median was
1309.292, compared with a
mean of 1310.339 in four
runs of the previous layout
of PR 1672.

I tested that pointer cache
and two versions of keeping
the sector addresses in a
register locally. Here I
want to isolate the work
of forming a destination on
the original output layout.
This needs no second tensor
map or sector lookups.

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

## One fixed part

Only tpow_solver.cu differs
from PR 1698. I moved the
part of the L1 write address
that is invariant across all
visits before the outer loop.
It depends on the physical
thread, its row and the first
of its two output panels. I
use the CUDA 13 specialization
for the L1 square. The middle
and side groups write L2.
The other square path uses
the same L2 address as before.

The original Y1 page begins
at the sum of two displacements.
The first is the row pair
times 44 panel strides. The
second is 12 strides for even
visits and zero for odd ones.
A stride is 49152 bytes.
Thus y1_page(row, 1) plus
y1_page(0, v) is the original
y1_page(row, v). The panel
and row within a pair are
unchanged. Each group adds
8192 bytes times its number.
The sum includes the original
16 byte vector offset. I
hold the result as an unsigned
32 bit offset within 6 MiB.
The global address remains a
64 bit pointer. On step two
I add the visit term and the
ring address. The predicates,
store order, joins and flags
are unchanged in the source.

I also tried retaining the
whole address on this layout.
The CUDA 13 build rejected
that option during its resource
checks. The offset uses just
one extra register on the
accepted build.

## Address validation

I extracted the new producer
expressions into a C++ test
with the actual schedule and
wire layout. I compared with
the old address for all 64
blocks and all 384 threads.
It included turns at 263,
264, 9986 and 9987 and the
last two unsigned inputs.
The test checked 294912
addresses and 2359296 store
ranges and caught all 16
mutations with address and
undefined behavior sanitizers
enabled. It checked changes
to every part of the address
including the visit parity.

In the CUDA 13.4.92 output
the row pair times 264 in
units of 8192 bytes and the
group and vector offsets
are part of the computation
at entry. The final IMAD
there writes R5. This register
survives the loop back edge.
While the third step is in
flight, a predicated load
reads the base. A logic
instruction and a multiply
form the offset of zero or
0x90000. A pair of adds
with two carries forms the
64 bit pointer in R160 and
R161. I checked the compiled
operations and the lack of
writes to R5. The check
caught 28 omissions.

## Other checks

I reran the model of the
conversion with an independent
scalar reference. It checked
65536 cases, 2097152 bias
reads, 524288 stores and
8388608 resets, and detected
all 20 faults. The instruction
checks followed all 128 sums
on each path. The four checks
detected 403, 409, 410 and 409
missing instructions. I checked
the guard separately on all
four paths. Its read from
SR_CTAID.Y now occurs just
before the last wait in L1.
Each check caught 142 omissions.
I also checked the actual
launch configurations against
seven mutations.

My model of the input flags
checked 42319872 cases,
including delays and missed
reads, and caught 35 changes.
The input map test checked
113246208 bytes and caught
17 changes. The six graphs
checked 106080 reads and
caught 15 ordering errors.
The compiled checks for the
row returns in layers one
through three caught 44, 45
and 45 omissions. Projection
and bias checks caught 326
and 172. I adjusted the
instruction positions in
these checks to follow the
newly allocated registers.

## Builds

In CUDA 13.4.92, 63 of 64
bodies are identical to my
PR 1698. The square kernel
now takes 168 registers and
4040 slots compared with 167
and 4048. All 1174 matrix
instructions are plain.
All 1936 conversion multiplies
still have opposite source
parity and there is no stack
frame. The CUDA 12.8.93 build
retains all 64 original bodies.

The older address work can
overlap matrix operations. The
result will depend on whether
the saving is exposed and on
the extra live register.
I will compare the whole run
and the last three trials to
PR 1698 and the measured
range of PR 1638.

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
