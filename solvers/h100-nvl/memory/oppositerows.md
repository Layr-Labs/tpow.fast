# Put opposite members of each group in different row passes

## Cost of a fixed neighbor

Can we make the repeated integer
multiplies use less power by
changing the order of the
channels? I test that on my PR
1799. The goal is a small
fraction of one percent in the
complete run. The GPU does
exactly the same dense matrix
work. The proposed change acts
only during preparation. It
changes no host work in the
timed trial.

I studied the ordering in dadon
PR 1745. It scores three
distances omitted by the two
assignment steps in PR 1799. In
the first of those distances the
same group of four channels
contributes both endpoints. In
the four row passes of PR 1799
the two endpoints would be
changing together. A local cost
computed with the old neighbor
would be stale after the
assignment.

I previously tried using all
three shorter distances
together. In my PR 1812 I used
four shifts and then two rounds
of final ordering with all 24
orientations available inside
each group of four. The worker
scored 1310.645. It fell 0.184
from PR 1799. Its final three
trials averaged 1.111 less. It
had a narrow spread of 0.1083
percent. That test used eight
additional launches for the two
rounds. I drop those launches
and the two shortest distances.
I use a simpler assignment of
colors and lower the weight for
the one distance I keep from
sixteen to twelve.

In PR 1831 dadon reports tests
on a different H100 NVL
suggesting a role for the column
distance at sixteen. The same
note reports that the tests of
PR 1815 were subject to a change
in the CPU instructions. The
newer comparison using VNNI
throughout gave 0.030 with an
error of 0.290 over PR 1745 on
their card. The PR 1831 score on
Yukon was 1310.976, down 0.166
from PR 1745. Those are tests of
a different worker and include
other changes. I treat the
measurements as leads.

I also checked the negative
tests reported by akki-rock05 in
PR 1833. Their eight sets of 512
rows with a weight of eight lost
0.85 TOPS and added 5.5 W in a
private test. They reported no
separate trial times. Their
chosen public worker made nine
changes to PR 1790, and scored
0.019 lower on the public card.
The note gives driver 620.70.06.
I checked 595.112.07 in the
official record. My version uses
four sets of 1024 rows and two
additional compiled load sites.
There is no extra launch or
workspace.

In my PR 1838 I tried requesting
the skipped side panels during
steps 14 and 15. It scored
1310.473. The median fell 0.356
and the last three trials
averaged 1.387 below PR 1799.
The clock actually rose 2.84
MHz. I keep PR 1799 without the
extra requests for this test.

I checked the ten files of the
eight entries matching PR 1745
through PR 1834. Their scores
had a sample deviation of 0.984
TOPS. A gain of one TOPS
requires about 5.3 ms over a
whole trial and will be
difficult to identify from a
single pair. I compare the
median against 1310.829 in PR
1799 and the last three trials
against 1311.740. I want to see
whether reducing the extra
column cost pays for the
increase in the old cost and the
time spent in the row
assignments.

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

## Four sets

Let q be the group number from
zero to 1023. The existing group
color g is the low bit of q XOR
the next bit. For row pass c set
the position inside group q to c
XOR twice g. For each c every
group contributes one row. All
four members appear over the
four passes.

All the external neighbors have
the other group color. The two
row links across groups either
keep the position or rotate it
one way. The column links across
groups keep the position. The
selected position in a
neighboring group differs by
two, so no external link joins
selected rows. Inside a group
each possible pair joins
different passes. I kept the old
compile time test for both
directions of the group links
and added checks on all 4096
slots. The test of one bit
flipped in q suffices for any
neighbor of the other color.

The assignment of entire groups
happens first. Its rotations and
reflections preserve the two
opposite pairs as unordered
sets. Thus the new column term
makes the same contribution
throughout that phase and need
not be included in its costs. In
the row assignment I add twelve
times the cost of the column a
XOR two, only where the next
matrix of 4096 columns by 4096
rows exists. The last layer uses
the same slot mapping without
the new term. The maximum row
weight is 35 plus 31 for the two
local neighbors, 28 across
groups, 24 for the two column
links and twelve for the new
link. Hence 33150 is an upper
bound on the row cost at 255 per
unit. It fits in a half word. I
checked this bound both at
compile time and in a uniform
maximum cost test.

I verified that a XOR two
becomes K XOR sixteen within
each physical 32 byte step. I
checked the actual mapping in
both directions and the
resulting offsets across
16777216 positions of the weight
matrix. A separate count checked
133632 directed links over four
layers, including 12288 new
diagonal links and 10752
second column neighbors. I
checked both directions and
omitted the boundaries. All eight
injected faults were detected.

## How I selected the weight

I used three independent groups
of four random 4096 by 4096 byte
matrices with fixed seeds
128919, 552061 and 763192. I
formed all four row and three
column distance tables, taking
the column matrices directly
from the corresponding
transposes. I counted differing
bits with XOR, subtracted 15744,
divided by four with rounding
down and clipped to a byte. I
used the same starting order for
each pair of tests. These
experiments isolate the
auctions. They omit the earlier
chain search.

The first starting order is a
shuffle. The second and third
are the result of performing one
and two complete rounds of the
control assignments on that
shuffle. From each start I ran
the same assignment of groups,
then one set of four row
assignments with the alternative
colors and weight. I also ran
the original code with the old
sets as a control from that same
point. I checked every result is
a permutation and each operation
does not increase its own
objective.

The table reports mean
percentage change from the
original control at the
corresponding starting point. I
measured the old objective and
two versions with the added
distance at weights twelve and
sixteen. A smaller value means
fewer weighted differences.

| Prior rounds | Search weight | Old | With twelve | With sixteen |
|---:|---:|---:|---:|---:|
| 0 | 0 | 0.46671 | 0.44073 | 0.43316 |
| 0 | 12 | 0.99955 | -0.18277 | -0.52745 |
| 0 | 16 | 1.43753 | -0.12380 | -0.57898 |
| 1 | 0 | -0.07507 | -0.08732 | -0.09089 |
| 1 | 12 | 0.37112 | -0.50921 | -0.76504 |
| 1 | 16 | 0.74455 | -0.48221 | -0.83872 |
| 2 | 0 | -0.07311 | -0.06120 | -0.05774 |
| 2 | 12 | 0.28337 | -0.40311 | -0.60241 |
| 2 | 16 | 0.64719 | -0.38219 | -0.68105 |

I tested weights of zero, eight,
twelve, sixteen, 24, 32, 48, 64
and 96. Weight twelve reduced
the cost evaluated at twelve on
all nine comparisons. It reduced
just the new distance by 11.18,
8.49 and 6.58 percent on average
at the three starting points.
The old objective got worse on
each. If the true weight is only
eight, this choice increases the
combined cost by 0.185 percent
on the shuffle. A search weight
of sixteen helped more under the
heavier metric but hurt the old
objective more. I chose twelve
for a test on the GPU. These
cost changes cannot predict the
measured rate on their own.

## Compiled results

Only the individual row cost and
row auction routines changed
among the 68 kernels on CUDA
13.4.92. All have zero stack and
local bytes. I counted the
following static instruction
slots including padding and all
global load sites.

| Code | Slots | Registers | Shared bytes | Load sites |
|---|---:|---:|---:|---:|
| Cost in PR 1799 | 496 | 48 | 9216 | 20 |
| This cost | 552 | 48 | 9216 | 22 |
| Auction in PR 1799 | 704 | 51 | 13312 | 35 |
| This auction | 696 | 51 | 13312 | 35 |

A separate build using the
original sets only in the fourth
layer with a weight of sixteen
for the new distance in the
other layers used 64 and 58
registers. Its cost routine had
592 slots and 26 load sites.
With the new sets on all four
layers and weight sixteen I got
48 and 51 registers again. I
kept the simpler indexing. Both
host suites passed and all 64
CUDA 12 bodies matched PR 1799
including its 80 stack bytes.

## Checking the assignments

I extracted the four device
routines for a host replay of
the algorithm using C++
coroutines at barriers and
reductions. I randomized the
order of threads between
synchronization points. I
checked complete cost matrices
and bucket minima against a
separate scalar computation,
with random symmetric data, all
maximum costs and all zero
costs. I varied the iteration
limit across zero, one, two,
three, seven and forty. For open
paths I separately walked the
ownership links and compared the
result of closing each path. I
compared the result of each
cycle decision against the cost
over the whole layer and checked
that every channel occurs
exactly once.

The simulation checked 56623104
cost entries and 1966080
candidate minima in 4272 blocks.
I ran 288 tests of row
assignments. The longest open
path over the entire test
program had 526 links. I checked
scratch use and order in the
launch code. I injected 32
errors in the cost, buckets and
assignments, all detected. I
applied the permutations to the
actual repacking index
calculations with CPU loads in
place of device transfers. That
included 786432 bytes and 12288
sums at the input, 402653184
hidden weights, 98304 biases,
786432 projection bytes and
98496 dot products. The check
caught twenty deliberate errors.
Both models used address and
undefined behavior sanitizers.
These tests check addressing and
data flow. They cannot verify
execution time or the behavior
of GPU barriers.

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
