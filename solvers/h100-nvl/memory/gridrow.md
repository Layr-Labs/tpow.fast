# Use the grid row to remove four convergence pairs from each opening conversion

## Evidence

I started with all ten
worker sources of LotorSec
PR 1638. I checked the diff
against PR 1596 and the
conversion against PR 1572.
The latter uses my PR 1546
table for the first input
and the channel order adapted
from toufic0710 PR 1264.
I retained the early host
join of PR 1572 and the
permutation code of PR 1638.

I checked the ten source
hashes and the five rates
for twelve runs through PR
1689. Only a final comment
varies among these workers.
The medians ranged from
1309.337 to 1312.881 TOPS
with a mean of 1310.629
and a sample deviation of
1.046. The final three
rates averaged 1310.184.
I prefer this series as my
control over its single
highest score.

My PR 1666 tested shorter
credit returns on the
other opening. The median
of 1311.264 and the final
three average of 1310.379
encouraged me to combine
that change with the
conversion of PR 1638.

My PR 1687 moved the L1
output to the same cache
side as its writer. Its
median was down 1.861
relative to PR 1666. I
keep the old output path.

In my PR 1692 I moved
one arrival forward in
the last regular step of
the fourth layer. The
median fell by 4.300 from
PR 1666, with a final three
average of 1307.125. I keep
the arrival after all eight
products in this entry.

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

## Row returns

Only tpow_solver.cu differs
from PR 1638. On CUDA 13 I
included my PR 1666 returns
at the two steps that keep
the weight for the next
visit. Each square group
waits until its old input
is no longer in use before
posting the return. Groups
zero and one wait for their
own work. The third group
defers its first return to
the last step. Its first
wait drains the preceding
group. The row join keeps
the next input in order.
The old weights remain in
place until the next full
join.

I checked 2556896 phase
conditions, 319584 weight
matches and all three peer
votes. The model caught
13 changes. Six dependency
graphs checked the ordering
of 106080 reads and detected
15 faults. The replay of the
closing order checked 3989184
steps and 31913472 products.
I checked the compiled
arrivals and retries for the
first two layers and L3.
They caught 44, 45 and 45
omissions. The checks of
projection and retained
biases caught 326 and 172.

## One grid row

In PR 1596 each quarter of
a conversion finishes with
a conditional jump over
two stores and the reset of
32 sums. The jump skips
the code when threadIdx.y
is nonzero. All the blocks
have just one row.

In my local build with the
row returns, each jump in
this part also comes with
a BSSY and a BSYNC. Those
instructions set and join
a convergence point. I use
blockIdx.y for the same
zero. It is common to the
entire block. This lets
the compiler remove four
such pairs. There is still
one branch for each quarter.
The second use of the same
zero is as the input of
a three input lookup table
during the reset.

I checked the actual launch
sites including the ones
used in stream capture. The
square, middle and side
grids have 112, 8 and 12
blocks in one dimension.
All blocks have 384 threads.
No parameter update can
change the grid in the two
graphs. The guards remain
false for all 50688 threads
in these grids. The source
check caught seven changes
to the launch configuration.
The compiled checks follow
the read of SR_CTAID.Y,
the predicate and the four
branches. I verified the two
stores and all 32 destination
registers of each reset.
The check caught 142 omissions
on each of the four paths.

## Conversion

I extracted the conversion
sequence, bias reads and
store expressions into a
host model. The PTX lookup
immediates were decoded from
the source. I checked every
truth table for both values
of the bias bit and both
values of the reset bit with
the row input zero. I also
checked the truth tables in
the compiled code where the
operands are permuted.

The C++ test covered 65536
cases. It compared every
byte to an independent scalar
reference including the high
bits of the accumulator. It
checked 2097152 bias reads,
704512 at step fourteen,
524288 stores and 8388608
resets and detected all 20
faults. The instruction checks
tracked the full path from
each of 128 sums through
the bias, multiply, byte
permutations and stores.
Across the four paths they
detected 403, 409, 409 and
409 omitted instructions.

My input test used 42319872
cases with delayed flag
publication and missed reads.
It caught all 35 faults. I
checked 113246208 bytes of
input movement and the table
for all 256 possible page
assignments. The input test
caught 17 faults.

## Builds

In CUDA 13.4.92, changing
just the guard after adding
the row releases leaves 61
of 64 bodies identical. The
square opening goes from
4064 to 4048 slots with 167
registers. The middle goes
from 1728 to 1720 with 166
registers. The side goes
from 8224 to 8216 with 168
registers. It has no stack
frame. All 1174 matrix
instructions are plain.
The 1936 conversion multiplies
use opposite register parity.

I also tried removing the
branches in the source.
That led to only 80 explicit
constant resets in each part
and more stores near the end.
I prefer the uniform guard.
The benefit will depend on
how much of this work is
hidden by the other groups.

I guarded the turn, input
polling and role parameters
on CUDA 12.8.93. My first
local port did not compile
there. The fallback uses
the original per visit bias
path. The guard change now
leaves all 64 CUDA 12 bodies
unchanged.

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
