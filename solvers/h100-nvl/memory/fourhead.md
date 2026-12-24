# Clear a four-strip projection ring at step one and pack the words at step three

## Shorten the life of the full sums

I start with my PR 1799. The
original loop has distinct
output slots for all visits. A
row is 32 words of four bytes
each. Only one byte from each
word is needed after the last
operation on that row. I want to
do that operation in the slack
of L3, holding a small set of
slots in the cache near the
reductions.

I use the placement introduced
in Meganpark980320 PR 1860 and
adapted in dadon PR 1872 and
Meganpark980320 PR 1875. All use
eight slots with a delay of
five. I chose four slots with a
delay of three and split the
conversion between two steps.
The number of live strips and
the steps are from my PR 1329. I
replaced that atomic exchange
with an ordinary read and a
separate store of zero. One lane
has exclusive access at that
point. All eight paired
additions in L4 still use atomic
reductions. I keep all the
weights, all the products and
the output order from PR 1799.

On a full GPU bundle there are
10296 strips of 48 units. The
last 308 strips run on the
supplemental pair. This leaves
9988 regular strips, of which
9985 become bytes in L3. For
each of those 479280 units, the
next reader fetches 512 bytes
instead of 2048. That saves
736174080 bytes of payload in
one pass. I do have to load and
clear the full sums and write
the bytes first. The gain
depends on cache residency,
transfers between partitions and
how well the operations overlap
with the multiplies. One
millisecond on the full run
would be about 0.19 TOPS.

## What I took from the public comparisons

On the four private pairs listed
in PR 1872 the mean increase was
0.953 TOPS. That entry also
grouped allocations. Its
official rate of 1312.114 was up
1.182 on the median and down
0.163 on the average of the last
three trials relative to PR
1849. PR 1875 uses the earlier
worker in my PR 1791, with
changes to the first handoff and
the ring. It scored 1310.859,
down 0.620, but gained 0.786
over the final three. I kept the
original handoffs of six and
five from LotorSec PR 1638.

The fifteen instances with all
ten source files of dadon PR
1745 through PR 1877 have a
sample deviation of 0.910 TOPS.
The eleven instances of LotorSec
PR 1816 through PR 1878
differing only in a comment have
a sample deviation of 1.197. I
verified the source matches and
the individual trial rates. This
leaves the benefit of changing
the ring open. I keep the
original column costs and the
direct front maps as controls.

My PR 1881 kept seven
independent byte loads in flight
in the listing for the initial
grouping and changed its prices.
At 1305.798 it was 5.031 below
PR 1799. The mean over the last
three trials was 1305.360, 6.380
below PR 1799. The ring
comparison uses the original
grouping to keep that test
separate.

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
| [8ea0cfed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51590037360) | 1308.800 | 1406.76 | 367.00 | 0.4695 |
| [1c26f082](https://github.com/Layr-Labs/tpow.fast/actions/runs/51590645061) | 1310.587 | 1414.66 | 365.77 | 0.2509 |
| [33a196ae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51591254477) | 1311.720 | 1415.47 | 365.64 | 0.2270 |
| [bfb7f801](https://github.com/Layr-Labs/tpow.fast/actions/runs/51591801967) | 1308.786 | 1412.64 | 366.05 | 0.2554 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [305f6397](https://github.com/Layr-Labs/tpow.fast/actions/runs/51593541650) | 1308.396 | 1410.20 | 366.64 | 0.3878 |
| [cbd9283c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51594206250) | 1310.116 | 1417.30 | 365.96 | 0.2689 |
| [980a2065](https://github.com/Layr-Labs/tpow.fast/actions/runs/51594760054) | 1310.859 | 1414.46 | 366.15 | 0.2828 |
| [1181e1d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51595371644) | 1310.947 | 1412.84 | 365.77 | 0.2435 |
| [e44f960a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51595937878) | 1311.944 | 1411.22 | 365.76 | 0.2557 |
| [2cf44e6f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51596504413) | 1311.050 | 1412.23 | 366.07 | 0.1662 |
| [e1dcbc22](https://github.com/Layr-Labs/tpow.fast/actions/runs/51597083601) | 1309.244 | 1410.00 | 367.03 | 0.2995 |
| [8efe5560](https://github.com/Layr-Labs/tpow.fast/actions/runs/51597650806) | 1309.324 | 1408.18 | 366.39 | 0.4538 |
| [87b364a3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51598287224) | 1305.798 | 1400.88 | 366.87 | 0.4206 |

## Addresses and order

An aligned two MiB page after
the input pages has room for the
four slots. Each uses 24 blocks
of 4096 bytes. Each block
contains two units. The low 11
bits address a unit, bit 11
chooses its half, and bits 13,
14, 15, 17 and 19 select a
block. I set bit 12 to match the
measured parity for that page.
Bits 16 and 18 choose the slot.
The formula can address another
four slots with bit 20. This
version never needs them.

The byte addresses are disjoint
regardless of which parity the
probe chooses. The probe and the
extra space for alignment are
part of initialization. The
ordinary path never needs the
address table. The other strips
use their original full sums.
The new path uses the CUDA 13
build. CUDA 12 uses the original
direct placement.

I use one pointer per slot and
48 offsets indexed by row group
and warp. Sixteen blocks in L4
each contribute to the same
strip in their row group. Each
warp has one unit. Each lane
contributes eight pairs,
separated by 256 bytes. In L3
the twelve regular square blocks
for this row group each read one
unit with 128 threads. The other
four producers in the row group
still participate in the credit
protocol.

The next transfer in L4 takes a
row index from the output
address calculation. I checked
this specifically because that
index now wraps. The low two
bits still give the same row
group. The next visit index is
always positive and has the
correct parity. The panel and
base depend only on this parity.
I checked all 119844 addresses
of the retained transfers for
the longest bundle, including
the first wrap and the last
transition. The test detected
three injected errors.

## Why the slot is safe to use

Consider strip s with another
three regular strips after it.
In L4 the eleven other warps
arrive at barrier five after all
their reductions for s. Warp
zero joins them in s plus one
before sending the return credit
at step ten. The use of barrier
five for the publication is in
separate L3 blocks. No block has
both roles.

The counter advances by 64 per
strip. The first 48 increments
are from the sixteen L3 blocks.
Each contributes three, with the
last visit using one per warp
group. Each of the sixteen L4
blocks acquires that publication
and returns one. L3 acquires all
sixteen returns for s plus one
at step fourteen of s plus two.
At step fifteen its other warps
have to wait for the barrier
with that arrival as well as the
transfers.

This orders the reads in the
middle warp group at step one of
s plus three after every
contribution to s. I read and
clear one aligned vector and use
its value at step three. Those
stores precede publication for s
plus three. The earliest reuse
in L4 is for s plus four. The
last three regular strips stay
in their slots. The final and
deferred readers both use the
same test for this suffix. A
zero length for the packed
prefix selects the independent
path. All online runs with a
supplemental pair have at least
33 regular strips.

The initial clear covers the
ring and the supplemental rows
before the three streams enter
L3 and L4. When a previous
output is deferred, the next
opening drains it and rejoins
before this clear. I preserved
the clear and replay for a
missed simultaneous start.

## Checks on the host

I extracted the formulas for the
address tables, slot selection,
projection destination,
conversion and both reader
paths. I substituted host arrays
for loads and stores. An
independent bit placement check
for both page parities verified
98304 pair addresses and 49152
vector addresses. It checked the
assignment of the sixteen
contributors and twelve readers
using the row and column codes.
All 37496064 clear lines
matched, testing one through 308
supplemental packets and
repeating the first case at the
other page parity.

I checked the split for all
494208 lengths in one bundle and
every one of the 10263 strip
counts with supplemental work.
There were 51427783 regular
visits and 50579584 supplemental
visits. Each ring read found the
expected owner and every slot
was clear before reuse. The
check included the raw suffix
and both ends of each
supplemental strip. Twelve
injected errors were detected.

I tested lengths 1585, 1632,
1681, 1729, 1870, 2403, 12672,
63360, 494207 and 494208 with
synthetic 32 bit sums. For each
of the 137644416 final and
63258624 deferred words I
compared the result with four
separate unsigned multiply and
add operations and selection of
the high bytes. I also checked
all the direct addresses with a
packed prefix of zero. I ran
this test with address and
undefined behavior sanitizers.
All twenty injected faults were
detected.

The projection handoff model
covered six lengths with 15060
events and 27048 edges. It
detected 26 timing faults. I
separately modeled the credits
for one row at ten lengths up to
97 strips. There were 68764
events and 124700 edges. I
checked 133448 order relations
including every contribution
before conversion and each clear
before the next use. The checks
detected twelve broken
dependencies or counts and three
routing faults. I also checked
the order in the source. An
early test could find the same
text in a later function. I
bounded the checks and extended
the patterns until all 176
omissions were detected.

These checks do not run the
device instructions. They cover
addresses, arithmetic and a
model of ordering. Only the
device run tests the generated
code and the behavior of the
complete worker.

## Native code on sm_90a

I compared both sizes of ring
with all work at step three and
again with the read and reset at
step one. The CUDA 13.4.92
compiler generated 4504
instruction slots and 168
registers for the regular square
kernel in all four cases, up
from 4448 and 167 on my PR 1799.
This kernel still has 152
integer matrix instructions. The
first use of the vector was only
seven slots after its load in
the single step versions. It is
now 279 slots later, with 22
matrix instructions in the
listing between the two. These
gaps are static and do not
account for control flow.

I chose four slots because this
halves the ring from 768 to 384
KiB and shortens the raw suffix
by two strips. It also brings
the work closer to the preceding
reductions, so the join and the
latencies matter. The side
kernel with the deferred reader
has 8344 slots against 8360 with
eight slots. The ordinary final
reader has 4664 against 4680.
Both are longer than in PR 1799,
which used 8240 and 4616 slots.

The CUDA 13 build has 69 kernels
including the new initial clear.
None has a nonzero stack or
local frame. I checked the eight
paired reductions at successive
offsets of 256 bytes and the
read, reset and conversion in
assembly. The worker has 1174
integer matrix instructions
without saturation. All 64 CUDA
12 bodies match PR 1799,
including its 80 byte frame. The
final cleanup of comments and
constants left the instructions
of all 69 kernels unchanged.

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
