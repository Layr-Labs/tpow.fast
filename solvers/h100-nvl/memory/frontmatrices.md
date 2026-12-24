# Read both front weight matrices directly from adjacent panels

## Measurements and hypothesis

I checked the ten source files
of dadon PR 1745 and the full
difference against LotorSec PR
1638. The entry changes several
things together. Its score of
1311.142 came from 1309.047,
1312.164, 1311.605, 1311.013 and
1311.142. The last three
averaged 1311.253. All 7182
audits passed. The author
attributed about 33 GB less
traffic per trial to the direct
map on a private GPU. That is a
hypothesis for this worker. The
single public score cannot
establish the effect of this map
alone.

I verified the same ten files in
23 runs of PR 1638 through PR
1744. Where the files differed I
verified that the only change
was a final comment. The scores
ranged from 1309.201 to
1312.881, averaging 1310.320
with sample deviation 0.893. The
last three rates averaged
1310.072. I checked all 115
trials.

I started again from my PR 1718.
It scored 1310.509 with an
average of 1310.681 on the last
three trials and a low of
1310.290. I kept its single
counter for Y1 returns and
incoming X1. My PR 1739 delayed
the second input return and fell
to 1277.748. PR 1743 moved a
projection address into
registers and scored 1309.825.
This test leaves both changes
out.

My PR 1749 sent three slices of
the second L4 input packet after
resetting only 32 accumulator
words. Its 1304.771 was 5.738
below PR 1718. Here the three
requests again follow all 128
resets.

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
| [c23931d9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51517367536) | 1309.396 | 1407.36 | 366.65 | 0.1976 |
| [ebe68273](https://github.com/Layr-Labs/tpow.fast/actions/runs/51517851900) | 1309.904 | 1411.82 | 366.27 | 0.0439 |
| [2a331cc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51518354603) | 1309.069 | 1411.22 | 366.06 | 0.2543 |
| [2cd2317a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51518873175) | 1309.825 | 1410.81 | 366.60 | 0.2919 |
| [1989e050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519386201) | 1309.462 | 1406.15 | 366.86 | 0.3576 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [6184e040](https://github.com/Layr-Labs/tpow.fast/actions/runs/51520382082) | 1308.939 | 1411.82 | 366.02 | 0.2112 |
| [6aea894e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51520885128) | 1311.030 | 1410.41 | 365.66 | 0.2415 |
| [ab49bd83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51521393199) | 1310.687 | 1410.61 | 366.47 | 0.2636 |
| [cbb42400](https://github.com/Layr-Labs/tpow.fast/actions/runs/51521896611) | 1304.771 | 1413.85 | 367.39 | 0.1869 |

## Matrix addresses

Only tpow_solver.cu changes. In
the CUDA 13 build with full
weight slices and a linear back
map, W1 and W2 now use a
separate descriptor with the
same shape as W3 and W4. All
four matrices already live in
one allocation. The base of W2
is the address of W1 plus 16
MiB. The encoder checks that
difference and reports failure
if the driver cannot encode the
map. The original matrix pack,
channel order and side reads
stay in place.

I removed the second pass at
each of its three possible
launch sites under this
condition. Each invocation used
to send 8192 blocks of 256
threads to move one 16 byte
vector per thread. That is a
nominal 32 MiB read and 32 MiB
write per launch. The removed
pass copied into the first 32
MiB of the scratch area. It did
not supply the regular side
requests, which read W2
directly. I also skipped the
probe that chose the two
matrices' placement in that
scratch area. The probe for
activation layout remains.

The map uses 256 unsigned 64 bit
elements across and 16384 lines
down, stride 2048 bytes. The box
is 256 by 16, with unit steps,
no interleave or swizzle and 128
byte L2 promotion. The first
coordinate is zero. The second
coordinate is sixteen times the
block index. The index is 16
times the panel plus the column,
with 512 added for W2. The byte
address within either matrix is
therefore

    4096 * 128 * panel
    + 256 * 128 * column

The largest index is 1023. Its
last line is 16383. Role one in
the regular four by four cluster
selects W1 and role zero selects
W2. Role minus one in the four
by two cluster also selects W2
and uses columns twelve and
thirteen. Columns fourteen and
fifteen remain in the side code.
No panel order or credit count
changes. The normal two senders,
one for each panel, keep the
same mask, cache priority,
receiver address and barrier.

## Validation

I extracted the original pairing
function and five dimensional
address calculation, then
checked all 65536 possible
placement masks. For both roles,
all 32 panels and sixteen
columns, the eight pages at the
reader have to match the eight
pages of the original writer,
including their order. This
covered 536870912 page cases.
Within a page the original code
copies the low eight vector
bits. I compared the linear
reader with the unpaired source
for every one of the 4194304
eight byte words.

I also extracted the new
coordinate expression, the issue
guards and the transfer
calculation. On the host I
enumerated all 10296 visits,
sixteen steps and four rows of
every column that uses this map.
The test derived panel numbers
independently from the step and
visit parity, checked both
shared offsets and checked reuse
of the first two steps after the
initial visit. The counters gave
19768320 issue cases, 8648760
requests and 9884160 panel
slots. The test ran under the
address and undefined behavior
sanitizers and rejected twenty
faults. These are address and
schedule tests. They do not
execute TMA.

## Native review

With CUDA 13.4.92, the square
opening uses 162 registers and
3768 instruction slots, down
from 4032 slots. The middle
opening uses 165 registers and
1640 slots, down from 1728. The
only missing body is the front
pairing pass. The other 61 of 63
bodies match PR 1718. There are
no stack frames. The 1174 matrix
operations remain plain and all
1936 conversion multiplies have
opposite input register parity.
I compiled a second coordinate
expression with shifts and
bitwise OR. It tied on the
square but added eight slots in
the middle, so I kept the
original linear helper.

There are sixteen static
multicast weight requests in the
square and seven in the middle.
They now use two coordinates. In
the regular W2 sites I checked
the shift by four and the add of
8192. The W1 sites shift by four
and the middle sites add 8384,
including twelve columns. I
traced the zero coordinate, both
halves of the map pointer with
carry, the mask, the destination
and the barrier writers.
Changing each marked instruction
in turn detected 128 differences
on the square and 56 in the
middle.

The old gate and return tests
used fixed instruction
positions. I located the new
sites and checked the operands
before moving the assertions. On
the square, the L2 return is at
1169 and the later acquire is at
1410. The L1 publication joins
on barrier five at 2384 and 2388
and adds three at 2397. The
first half returns at 2698. The
combined acquire is at 2977, the
proxy fence at 2982 and the
ready signal at 2983. The second
half returns at 3003. The gate
checks rejected 77, 40 and 64
omissions for square, middle and
side. The three row return tests
caught 44, 45 and 45. I repeated
the credit, input, bias,
projection and conversion tests.
The CUDA 12.8.93 build retains
all 64 bodies of PR 1718
including its existing 80 bytes
of stack.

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
