# Read the closing distances ahead of the proposals with row pairs priced at 44 and 20

## Why adjust the first search

The goal is to reduce switching
inside the four dense products.
In PR 1871 akki-rock05 reports
that on a private GPU the first
two rows and the last two rows
of each group matter more as
pairs than rows one and three.
This fits a pattern I can
measure without a GPU. On
similar distances I can reduce
the differences on those two
links by about 22 bits per pair.
I want to keep much of that gain
while doing less damage to the
other links and keeping the
scoring cheap.

I use my PR 1799. The initial
search groups the rows four at a
time and builds 32 chains of 32
groups per matrix. I change
the initial prices and issue
the closing reads earlier. The
weights on the four edges around
a group are now 44, 20, 44 and
20, down from 50 on the two most
expensive links in PR 1871. The
repeated weights let me score
the eight orientations with two
sums.

The later auctions stay at 35,
31, 34 and 24. They still charge
twelve for steps in the inner
dimension. I keep all their
original candidates. The aim is
to let those assignments correct
any large imbalance after
building the chains. My
calculation of the input order
and the front and back schedules
stay at PR 1799.

## A price in two parts

Let x be the sum of the first
and third distances in a cycle
of four and y the sum of the
other two. One orientation costs
44 x plus 20 y and the other 20
x plus 44 y. The minimum divided
by four equals eight times the
perimeter minus three times the
absolute difference. I use that
expression when proposing a
group. I multiply by three and
subtract eight times the sum of
the four row prices. Each price
is at most 765. The resulting
signed score is between minus
24480 and 24480. Adding 65536
keeps every key positive and
leaves room for the row index.
When the main rounds finish, I
also use 44 and 20 for the final
two edges of each remaining
group.

During orientation I only need
the price above the minimum. The
choices numbered 0, 2, 5 and 7
charge 44 on the first and third
links. The other four reverse
those prices. The first minimum
is therefore 0 if x is at most y
and 1 otherwise. Four penalties
are zero and the remaining four
are 24 times the absolute
difference. The usual discount
of half the mean penalty becomes
one quarter of that difference
in price.

The two sums are each at most
510. The discount ranges from
zero to 3060. I add 3072 before
subtracting it. This constant is
the same across all groups and
is removed with the discount for
the closing step. The stored
prices range from 12 to 12252.
Four link costs at 30 times 255
plus that upper bound give
42852. Eight at 14 times 255
give 40812 with the same bound
included. Both fit in the two
half words used for the chain
search.

The order is a permutation
regardless of which price wins.
Resolving competing claims,
appending groups, handling the
tail and assigning the last 32
positions are unchanged. Each
row moves with its bias and with
its matching column in the
following matrix. The last layer
carries the change into the
projection. No term in any
product is omitted, and the
final values and their order
remain unchanged.

## What happened on the device

I checked the eight paired
comparisons in PR 1871. The
listed differences have a mean
of 0.750 TOPS and a sample
deviation of 1.207. Those pairs
are against the older base. The
difference between the two
reported means for the direct
comparison was 0.453. The
official score of 1311.078 was
0.211 below its direct parent in
PR 1864. The last three rates
averaged 1311.409, up 0.041. I
cannot infer that the different
prices made the worker faster.
This motivates keeping the final
assignment and the rest of my
worker the same and checking a
milder change.

My PR 1874 scored 1310.116, a
drop of 0.713 from PR 1799. The
final three averaged 1310.664,
down 1.076. On reconstructed
orders the cost of the same
layouts fell by only 92692
across six cases, or 0.01423
percent. This is well below the
0.236 percent on random starts.
I dropped the extra launches.
Here I use the initial search
itself to change how the weight
bytes are paired. I issue the
eight closing reads early to
reduce the wait inside that
search. One millisecond over the
full run is about 0.19 TOPS. I
have no local device timing to
separate the two effects.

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

## Testing the layout

I replaced the random starts of
my PR 1874 experiment with a
reconstruction of the search
from PR 1799. The original
starts were adequate to test the
cycle solver, but gave it too
much room to improve. I used the
same three sets of matrices,
with seeds 128919, 763192 and
552061 for the 64 bit Mersenne
Twister. For each of four layers
I filled a 4096 by 4096 byte
array with successive 64 bit
words. I counted differing bits
between rows and between
columns. I subtracted 15744 from
each count, divided by four
rounding down, and clipped to a
byte. I used the column tables
for the last three matrices as
in the worker.

For each row I kept four entries
per lane and took the best 32. I
recomputed these lists on rounds
four and seven, counting from
zero. I reconstructed all eleven
rounds of proposals, conflicts,
greedy completion, the 32
chains, the final assignment and
the two types of auction from PR
1799. The order of appends on
the GPU depends on the
scheduling of blocks. I first
used the proposing row index
within a round. I also shuffled
all the resulting groups as a
stress test. I used both
arrangements in selecting
weights.

I tested 40 and 24, 44 and 20,
48 and 16 and finally 52 and 12
on the opposite pairs. I
compared the result with a
variant using the 50, 20, 50 and
12 from PR 1871 for the grouping
and the chains. That comparison
still uses my original auction
for the final steps. The other
changes in PR 1871 were absent.
All versions used the same three
input sets. With the new weights
on the links in PR 1871, the
cost including the column links
fell by 0.374, 0.511, 0.475 and
0.256 percent respectively. With
the original weights all four
changes increased the cost. The
rise at 44 and 20 was 0.445
percent. The two estimates
disagree on whether changing the
price is worthwhile.

For both measures I kept the
shift and identity weights at
eleven and three. I used weight
twelve for the steps with the
turns from PR 1874 and for the
links across sixteen. Each
column pair counts once.

For a separate check, I shuffled
groups only within each of the
eleven rounds with the 32 bit
Mersenne Twister. The two starts
used the matrix seed plus the
layer number, and that value
plus 1000033. The final greedy
groups stayed at the end. I
counted the actual differing
bits before clipping. These are
averages per link across the
three sets, four layers and two
orders. The first column of
results averages the two pairs.
The next covers the other two
edges within the group. The last
covers the links that advance
one position on the next group
of the chain.

| Group and chain | Pair | Other | Advance |
|---|---:|---:|---:|
| Original | 16096.73 | 16121.13 | 16275.90 |
| 50,20,50,12 | 16074.66 | 16159.13 | 16282.77 |
| 44,20,44,20 | 16079.68 | 16143.96 | 16279.10 |
| 48,16,48,16 | 16076.29 | 16152.87 | 16280.65 |

I chose the third row. Compared
with the original, the cost at
the PR 1871 weights fell 0.540
percent. The original measure
went up 0.428 percent. The signs
held in all six comparisons.
These are two orders for each of
three matrices per layer, so the
six comparisons are correlated.
None measures power or time.

I also tried two candidates per
group of sixteen in the first
auction following the
observation in akki-rock05 PR
1864. It was the best of six
choices on the random starts.
Using the first two arrangements
on the reconstructed PR 1799
order, it reduced the original
measure by only 0.020 percent
including the turns and opposite
positions. It added 568 slots to
that auction and 40 to its cost
calculation in CUDA 13. I left
it out.

## Arithmetic and packing checks

I extracted the new price and
orientation code from the
kernel. A separate checker
enumerated the eight orders and
computed the four weighted edges
for each. I tried all 511 by
511 pairs of sums with five
cases each and a million more
random cases. All 2305605
proposals and 18444840 prices
agreed. I tested the prices at
40, 44 and 48 with
address and undefined behavior
sanitizers. Each detected twenty
injected errors.

The repacking check used the six
permutations for 44 and 20 from
the first two arrangements. It
checked 805306368 weight bytes,
196608 biases, 1572864 bytes of
projection weights and 196992
dot products. I verified the
packing order and detected all
twelve injected faults. I
matched the eight unmodified
files and checked the launch and
occupancy queries, the search
and the repack in source order.
The check caught 76 omissions in
the main file and 55 in the
header.

## Issuing independent byte reads

Each lane tests eight choices
for the open end of a path. The
row at the other end depends
only on the lane. The closing
distance can be read as soon as
both indices are known. With two
prices and the old load
placement I saw the first
mention of the destination
register after just three or
four instructions on each read.
At most one of the eight values
was live in the linear listing
at a time.

I split the loop in two and
tested a guarded C++ load, a
guarded inline load and an
unconditional inline load. The
peaks were two, one and seven
respectively in the CUDA 13
build. I chose the third. The
first seven loads now have gaps
of 44, 117, 228, 133, 75, 154
and 177 slots. The last still
has three. I measured gaps in the
listing. Hardware latency is
unknown. Reusing the shuffled
endpoints saved 120 slots but
increased the register count to
110. Putting all eight reads
into a single block of assembly
also used 110. Selecting an
address of zero relative to the
table for unused entries in that
block reached eight live values
but the shortest gap was still
three.

The two masks of 4095 and the
zero values for missing entries
keep every index in the matrix.
The largest offset is 16777215.
The distance table is immutable
for this entire kernel. I leave
the original validity checks and
order of updates in the second
loop. This can spend extra
bandwidth on entries that do not
score. It may also need another
shuffle to get the same
endpoint. I would expect the
gain from the new schedule to be
confined to setup.

I extracted both loops,
replacing the shuffles with
array lookups and the PTX with
reads from a byte array. A
separate serial check covered
921600 lane states and 814094
valid proposals for each of the
first three versions under
address and undefined behavior
sanitizers. The checks found 32
injected changes to the chosen
rows and score and 24 to the
reads, results and validity
checks for individual proposals.

## Native comparison

For sm_90a and CUDA 13.4.92, the
row grouping kernel went from
6392 to 6232 slots against PR
1799. A build with just the
price change used 6144. The
submitted version keeps 106
registers, 48128 bytes of shared
memory and no stack frame or
local loads or stores. There are
79 shuffle instructions instead
of 63 and 337 branches instead
of 322. The other 67 kernels
matched PR 1799. With CUDA
12.8.93, the size went from 6400
to 6240 slots and the other 63
kernels matched. I checked the
1174 and 886 integer matrix
instructions respectively. No
saturation was enabled.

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
