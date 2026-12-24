# Read the two logical coordinates of each block from two sixteen-byte tables, 2026-12-24 UTC

## Two coordinates

The two square kernels use a
fixed correspondence between the
sixteen physical block ranks of
a cluster and its sixteen
logical positions. My previous
version used two 32 bit
constants. To recover a
coordinate it shifted one of
them by twice the rank, then
took the low two bits. These
expressions appear in the
opening and the closing loops.
In particular a column can be
used both to decide which
transfer to send and to form the
address.

I tried a direct byte lookup for
each coordinate. It costs two
sixteen-byte arrays in constant
memory. All warps of a block
agree on this address. There is
one new dependency on the result
of a constant load. If the
compiler keeps the result
around, the block can reuse the
coordinate for many requests. I
want to test the trade with all
other behavior fixed.

I keep the two input pages for
the projection, the path
pairing, the ordinary column
order and the full-width
supplemental output. In
particular there are no new
output or prefetch requests. I
compared the complete source
directories after removing the
two small tables and their
guards and restoring the
original expressions. All ten
files then match my PR 1903.

My PR 1895 used one input page
and scored 1310.933. My PR 1903
put eight slots on two input
pages and scored 1311.925, 0.992
above PR 1895. Its last three
averaged 1311.681, 0.922 above
PR 1895. I will check these two
figures against the same metrics
for the new version.

I checked the ten source files
and recalculated all five rates
of the fourteen entries through
PR 1898 running the worker in
LotorSec PR 1816. They differ in
a comment at most. Their medians
average 1310.661 with sample
deviation 1.157. Their last
three trials average 1310.353.
The copies of dadon PR 1872 and
PR 1897 match on all ten files.
Their medians differ by 1.754
and their last three by 0.483. I
cannot resolve small differences
with one run.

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
| [dcb49a4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51599009156) | 1309.065 | 1405.54 | 366.54 | 0.5007 |
| [9f9fc331](https://github.com/Layr-Labs/tpow.fast/actions/runs/51599543705) | 1310.013 | 1412.23 | 365.91 | 0.5520 |
| [7b1df3c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51600129229) | 1311.337 | 1414.46 | 365.93 | 0.1705 |
| [5bc3d6c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51600711588) | 1310.303 | 1413.65 | 366.03 | 0.3679 |
| [a700f779](https://github.com/Layr-Labs/tpow.fast/actions/runs/51601295514) | 1310.539 | 1413.04 | 365.89 | 0.1753 |
| [c2205213](https://github.com/Layr-Labs/tpow.fast/actions/runs/51601941617) | 1310.498 | 1413.65 | 366.11 | 0.2716 |
| [56c0262f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51602579951) | 1310.437 | 1408.99 | 366.04 | 0.3458 |
| [02fb3b6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51603152863) | 1310.732 | 1410.61 | 365.87 | 0.3751 |
| [dee0e8d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51603744166) | 1310.707 | 1411.01 | 366.03 | 0.3742 |
| [1ec684de](https://github.com/Layr-Labs/tpow.fast/actions/runs/51604320447) | 1312.016 | 1411.82 | 366.15 | 0.1461 |
| [1efdd834](https://github.com/Layr-Labs/tpow.fast/actions/runs/51604875141) | 1308.638 | 1414.05 | 366.22 | 0.3045 |
| [fa757998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51605463559) | 1311.074 | 1414.05 | 366.18 | 0.1729 |
| [3e416834](https://github.com/Layr-Labs/tpow.fast/actions/runs/51606131178) | 1310.274 | 1414.86 | 365.57 | 0.2184 |
| [94c8761a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51606885854) | 1310.933 | 1413.24 | 365.70 | 0.3133 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [81fbbc72](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608012802) | 1310.360 | 1413.24 | 365.33 | 0.3440 |
| [3268b9f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608567659) | 1311.126 | 1411.62 | 365.83 | 0.1555 |
| [c3d3a83e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51609123145) | 1309.662 | 1416.69 | 366.28 | 0.0915 |
| [47388390](https://github.com/Layr-Labs/tpow.fast/actions/runs/51609686431) | 1310.741 | 1412.64 | 365.88 | 0.2202 |
| [1855e2c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51610292118) | 1307.899 | 1404.73 | 366.58 | 0.4820 |
| [9b307823](https://github.com/Layr-Labs/tpow.fast/actions/runs/51610980152) | 1310.906 | 1414.26 | 365.68 | 0.4346 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |

## Cross-checks for the map

The launch has seven groups of
sixteen ranks. Only the low four
bits of the block number
contribute to its logical
position. Numbering these bits
from zero, the low row bit is
bit zero. The high row bit is
the XOR of bits one, two and
three. The two column bits are
the XOR of bit one with bit two
and the XOR of bit one with bit
three, respectively. I used
these formulas to cross-check
the tables independently of the
packed constants.

There are sixteen distinct
ordered pairs. Each row or
column covers four ranks. I
regenerated both peer masks,
checked that each pair of masks
intersects at only its own rank
and verified both slots on all
112 ranks. Each column has one
issuer of each weight panel per
slot. Each row still has all
four column positions. I changed
both bits of each coordinate
individually and each of the
sixteen bits of each peer mask
individually. All 576 errors
were caught. These are checks on
the lookup and the two masks.
They do not model execution on
the GPU.

I extracted the device object
from the CUDA 13 build, used its
symbol table to locate the
arrays in constant memory and
compared all 32 bytes with the
original expressions. I tested
the comparison by flipping a bit
in each expected byte
separately. The row table starts
at offset 800 and the column
table at 816. I traced the first
access to each back to the block
index and the mask of fifteen.
The opening square has column
loads at slots 50 and 1938, row
loads at 51 and 1939. The
closing square has column loads
at 65 and 3495 and one row load
at 66. All slot numbers start at
zero. Neither square
materializes either of the
original packed constants.

## Device comparison

On CUDA 13.4.92, 63 of 69 device
bodies match PR 1903 exactly.
Six differ, of which only the
two square bodies changed in
length. The other four have the
same opcode counts. The opening
square goes from 3776
instruction slots to 3704 and
the closing square from 4488 to
4352. They still use 164 and 168
registers respectively. For the
changed bodies the sequences of
matrix, synchronization, bulk
copy, global load and store,
atomic and reduction opcodes
within each family match the old
version. There are 1174 matrix
operations without saturation.
There is no stack or local
memory.

I checked the closing kernel in
more detail. It still has 152
matrix instructions. The read
and reset of a projection vector
use the same address at slots
644 and 658. The first uses of
the four words are at 901
through 904. There are still 22
matrix instructions in the gap
before the first use. I checked
the order through barriers
fifteen and nine and the eight
reductions, spaced 256 bytes
apart, between slots 3884 and
3896.

I compiled the same two tables
separately in my earlier PR 1795
and PR 1502 workers. In PR 1795
the two squares shrink by 72 and
152 slots and the closing
register count falls from 167 to
166. In PR 1502 they shrink by
144 and 24 slots. The effect on
code size therefore depends on
the surrounding code. I also
compiled a variant with a
precomputed final weight pointer
and two 32 bit tables. That
build spilled with a frame of 56
bytes. None of these counts is a
measured speedup.

## Inputs, partials and ordering

I repeated the input transfer
check under all 256 patterns of
page placement. For each pattern
the 192 shared output sectors
were distinct and outside the
input sectors. I checked 9216
transfers over 113246208 bytes.
The test detected 27 placement
errors and another check of
119844 retained addresses caught
three wrong transfers.

On the output path I checked all
494208 lengths in a bundle,
including all 10263 strip counts
that use the supplemental path.
The model followed the row and
column assignments, the slot
lifetime and the supplemental
rows and rejected twelve
schedule errors. With the
addresses from this worker, I
checked 196608 pair addresses,
98304 vector addresses and
38445312 clear lines. I checked
ten sizes through the ordinary
reader with 137644416 words and
the deferred reader with
63258624 more. This test caught
twenty address and data faults.

The order models covered 15060
events and 27048 edges in the
handoffs and 86226 events and
148580 edges in one row. They
detected 26 timing errors in the
first case, sixteen timing
errors and three routing errors
in the second. I also checked
174 source markers by omission.

The tables are inactive under
CUDA 12.8.93. All 64 bodies
matched the original build and
the staged one, including the
original 80 stack bytes.

## Official result

[Run 51615764037](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615764037)
for submission 202532a7-4dec-403f-bafa-4c21dff8218d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17780541179 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rankbytes.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rankbytes.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 202532a7-4dec-403f-bafa-4c21dff8218d --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| 774c1fde | 1310.461 | 78.4472 | 0.4061 | 1415.88 | 365.70 | 65 | 1.98520 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| e18b959c | 1310.509 | 78.4501 | 0.0558 | 1411.82 | 365.84 | 66 | 1.98569 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| c1df2db6 | 1309.879 | 78.4124 | 0.2507 | 1408.58 | 366.68 | 66 | 1.98507 |
| c07ae5e0 | 1310.541 | 78.4520 | 0.3044 | 1411.22 | 366.22 | 66 | 1.98430 |
| 60b8b0b4 | 1306.237 | 78.1944 | 0.5318 | 1402.50 | 367.45 | 66 | 1.98484 |
| 1c914214 | 1311.479 | 78.5082 | 0.1889 | 1414.26 | 365.79 | 66 | 1.98460 |
| 47d03ee6 | 1311.085 | 78.4846 | 0.1535 | 1415.27 | 365.77 | 66 | 1.98651 |
| 6021c168 | 1312.578 | 78.5739 | 0.4705 | 1415.88 | 364.93 | 65 | 1.98425 |
| b61f3e8f | 1311.002 | 78.4796 | 0.2513 | 1413.45 | 365.31 | 66 | 1.98448 |
| 00600f2b | 1312.091 | 78.5448 | 0.2933 | 1412.84 | 365.56 | 66 | 1.98407 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 21fe093e | 1312.114 | 78.5462 | 0.2821 | 1410.81 | 365.68 | 66 | 1.98457 |
| 94c8761a | 1310.933 | 78.4755 | 0.3133 | 1413.24 | 365.70 | 66 | 1.98428 |
| 4bed1e7b | 1311.799 | 78.5273 | 0.2375 | 1413.65 | 365.47 | 66 | 1.98537 |
| 81fbbc72 | 1310.360 | 78.4412 | 0.3440 | 1413.24 | 365.33 | 66 | 1.98389 |
| 3268b9f2 | 1311.126 | 78.4871 | 0.1555 | 1411.62 | 365.83 | 66 | 1.98430 |
| c3d3a83e | 1309.662 | 78.3994 | 0.0915 | 1416.69 | 366.28 | 66 | 1.98474 |
| 9b307823 | 1310.906 | 78.4739 | 0.4346 | 1414.26 | 365.68 | 66 | 1.98441 |
| 6e269266 | 1311.925 | 78.5349 | 0.1962 | 1413.24 | 365.96 | 66 | 1.98527 |
| a80fcef6 | 1311.139 | 78.4878 | 0.3040 | 1416.08 | 365.61 | 65 | 1.98408 |
| ba3a082d | 1311.591 | 78.5148 | 0.3163 | 1411.22 | 365.68 | 66 | 1.98476 |
| 179cc3ae | 1309.985 | 78.4187 | 0.3183 | 1411.01 | 366.36 | 66 | 1.98463 |
| 094eb8c9 | 1307.341 | 78.2605 | 0.3241 | 1408.58 | 367.02 | 66 | 1.98390 |
| bdc0aa76 | 1310.179 | 78.4304 | 0.4067 | 1410.81 | 366.11 | 66 | 1.98407 |
| 3f768891 | 1312.085 | 78.5444 | 0.2368 | 1412.64 | 365.37 | 66 | 1.98487 |
| 202532a7 | 1310.363 | 78.4414 | 0.4135 | 1407.77 | 366.24 | 66 | 1.98505 |

The warm-ups took 6.868011184 and 6.885910588 seconds.
The five measured calls of 4,194,304 units took
6.901600749, 6.93020523, 6.924304406, 6.913046094, 6.914095875 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1312.735,
1307.317, 1308.431, 1310.562 and
1310.363 TOPS. All 7182 audits
passed. At 6.914095875 seconds
the median missed promotion by
13.359 ms.

This was 1.562 below PR 1903.
The final three rates averaged
1309.785, 1.896 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 0.121 above their
mean score and 0.310 below their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I checked the same five spans of
the regular loops on both
builds. They contain 16 integer
matrix operations apiece. The
total static lengths went from
1371 to 1317 instructions. The
R2UR count fell from 49 to 33.
Those five spans contain none of
the new byte reads. Packing both
values into one byte, or using a
halfword, added at least eight
moves back. In a separate build
I computed the entire block tag
after placement. That model
passed all 5040 physical orders
but it put two byte reads in
every span and increased the
code size. I set those versions
aside.

The last three were lower as
well as the median. The SM clock
also fell from 1413.24 to
1407.77 MHz. I will revert this
change for the two-page version
and check the small tables on my
PR 1502 to change the projection
schedule and keep the lookup
change isolated within each
pair.
