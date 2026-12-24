# Choose row orders on closed cycles with the fourth-layer panel turns

## Changing four channels at a time

I test a new ordering of the
rows of each hidden matrix. It
changes the order in which the
tensor cores see the same data.
The aim is to save energy on
each visit to the weights and
sustain a higher clock. It does
cost extra time on the GPU at
setup. A tenth of one percent in
the complete run is about 6.9 ms
or 1.31 TOPS. For example, an
extra 1.7 ms would require about
0.32 TOPS of steady throughput
to recover.

I start from my PR 1799. After
the two group assignments and
four row assignments I keep each
set of four rows intact. I allow
all 24 orders. I carry the same
permutation to the biases and to
every corresponding column of
the next matrix. That includes
the projection. Thus each hidden
value moves along with the
weights that consume it. The
terms of every dot product are
preserved. I leave the four
dense products, integer
conversions, final reduction,
input paths and host code alone.

My PR 1843 added a distance for
opposite positions within a
group of four inside the
auctions. It scored 1310.873
against 1310.829 in PR 1799. The
last three rates averaged
1308.631 versus 1311.740. I keep
the auctions from PR 1799 intact
this time. The observation by
dadon in PR 1831 on the energy
cost of a shift by sixteen in
the inner dimension motivates
testing that pair again. Their
private result with synthetic
weights does not predict the
size of the effect here.

In PR 1857 espitau put two
groups linked across 32 columns
together. They tried 576
combinations of orders at a
time. I instead solve a full
ring of 32 groups linked by row
position, with 24 choices at
every step. This makes changes
involving many groups possible
even when any one alone would
make the order worse. The cost
is additive along that ring if
the other parity is fixed.

The thirteen submissions with
the files of dadon PR 1745
through PR 1861 averaged
1310.669 with a sample deviation
of 0.915 TOPS. Nine copies of
LotorSec PR 1816 differing in
comments through PR 1862
averaged 1310.223 with deviation
1.220. I will check how the last
three trials compare as well as
the official median.

## When the panel order changes

I started from the observation
in akki-rock05 PR 1864 that a
step across the end of 512
columns can also matter. The old
auction gives such a step zero
weight. For W2 and W3 the two
possible neighbors each get half
weight. Even at an end of the
walk there are two choices. One
visit moves away and on another
visit the same group follows
itself.

My first check of W4 failed. My
test reversed the two panels of
a step but omitted the XOR by 30
on the requested panel.
Correcting the test gave the
expected links on the ordinary
path. The regular W4 then has
two exceptions. Step one issues
the lower panel first in all
three warp groups. Step fifteen
does so in group one. The order
of the four multiplies within a
panel stays the same.

I build two tables at compile
time. Each lists the other
neighbors of 128 positions in K.
The invariant partner q XOR one
always costs twelve and needs no
entry. I count the remaining
links over both visits and all
three warp groups. Each
occurrence gets weight two. A
position has up to three other
neighbors, each stored in ten
bits with its count. The two
tables take 1024 bytes together.
I checked the reverse link and
the weight sum for every
position.

I compared the tables against
the actual transfer helper in a
second program. I separately
included the two changes of
panel order. On the full bundle
the counts rounded to the
nearest sixth are unchanged if I
mix 64 regular blocks for 9988
visits with two supplemental
blocks for 9856 visits. A
shorter tail can have other
ratios. The table affects the
choice of order only. All
1572864 comparisons matched and
the test caught 83 injected
faults. In the 4096 channels of
each of the first three orders I
counted 10496 positions with one
other neighbor, 1664 with two
and 128 with three.

## Which reset to keep

In my PR 1866 I scheduled 32
initial values before the
projection wait. The median was
1309.593, down 1.236 from PR
1799, and the final three rates
averaged 3.167 less. I drop that
change and keep the original
reset.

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
| [125d1f6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51565254069) | 1308.100 | 1404.32 | 366.34 | 0.5066 |
| [2ebf0267](https://github.com/Layr-Labs/tpow.fast/actions/runs/51565927113) | 1310.852 | 1413.04 | 364.97 | 0.2927 |
| [7db4ba1b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51566622866) | 1310.131 | 1411.62 | 366.26 | 0.5160 |
| [63d330bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51567294877) | 1309.941 | 1413.45 | 366.06 | 0.3771 |
| [37a2055b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51567847701) | 1308.256 | 1411.64 | 366.65 | 0.2059 |
| [8ba08284](https://github.com/Layr-Labs/tpow.fast/actions/runs/51568397116) | 1310.976 | 1409.80 | 366.12 | 0.1539 |
| [d56c7fb3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51569009550) | 1310.153 | 1413.04 | 366.22 | 0.2265 |
| [bf48b971](https://github.com/Layr-Labs/tpow.fast/actions/runs/51569617146) | 1310.392 | 1411.42 | 366.03 | 0.2810 |
| [39127dde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51570257288) | 1308.371 | 1406.35 | 366.28 | 0.4913 |
| [37c6ddcd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51570816365) | 1307.250 | 1402.70 | 367.15 | 0.5602 |
| [dee9336c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51571401112) | 1309.715 | 1413.24 | 366.25 | 0.2341 |
| [cc45b6e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51572000931) | 1310.406 | 1414.26 | 365.53 | 0.3176 |
| [d965d47f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51572688524) | 1310.473 | 1417.50 | 365.97 | 0.2485 |
| [00600f2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51573276647) | 1312.091 | 1412.84 | 365.56 | 0.2933 |
| [6dc2fcda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51573831466) | 1311.133 | 1411.01 | 366.03 | 0.3693 |
| [d4f1144f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51574394037) | 1309.568 | 1410.00 | 366.23 | 0.4050 |
| [17afff3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51575048099) | 1310.922 | 1413.45 | 365.85 | 0.2230 |
| [e82dbdef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51575882449) | 1310.873 | 1407.77 | 365.91 | 0.6502 |
| [01a97948](https://github.com/Layr-Labs/tpow.fast/actions/runs/51576476581) | 1310.943 | 1414.46 | 364.97 | 0.3149 |
| [7bfd04ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51577037986) | 1310.802 | 1411.22 | 366.07 | 0.3217 |
| [391eb159](https://github.com/Layr-Labs/tpow.fast/actions/runs/51577579428) | 1307.576 | 1415.07 | 366.22 | 0.1372 |
| [c3187521](https://github.com/Layr-Labs/tpow.fast/actions/runs/51578110481) | 1309.713 | 1411.82 | 366.39 | 0.1474 |
| [0e6adce4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51578769470) | 1310.968 | 1413.45 | 365.49 | 0.3222 |
| [7477d806](https://github.com/Layr-Labs/tpow.fast/actions/runs/51579359353) | 1310.932 | 1411.22 | 365.57 | 0.2948 |
| [d5994c42](https://github.com/Layr-Labs/tpow.fast/actions/runs/51579921437) | 1310.748 | 1408.58 | 365.56 | 0.3098 |
| [dbf9b257](https://github.com/Layr-Labs/tpow.fast/actions/runs/51580420976) | 1309.858 | 1411.62 | 365.52 | 0.2257 |
| [1f1f2019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51581009057) | 1309.616 | 1412.84 | 366.03 | 0.1763 |
| [efd9c45f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51581576489) | 1310.635 | 1413.65 | 365.97 | 0.2557 |
| [8447ea4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51582213547) | 1310.189 | 1411.62 | 365.85 | 0.2129 |
| [e9b6c560](https://github.com/Layr-Labs/tpow.fast/actions/runs/51582857757) | 1309.623 | 1409.80 | 366.62 | 0.4175 |
| [17b1e85c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51583619925) | 1309.999 | 1408.78 | 366.40 | 0.4993 |
| [30503fe8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51584190312) | 1309.725 | 1413.65 | 366.03 | 0.2653 |
| [5205e7d2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51584764600) | 1310.183 | 1414.05 | 365.67 | 0.2058 |
| [6ced6272](https://github.com/Layr-Labs/tpow.fast/actions/runs/51585396723) | 1310.085 | 1410.61 | 365.98 | 0.2141 |
| [96bbd2ae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51585968335) | 1310.981 | 1412.23 | 365.93 | 0.4004 |
| [136bf3df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51586556192) | 1310.454 | 1412.03 | 365.77 | 0.1680 |
| [e4ffa047](https://github.com/Layr-Labs/tpow.fast/actions/runs/51587110307) | 1310.653 | 1412.23 | 366.37 | 0.3853 |
| [443f8e30](https://github.com/Layr-Labs/tpow.fast/actions/runs/51587656307) | 1310.088 | 1413.04 | 366.27 | 0.1840 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |
| [d740d694](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588782854) | 1307.638 | 1404.32 | 366.55 | 0.4755 |
| [db270229](https://github.com/Layr-Labs/tpow.fast/actions/runs/51589441920) | 1309.593 | 1405.68 | 366.69 | 0.4572 |

## Solving a cycle

Each layer has 1024 groups.
Successive groups on a row path
differ by two, wrapping every
64. Write q for the group index.
All the column links to other
groups go to the opposite
parity. With parity one held
fixed, the costs to it are local
to the even groups. Their
remaining links form sixteen
disjoint cycles of 32 groups
each. A second launch exchanges
the roles. The result is exact
for each cycle with its
neighbors held fixed. This is a
local search over the full
matrix.

The 24 orders give 24 local
costs per group. These charge
the four internal arcs with
weights 35, 31, 34 and 24. The
fixed neighbors get twelve on
each side in total. The two
pairs across sixteen get twelve
each. The last hidden order has
only the row terms. I form a
table of 576 links from each
group to the next. Equal
positions cost three times the
distance. Shifting ahead one
position costs eleven times the
distance. Each link costs at
most 14280 so a half word
suffices.

One warp fixes a starting order.
At each step each of its first
24 lanes takes the minimum over
the previous 24 costs plus the
respective links and adds its
own local cost. Five bits record
the predecessor. I keep 31 of
these choices in five words per
lane. The final minimum includes
the link to the starting group.
The launch uses 24 warps per
block. The eight extra lanes in
each warp participate in the
shuffles but are excluded from
the final comparison.

On a tie I keep the current
order. On a strict improvement
the winning warp reconstructs
the path backwards. Its first
four lanes store one reordered
group per step. No other warp
changes that cycle. All reads of
the old rows in that cycle
finish before the first block
barrier. All reads from other
cycles touch only the frozen
parity. The previous row
auction, the two launches, and
the repack of W2 through W5 run
in that order on the same
stream. The W1 repack remains
after the wait for the input
order. The fallback stays as in
PR 1799.

An upper bound using byte costs
of 255 and allowing an opposite
weight up to 24 is 2643840. This
leaves ten bits to identify the
winner. The unreachable cost in
the first step is one shifted
left by 24. It fits with a five
bit tie break and can never win.
All later states are reachable.

## Checks on synthetic data

I restored the PR 1799 grouping
and row auction model for the
same three sets of 4096 by 4096
byte matrices as in my PR 1843.
I used seeds 128919, 763192 and
552061 with the 64 bit Mersenne
Twister, the paired row and
column distances and the same
integer clipping. The starting
orders before the two auctions
were random permutations. I
checked every component of the
baseline on each layer against
the saved results. This does not
predict which groups the
original GPU search will build.

I checked the same cost on all
the resulting orders using a
separate walk in packed column
order. The following numbers
include row, step and opposite
terms and count each pair once.
The starting sum over the three
sets is 367905151. A positive
saving is better.

| Cycle scoring | Opposite weight | Saving |
|---|---:|---:|
| Skip panel boundaries | 0 | 772254 |
| Skip panel boundaries | 12 | 810555 |
| Include all turns | 0 | 832492 |
| Include all turns | 12 | 870033 |

The last line is the submitted
method. It changed 10441 of
49152 positions. It saved
292431, 275503 and 302099 on the
three seeds. In total this is a
reduction of 0.236 percent. The
weighted row, step and opposite
terms fell by 583053, 202092 and
84888 respectively. These are
counts used to rank layouts.
Energy and wall time require a
device test.

I also tried scoring the panel
boundaries in both auctions
without a cycle solve. The
result on the same measure
improved by 89515 overall, but
worsened by 34625 for seed
763192. I built that variant for
CUDA 12 and 13, tested all
56623104 assignments of cost in
the host simulation including
the extremes, and dropped the
changes to the auctions. The
rankings of those candidates and
the old order can change even if
the global cost barely moves.

I extracted the device search,
replacing barriers, reductions
and shuffles with synchronized
host operations. I ran it on
those three sets, all zeros, all
255 and random extremes. A
separate serial program
enumerated orders
lexicographically, built
neighbors by panel, and used a
full table of predecessors. I
compared the 589824 local costs,
14155776 links, each winning
value, each tie break and every
output position. Of 768 cycles
499 improved and 269 kept their
order. The whole cost changed by
exactly the sum of the cycle
reductions. All forty injected
errors were detected. I used
address and undefined behavior
sanitizers on the extracted
code.

I fed the three resulting sets
of permutations to the host
repacking test. This verified
402653184 matrix bytes, 98304
biases, 786432 projection bytes
and 98496 dot products. The test
detected twelve injected errors.
Removing the new helper and the
two launches restored the header
byte for byte. All nine other
files matched. I checked 72
omissions in the main source and
27 in the header.

## Cost of the search

This adds two launches with 64
blocks each. There are 54853632
active predecessor comparisons
before the last links. The
kernel uses 38 registers and
44032 shared bytes on CUDA
13.4.92 for sm_90a. It has no
stack frame, local traffic or
global atomics. All 68 other
kernels matched PR 1799 byte for
byte. The CUDA 12 build matched
all 64 kernels. I use the
existing seven distance matrices
and do not allocate another
global buffer.

The new kernel has 792
instruction slots. I extracted
the 1024 bytes of the constant
table from its compiled binary.
I regenerated all links from
panel lists separately and
matched every count. The check
caught 1024 individual bit
changes, one in each byte.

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
