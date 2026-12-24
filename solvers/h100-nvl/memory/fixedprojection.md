# Keep the projection address in registers across fourth layer visits

## Measurements and hypothesis

I started from my PR 1718. It
measured 1310.509 TOPS and the
slowest trial gave 1310.290. Its
last three trials averaged
1310.681. I checked the 507
files against the public commit.
This version keeps its opening
and changes only the address
calculation on the regular
fourth layer.

In PR 1733 espitau noted that
each regular block always
fetches the same slice of the
last weight matrix. I checked
all 28 source files and five
trials. They saved the address
in shared memory and recovered
it at the end of the visit. The
score was 1309.487 against the
earlier 1310.082 in 356c3bc0.
That result gave me no clear
evidence of a benefit. Here the
block uses the column it already
knows. I want to see whether I
can keep the address in
registers without spilling the
accumulators.

I matched the ten worker files
of 21 runs of LotorSec PR 1638
through PR 1736, allowing a
final comment. The scores
averaged 1310.405 with sample
deviation 0.888. I recalculated
the 105 trial rates. Trials
three to five averaged 1310.112.
Seven runs of the combined
refresh and cache change of PR
1713 averaged 1309.428 with
sample deviation 0.866. They
averaged 1309.679 on trials
three to five. I left out those
changes.

I also tried delaying the reuse
of the second input half on PR
1718. That experiment in my PR
1739 passed all 7182 audits but
fell to 1277.748. I restored the
independent returns before this
change.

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
| [148f7606](https://github.com/Layr-Labs/tpow.fast/actions/runs/51513365824) | 1310.120 | 1408.78 | 366.21 | 0.4777 |
| [3d3b4f2f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51513851736) | 1309.487 | 1412.23 | 366.30 | 0.2326 |
| [9635764d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51514346789) | 1309.331 | 1406.96 | 366.33 | 0.2626 |
| [42551f14](https://github.com/Layr-Labs/tpow.fast/actions/runs/51514825992) | 1307.691 | 1406.15 | 367.14 | 0.2845 |
| [30d52021](https://github.com/Layr-Labs/tpow.fast/actions/runs/51515321062) | 1309.898 | 1409.39 | 366.25 | 0.3698 |
| [72ab9699](https://github.com/Layr-Labs/tpow.fast/actions/runs/51515834162) | 1308.933 | 1411.01 | 366.46 | 0.2107 |
| [bcba9ab7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51516362360) | 1308.401 | 1410.41 | 366.27 | 0.2847 |
| [3731f719](https://github.com/Layr-Labs/tpow.fast/actions/runs/51516868982) | 1277.748 | 1449.49 | 355.00 | 0.3589 |

## Address proof

In tpow_solver.cu the new case
requires the routed four by four
cluster and the CUDA 13 turn
schedule. The old path reads the
physical block rank again at
step fifteen. It takes the
logical cluster number from the
byte array at rank divided by
sixteen. It keeps two low bits,
multiplies by four and adds the
within cluster column.

At entry the logical number is
in zero through six. The
expression that sets cta_meta
leaves it alone below four and
subtracts four otherwise. That
is exactly the same two low
bits. The column uses the same
permutation of the rank. The row
occupies bits two and three and
the producer flag occupies bit
zero. The four column bits start
at bit four. The supplemental
remapping is inactive for this
cluster. The output code already
extracts those four bits as
fc_w5.

Use fc_w5 times 8192 for the
byte displacement from
c_pipe.w5p. The sixteen slices
end exactly at the end of the
131072 byte allocation. No
dependency on the visit remains.
The other roles keep their
original code, including the
supplemental remapping. The new
path uses the original
destination and barrier. It
changes no transfers, matrix
operations, votes, projection
additions or conversions.

## Address replay

I extracted the routing
functions, the packing of
cta_meta and both pointer
calculations into a C++ test
with address and undefined
behavior sanitizers. I replaced
the rank read by the test rank.
The expected values use
independent tables for rows and
columns. I checked every one of
the 5040 permutations of the
seven cluster numbers and all
112 physical ranks. For each
assignment I compared the paths
for both producer assignments at
visits zero, one, eight, 10294
and 10295. The test covered
2822400 visits.

I also reconstructed the two
additions from the native code
on four different 64 bit bases.
There were 2257920 checks
including 524160 carries out of
the low word. In this part I
checked the shifted and masked
constant from the native code
against the independent column
table. Sixteen injected faults
failed their checks. They
included stale coordinates,
changes in each column bit, a
wrong step on the last visit and
loss of the high word or carry.

## Native path

On CUDA 13.4.92 the regular L34
code obtains the rank in slot 47
and the logical cluster in slot
56. The low column comes from
the two bit shift of 0x0f5aa5f0.
Slot 66 combines it with the
cluster bits in UR23. Slots 2253
and 2257 form the displacement
with a left shift by thirteen
and mask 0x1e000. The base is
loaded at 2266 and 2281. Slot
2280 computes the low word in
R160 with carry P0. Slot 2338
puts the high word in R161 using
that carry. The pair survives
across the loop.

After the group wait and the
barriers at 3565 and 3566,
thread 256 puts the two halves
into UR26 and UR27 at 3569 and
3571. It expects 8192 bytes at
3572 and requests them at 3583.
The destination offset is
0x2e000. The barrier offset is
0x38840. The other two global
bulk copies at 598 and 2552 do
not use this descriptor. My
initial test assumed just one
bulk copy in the whole body. I
narrowed the check to the
projection and separately
checked the other two positions.
The address and request check
detected 35 omissions.

I retraced both retained
packets, group order, all eight
reduction positions, the resets
and five bias pairs. The tests
detected 326 and 172 mutations
after I adjusted them to the new
registers and loop entry. I also
rechecked the first three
layers. The gate checks rejected
77, 40 and 64 omissions and the
three return checks rejected 44,
45 and 45. The input and return
replay tested 52862976 cases and
1321344 returns. The accumulated
counts passed 53008956 pairs.
The opening test with delayed
loads passed 1320896 checks. The
latter three replays rejected
35, 28 and 23 faults. I checked
113246208 bytes of input and
26121216 transfer steps
including initial and retained
requests. The conversion guard
check caught 142 omissions on
each of four paths.

## Other builds

Defining the pointer separately
at entry and keeping a named
value live caused four bytes of
spill stores and four of loads.
I dropped that approach. A
version using a new host table
for addresses also reached 4424
slots but changed other bodies
too. I kept the simpler version
which needs no new table.

The regular L34 code uses 167
registers as before. Its length
falls from 4432 slots to 4424.
The other 63 bodies match PR
1718 exactly. There are no stack
frames. The 1174 matrix
instructions are plain and all
1936 conversion multiplies have
inputs of opposite register
parity. On CUDA 12.8.93 all 64
bodies match PR 1718. This is a
local check of the binary.
Whether it helps to have the
pointer ready on this particular
warp needs a measurement.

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
