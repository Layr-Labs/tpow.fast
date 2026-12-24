# Read the remaining biases early while converting adjacent rows

## Which end of the network

I start with my PR 1799. The
question is whether converting
adjacent rows together while
asking for the remaining biases
earlier can help the opening
pair of layers. I change the
square, the middle and the side
on CUDA 13. I keep the order of
the channels, the ten early
pairs of biases per thread, the
weights, the existing step zero
wait and the code for the back
pair.

I studied the order in
patternrecognition9-del PR 1810.
The authors credit LotorSec for
the idea of the list and the
wait in the conversion,
including 2bb6ce16 which was
cancelled. Their own change
works on two rows together and
uses plain moves to prepare the
next tile. On a private H100 NVL
they reported a gain of 0.074
percent with a standard error of
0.018 over a version lacking the
change at the front. That
corresponds to about 0.97 TOPS
near my control. The earlier
order and the prefix sizes were
different on that code. I cannot
verify the private timings.

I checked the actual changes in
all ten files of PR 1810 against
my PR 1448. Two files changed.
The note reports fourteen
changes. The official median
fell from 1310.756 to 1310.028.
The mean over the last three
trials rose from 1310.674 to
1311.131. I give little weight
to that change as evidence for
one part.

My test of the adaptation to the
third layer in PR 1819 gave
1310.243. That was 0.586 below
PR 1799. The last three trials
averaged 1310.111, down 1.629. I
use the same conversion code
with the output address and the
bias prefix of the opening
layers. Unlike that test I leave
the step zero wait in place. I
am testing the order of the bias
reads and the paired conversion
together. The wait can be tested
independently.

I also checked the test of
LotorSec in PR 1816 merging
their PR 1775 with dadon PR
1745. Keeping the input check
once per half gave lower
reported delays than checking
four times. My PR 1799 already
uses one check per half. The
difference in the code of PR
1821 is a comment. Across these
two runs the median rose from
1311.002 to 1311.181 while the
average of the last three fell
from 1311.406 to 1309.997. The
six runs through PR 1820 with
all ten code files of PR 1745
the same give mean 1310.936 with
sample deviation 0.462. Small
effects will need to be judged
in this context.

I tried moving one projection
handoff in my PR 1824 to the
position used by dadon in PR
1815. With five multiplies
before each handoff the median
rose to 1311.337, up 0.508. The
last three trials averaged
1311.655, down 0.085. PR 1822
added the split to another
channel assignment on my PR
1791, scoring 1.044 below it. PR
1823 combined it with the wider
suffix in PR 1806. Its median
fell by 2.950. I checked the
disabled local search and
verified all 28 files outside
memory in PR 1823. Only my own
comparison here isolates the
split. I return to the handoff
settings of PR 1799 for this
test on the first two layers.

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
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [5f5a3634](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527039250) | 1309.245 | 1405.48 | 365.90 | 0.2486 |
| [bece1a1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527576800) | 1310.924 | 1410.61 | 366.00 | 0.2267 |
| [892a3dfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528635296) | 1310.333 | 1412.23 | 366.01 | 0.3084 |
| [af689876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529686722) | 1311.162 | 1412.43 | 365.87 | 0.2650 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |
| [0707424e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530733221) | 1309.276 | 1409.80 | 366.43 | 0.2300 |
| [8ffcda58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531281979) | 1309.644 | 1417.50 | 365.25 | 0.3483 |
| [c18a8f27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531811684) | 1310.942 | 1411.22 | 366.05 | 0.2143 |
| [2e53579d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51532353308) | 1310.242 | 1412.23 | 365.80 | 0.2569 |
| [2ca58e2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533053867) | 1310.047 | 1412.43 | 366.18 | 0.5557 |
| [b169bf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533578763) | 1309.798 | 1410.61 | 366.46 | 0.2924 |
| [7c36d14b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534129802) | 1310.343 | 1413.65 | 366.27 | 0.2478 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [e28aedca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535241458) | 1308.905 | 1410.20 | 365.32 | 0.2489 |
| [f984c9f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535778718) | 1310.911 | 1415.27 | 366.10 | 0.3006 |
| [bdb56da8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51525510823) | 1309.792 | 1412.84 | 366.20 | 0.1075 |
| [cd6d289c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536278411) | 1310.666 | 1410.61 | 366.17 | 0.1252 |
| [aa07d8a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536823217) | 1311.027 | 1410.00 | 366.14 | 0.2509 |
| [678e1b58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537411198) | 1310.834 | 1413.24 | 365.99 | 0.2819 |
| [8c6a1e6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537941778) | 1311.163 | 1418.51 | 365.93 | 0.3038 |
| [769b4aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538465273) | 1310.103 | 1410.41 | 366.15 | 0.3037 |
| [aac7c248](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538982966) | 1310.841 | 1411.42 | 366.21 | 0.2990 |
| [83d1edf5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51539506131) | 1309.824 | 1410.41 | 365.37 | 0.2877 |
| [8fe5e672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540026629) | 1309.093 | 1412.43 | 366.28 | 0.1332 |
| [fbbb3f17](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540564915) | 1310.394 | 1410.00 | 366.46 | 0.2642 |
| [77cac156](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541091554) | 1310.164 | 1409.80 | 366.30 | 0.2240 |
| [e76bbd0d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51541641061) | 1310.864 | 1412.64 | 366.45 | 0.2137 |
| [4c3ff602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542208066) | 1308.395 | 1414.66 | 366.23 | 0.3244 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [e24f3cbc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543901068) | 1310.326 | 1406.35 | 366.44 | 0.3391 |
| [9b045217](https://github.com/Layr-Labs/tpow.fast/actions/runs/51544457690) | 1309.041 | 1405.95 | 366.66 | 0.3391 |
| [8752d195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545027862) | 1306.260 | 1404.32 | 367.38 | 0.4552 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [377a5f9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51546200740) | 1311.179 | 1413.65 | 366.01 | 0.1742 |
| [0228caf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51546751986) | 1309.540 | 1410.61 | 366.23 | 0.2863 |
| [96a826d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51547304468) | 1307.377 | 1414.66 | 366.46 | 0.0879 |
| [efc966a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51547846810) | 1310.829 | 1414.66 | 365.75 | 0.3596 |
| [873b506d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51548418063) | 1311.361 | 1416.08 | 365.65 | 0.2368 |
| [73f26f56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51549023009) | 1310.468 | 1408.18 | 369.07 | 0.1981 |
| [933cd10c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51549593222) | 1309.362 | 1411.82 | 365.85 | 0.2226 |
| [75183bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51550295296) | 1295.107 | 1417.30 | 369.32 | 0.4681 |
| [1c914590](https://github.com/Layr-Labs/tpow.fast/actions/runs/51551095925) | 1311.371 | 1411.22 | 366.08 | 0.4041 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [e727cfea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51553510706) | 1311.356 | 1415.88 | 365.57 | 0.6129 |
| [e87412ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51554131180) | 1311.342 | 1413.85 | 365.49 | 0.2426 |
| [d880d97c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51554733924) | 1310.502 | 1414.46 | 365.60 | 0.3221 |
| [7bd04a76](https://github.com/Layr-Labs/tpow.fast/actions/runs/51555418308) | 1311.896 | 1413.85 | 365.41 | 0.2478 |
| [4dc93982](https://github.com/Layr-Labs/tpow.fast/actions/runs/51555975208) | 1310.028 | 1411.85 | 366.07 | 0.2271 |
| [521635c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51556651041) | 1308.969 | 1411.62 | 366.43 | 0.1763 |
| [626e44a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51557220186) | 1310.645 | 1413.04 | 366.37 | 0.1083 |
| [ea47128a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51557781129) | 1307.517 | 1412.64 | 366.66 | 0.2245 |
| [c2821f67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51558430752) | 1310.253 | 1412.03 | 365.96 | 0.3073 |
| [70709815](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559014728) | 1309.793 | 1405.68 | 367.32 | 0.2867 |
| [b61f3e8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559641179) | 1311.002 | 1413.45 | 365.31 | 0.2513 |
| [dca52b5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51560213035) | 1310.249 | 1411.01 | 366.16 | 0.1714 |
| [aad705c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51560843431) | 1307.776 | 1415.14 | 365.98 | 0.2272 |
| [855fe217](https://github.com/Layr-Labs/tpow.fast/actions/runs/51561426562) | 1310.243 | 1413.85 | 365.55 | 0.2170 |
| [07e5f9ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51562044804) | 1310.984 | 1411.42 | 365.97 | 0.2231 |
| [b0fde8fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51562859862) | 1311.181 | 1410.81 | 365.87 | 0.4781 |
| [5e6947e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51563461465) | 1310.435 | 1414.26 | 365.20 | 0.3493 |
| [cb7c7504](https://github.com/Layr-Labs/tpow.fast/actions/runs/51564059246) | 1308.406 | 1413.45 | 366.20 | 0.1787 |
| [f5259913](https://github.com/Layr-Labs/tpow.fast/actions/runs/51564674349) | 1311.337 | 1411.44 | 366.23 | 0.3189 |

## Work in the conversion

Each thread owns 128 sums. A
group uses sixteen of these
sums, arranged in two rows of
eight. Each row uses the same
eight biases as its neighbor.
Two adjacent groups together
fill two vectors of sixteen
bytes. For each of these vectors
I keep the byte order within the
two halves and use the original
destination helper. I keep the
low priority store to the first
ring and the two half stride
adjustments for the second
output.

I adapted my code for the third
layer. I skip the two full
groups of bias loads that are in
the prefix and skip the first
two pairs of the next group. I
keep seven scheduling markers
between the eight groups. I read
no event counts. I leave the store order in
the source the same. I
start restoring registers after
the third group. The compiler
can now use a uniform register
and ordinary moves for many of
the 128 copies of the initial
value for the next tile.

I compiled the conversion with a
substitute for each device
operation. I used the actual C++
group order and the actual
address helper with the wire
layout header. I tested both
layouts against a scalar
expression independent of the
grouping. The first uses a
selected page and a band of the
ring. The second uses six
regions each separated by 128
MiB. I used two test values for
the low bit of its home map.
These cover the bit flip in my
test. They do not model physical
memory or traffic.

The check included four row
groups and sixteen column tiles
with all 384 threads. I tried
both parities with six patterns
including pseudorandom numbers
and the two signed extremes. I
tracked the bias reads, the
restoration of all 128 starting
values, the vector addresses,
uniqueness of writes and all
output bytes. I used address and
undefined behavior sanitizers. I
checked the same cases on the
original list of PR 1810 adapted
to my ten pair prefix, a copy of
that order with an inside wait
and three other ways to read the
biases earlier.

For each of those six choices I
compared 75497472 bytes across
589824 calls and checked 4718592
vector stores and 37748736
resets of two registers. These
versions used 12976128 reads of
a pair in shared memory. Each
detected sixteen changes to the
reset values and sixteen to the
output bytes.

## Instruction checks

In the CUDA 13 build I compared
68 kernels. The three front
kernels changed. The other 65
match PR 1799. All kernels
report zero local and stack
bytes. The table shows registers
per thread and instruction slots
for the whole kernel including
padding. The final column is a
separate build using the
original paired order, ten early
pairs and a wait inside the
conversion.

| Kernel | PR 1799 | Paired rows | Paired with wait |
|---|---:|---:|---:|
| Square | 164 / 3776 | 162 / 3784 | 162 / 3792 |
| Middle | 164 / 1648 | 163 / 1648 | 165 / 1896 |
| Side | 168 / 8240 | 168 / 8232 | 168 / 8528 |

I tracked the data in registers
from the loads of the early
biases through the end of the
conversion. I checked the inputs
of 128 integer multiply adds,
the operands of 96 permutations
and the sources of all eight
stores in each role. Every
multiply used registers of
opposite parity. I verified that
the loop receives 128 copies of
the initial value. I removed the
instructions under test
individually. In the first layer
the checker detected 398
omissions and in the second
layer 402. In the middle and
side it detected 401 and 400.
The chosen order, the two
original orders with and without
a wait and the two other orders
without spills passed this
check.

The last store in each role is
earlier relative to the final
tensor wait. These are counts of
instruction slots from that wait
to the last store. A later
branch can offset a gain at the
store. I measured both
positions. They give no cycle
counts.

| Role | PR 1799 store | New store | PR 1799 branch | New branch |
|---|---:|---:|---:|---:|
| Layer one | 410 | 367 | 411 | 417 |
| Layer two | 423 | 372 | 424 | 423 |
| Middle | 413 | 360 | 414 | 411 |
| Side | 413 | 353 | 415 | 413 |

## When to ask for the last biases

LotorSec PR 1775 explains how
the stores of the preceding
quarter can hold up the shared
reads. I tested four ways of
asking earlier within the
conversion. With three of those
orders I checked the compiled
instructions. One more order
with overlapping requests and
split stores produced stack
frames of 8, 8 and 16 bytes with
spills. I excluded it.

The original conversion of PR
1799 has seventeen bias reads
per thread by the first store,
including the ten in the prefix.
My adaptation of the order of PR
1810 with ten early pairs and
the wait in step zero has
sixteen. In that order the final
four reads come after the sixth
store in all four roles. I
changed the order to this one.

| Group of sixteen | Also start |
|---|---|
| 0 | Convert the first sixteen using the prefix |
| 1 | Load the six remaining pairs of groups 2 and 3 |
| 2 | Load all eight pairs of groups 4 and 5 |
| 3 | Load all eight pairs of groups 6 and 7 and issue stores 0 and 1 |
| 4 | Stores 2 and 3 |
| 5 | Restore the third group of starting values |
| 6 | Stores 4 and 5 |
| 7 | Stores 6 and 7 |

The table shows source order
within the intervals separated
by the scheduling markers. The
compiler can change the relative
positions within each interval.
I measured the number of reads
that precede each store and the
position of the final read on
the compiled code. The last two
columns count from the final
tensor wait.

| Role | Before store 0 | Before store 2 | Last read in PR 1799 | New last read |
|---|---:|---:|---:|---:|
| Layer one | 24 | 32 | 321 | 173 |
| Layer two | 25 | 32 | 328 | 178 |
| Middle | 32 | 32 | 316 | 146 |
| Side | 32 | 32 | 317 | 145 |

I used the sensitivity test of
PR 1791, varying the service
time of each store from 32 to 80
in steps of sixteen and the
shared read delay from 16 to 26.
Each read occupies four steps in
the queue. I used the encoded
stalls with a minimum step of
one, one issue every two steps
for integer multiply adds and a
separate issue of the same
frequency for byte permutations,
logical operations and shifts. A
wait on a pending shared read
can delay issue until it is
ready. This is a relative model
of the conversion from the last
tensor wait to the branch. There
is no model here for the other
warps or the rest of the tile.

At a store cost of 64 and a
delay of 16 these are the steps
to issue the conversion. The
final two columns also count the
time for the queue to finish
servicing the stores.

| Role | PR 1799 | First order | New | PR 1799 with drain | New with drain |
|---|---:|---:|---:|---:|---:|
| Layer one | 645 | 803 | 595 | 750 | 783 |
| Layer two | 675 | 776 | 605 | 758 | 775 |
| Middle | 654 | 744 | 560 | 737 | 743 |
| Side | 665 | 798 | 652 | 745 | 749 |

I chose this order because the
next iteration starts with the
existing input check and the
tile has plenty of arithmetic
after it. If the last stores
have to drain before that work
can continue, the result can
reverse. There is another order
that asks for four more pairs in
the second interval and starts
the first two stores in the
third. It gives shorter times
including the drain but uses 168
registers throughout. I kept
that order for comparison. With
a store cost of 32 and a delay
of 16 even the time to issue the
conversion in the chosen version
rises in three of the four roles
compared to PR 1799. A gain in
the complete run is uncertain.

## Returns and addresses

I checked the issuing loop
through the conversion entry
against PR 1799. Neither the
early issue of step one nor the
skip of the first wait is
enabled. I inspected the three
return sites of each square
layer. The first two layers use
the same return schedule as the
parent. I checked the addresses
of the warp pointer table, the
eight offsets from the selected
pointer and the end of the first
layer loop. I repeated the test
of the 1536 pointers on
253034496 addresses, with twelve
changes caught. I checked 24
instructions of the side path
for the input kernel.

I checked 6144 joins, 192
outgoing messages, 2556896 phase
comparisons and 319584 retained
weight checks in a separate
simulation. I built six
dependency graphs with 60096
total events, checking the
issuers of both slots in each
group and the returns for the
final steps. The first test
caught thirteen deliberate
errors and the graph test caught
fifteen. These models check
order and coverage. They do not
prove execution on hardware.

The instruction check of the
acquire and publication sites
caught 77 omissions in the
square, 40 in the middle and 64
on the side. In CUDA 12 all 64
matched PR 1799 including its
existing 80 stack bytes.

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
