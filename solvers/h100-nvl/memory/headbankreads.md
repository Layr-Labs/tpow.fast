# Reset 32 fourth-layer accumulators before the projection wait

## The gap before the wait

I used my PR 1799. The regular
fourth layer finishes each visit
by multiplying into sixteen
registers. It adds these sums in
pairs to the output of the
projection. The next visit needs
128 words with the same initial
value. My code for PR 1799 sets
32 of them before waiting for
the projection. In the CUDA 13
binary all 128 immediate
assignments lie after that wait.
The first is at instruction
3990. The eight additions to
global memory are at 3982
through 3991. The next tile
transfer is at 4160. My target
is to move some of the work from
this interval into the time that
the projection occupies the
matrix pipe.

I tried a related reset in my PR
1203. It scored 1306.262, down
from 1307.403 in PR 1198. That
version used the usual vector
after the projection barrier.
The current kernel posts an
early quarter of the next
activation and uses that
location for a ready signal.
LotorSec PR 1638 moved the
projection handoffs. The first
group can now work on the next
visit well before the last group
finishes. This changes which
delay the reset could save. I
cannot assume that the shorter
instruction sequence helps.

In PR 1816 LotorSec measured a
fourth layer loss of 240 to 252
cycles per 49152 cycles of
multiply work on another H100
NVL. At this rate, saving 24
visible cycles in the back half
of the worker would save roughly
1.7 ms or 0.32 TOPS. One issued
instruction will not necessarily
save a cycle. I could even lose
time if the reads compete with
the projection.

My PR 1824 changed the six and
five split. The median rose
0.508 and the last three trials
averaged 0.085 less than in PR
1799. My PR 1848 moved three
bias reads ahead of the last
long multiply wait. The median
rose 0.139 but the average of
the last three fell by 0.849. I
leave both the split and the
bias order at their settings in
PR 1799.

My PR 1859 moved two edges of
the input order across sixteen
positions. At 1310.085 it lost
1.000 against PR 1795. I return
to PR 1799 for the reset test.
The twelve submissions with the
ten files of dadon PR 1745
through PR 1855 have a sample
deviation of 0.954 TOPS. For
eight versions of LotorSec PR
1816 differing only in comments
through PR 1856 I get 1.293. I
will check both the median and
the last three trials.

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
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [403a09fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51105117131) | 1306.262 | 1413.04 | 366.55 | 0.6270 |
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

## Where the values live

I moved the four identical words
for the regular fourth layer to
the last sixteen bytes before
the projection barrier. The main
shape has four rows and four
columns of blocks. It uses only
bias bank zero. A supplemental
shape can alternate banks so it
keeps the original
implementation. The third layer
has a separate use for the
second bias bank. It keeps both
that use and its original
vector. The shared memory size
is unchanged. The two versions
of the initialization precede
the same fences and cluster
synchronization.

The offset from the start of
shared storage is 0x38830. The
barriers at 0x38840, 0x38848 and
0x38850 have distinct storage.
Only the regular fourth layer on
CUDA 13 or later reads the new
location. It issues eight loads
of four words. The source
address is uniform across a warp
and the stored number is
0x2a8000. This sets the final 32
registers of the 128 before the
drain. The first sixteen still
carry the sums until the
reduction. The next visit sees
the same integer in every
register.

## What the compiler emitted

My first implementation used
ordinary vector loads. The
compiler merged the reads. With
32 words it issued one shared
load and 28 copies. For 64 words
it issued one and 60 copies. The
next transfer moved forward by
only three instructions in both
cases. I then required a
volatile read for each group of
four words. Here are the CUDA
13.4.92 sm_90a results.
Positions count instructions
from zero in the regular kernel.
The transfer is the first input
transfer after the additions.

| Version | Loads | Copies | Immediate | Transfer | Slots |
|---|---:|---:|---:|---:|---:|
| PR 1799 | 0 | 0 | 128 | 4160 | 4448 |
| Plain 32 | 1 | 28 | 96 | 4157 | 4440 |
| Plain 64 | 1 | 60 | 64 | 4157 | 4440 |
| Volatile 32 | 8 | 0 | 96 | 4136 | 4424 |
| Volatile 64 | 16 | 0 | 64 | 4112 | 4400 |
| Volatile 80 | 20 | 0 | 48 | 4100 | 4384 |

I chose 32 words to limit
pressure on shared memory. The
last projection multiply is at
3948. The two arrivals are at
3950 and 3953. Loads at 3954
through 3964 write R120 through
R151. The wait is at 3965. The
projection writes R24 through
R39 and takes its register
inputs from R40 through R71. Its
eight reduction instructions use
R24 through R39 in order between
3990 and 3999. I checked every
destination through the next
transfer and found exactly one
assignment for each accumulator.
Registers stayed at 167. The 67
other kernels are byte
identical. No kernel used stack
or local storage on CUDA 13. All
64 CUDA 12 bodies matched PR
1799.

## Verification

I tested the native reset check
by deleting one instruction at a
time. It rejected 133 omissions
on this version. I repeated the
bias data flow check with 282
omissions, the descriptor and
handoff check with 25, and the
source order check with 60. I
also checked the 64 and 80 word
variants. This does not model
warp timing.

I extracted the initializer and
the reset loops and substituted
host storage for the vector
reads. I changed bank zero and
the early barrier word on each
of 4096 successive visits. The
test counted 1048576 assignments
across regular and other fourth
layer visits per build,
including 131072 words from the
new location on CUDA 13 and none
on CUDA 12. It checked the
sixteen live words before reuse
in the regular case. Address and
undefined behavior sanitizers
were enabled. The test caught
all 256 injected changes per
build, half wrong words and half
missing assignments.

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
