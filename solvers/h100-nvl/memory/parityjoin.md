# Match the parity of two input pages to reuse the existing projection barriers

## Choosing the pages

I want to retain the low
overhead of two constant loads
followed by an addition in the
regular projection kernel and
avoid an extra page. The ring of
dadon PR 1872 and
Meganpark980320 PR 1875 has
eight slots on a ninth page.
Espitau PR 1885 fits the eight
slots on four of the original
pages, using an XOR for the
placement bit.

My four-slot layout puts a strip
in 24 sectors across four slices
of one page. Four slots span
sixteen slices. To hold eight
strips in the same format one
needs two pages. In the last
three input pages some two have
the same parity. I choose any
such pair during initialization.
Then one table can serve both
pages including the bit that
selects the correct sector
parity. Neither a per-slot
correction nor a new page
measurement is necessary.

The eight slots and a delay of
five visits let me omit the
additional join that my
four-slot version needed. The
projection writers in the fourth
layer can continue with their
regular steps. I retain the load
at step one and conversion at
step three in L3. I also retain
a separate allocation for the
converted values, the original
handoffs at six and five, the
earlier row and column
assignments of PR 1799 and the
complete direct path.

One full GPU bundle has 10296
strips. The final 308 go to the
supplemental pair, leaving 9988
regular strips. I can finish
9983 of these in L3, leaving
five in the ring at the end.
There are 479184 packed units.
The final reader requests 512
bytes for each where it used to
request 2048. The extra cost
includes the read, clear and
pack, and there is a trade
between a larger ring and one
less barrier.

My PR 1888 used an additional
page and scored 1310.437. My PR
1895 put all four slots in one
input page and scored 1310.933,
0.496 above PR 1888. Its last
three averaged 1310.759, 0.679
above PR 1888. The eight slots
in PR 1885 used four input pages
and shared storage with the
partials. It scored 1310.303. I
keep separate storage here.

Timing variation can exceed
these differences. I checked the
files and recomputed all five
official rates on each of 17
entries using all ten files of
dadon PR 1745 through PR 1890.
Their median scores averaged
1310.703 with a sample deviation
of 0.870 TOPS. For 13 entries
with the same worker as LotorSec
PR 1816 through PR 1891, apart
from a comment, the
corresponding values are
1310.626 and 1.196.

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

## One table of offsets

For each group of 32 sectors in
the input page the two possible
starts are four and twelve, with
six sector positions at
intervals of three. The two sets
together are

```
4 7 10 13 16 19
12 15 18 21 24 27
```

Among adjacent pairs starting at
even positions the six beginning
at 0, 2, 8, 22, 28 and 30 avoid
both sets. The mask 0xab on the
sector number includes bit zero
so exactly one member of each
pair has the desired parity.
Bits 17 and 19 of the byte
address give the row group and
bits 18 and 20 give the slot.
Neither slot bit participates in
the mask. I can therefore
precompute the same 48 warp
offsets for all slots. Each
sector has two 2048 byte halves
and each slot has 24 sectors.
The whole ring occupies 96
sectors per page or 768 KiB.

Group the slots by fours and
give each group one page. The
pages all begin at least ten MiB
after the main ring. Only the
next three MiB there are used by
the supplemental pair. This also
keeps all the deferred reads of
the end of one bundle disjoint
from the next opening.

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

## Order without the extra join

Index a projection contribution
by its regular strip s. In a
block with three warp groups
numbered zero through two, a
contribution by group one comes
after its arrival at barrier 15
for that strip. I therefore use
the arrival in s plus one. Group
two waits for it after the first
five multiplies at step zero of
s plus two. Group two reaches
barrier nine at step fifteen.
Group zero joins it at step
fourteen of the same visit.
Groups zero and two also
participate directly in barrier
nine in s plus one after their
contributions to s.

The return of the credit for s
plus three is later than this
join. Each regular row has 16 L4
blocks. Before the credit each
block waits for the publication
of all 48 increments for that
row. The next 16 increments are
the returns. L3 acquires those
at step fourteen of s plus four
and releases the step fifteen
barrier. All contributions to s
are now visible to the L3
readers at step one of s plus
five. The zero stores precede
the publication of s plus five,
before the next L4 use of that
slot in s plus eight.

I preserved the initial clear on
the main stream before both side
streams start. A deferred reader
completes in the opening before
this clear and the recovery path
repeats the clear on retry. Both
readers use the same test for
five raw strips at the end of
the packed prefix. A zero prefix
remains the independent path.

## Checks on the host

I extracted the formulas for the
address tables, slot selection,
projection destination,
conversion and both reader
paths. I substituted host arrays
for loads and stores. An
independent bit placement check
for both page parities verified
196608 pair addresses and 98304
vector addresses. It checked the
assignment of the sixteen
contributors and twelve readers
using the row and column codes.
All 38445312 clear lines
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
detected 26 timing faults.
I separately modeled one row at
fourteen lengths from one to 97
strips. There were 86226 events
and 148580 edges. I checked
133208 order relations,
including each contribution
before conversion and each clear
before reuse. This test caught
sixteen broken dependencies or
counts and three routing faults.
The source order check detected
all 174 missing markers. These
are models and do not test
execution on a device.

## Test of the combined layout

I updated the X1 checker for the
new template argument on the
opening kernel. It extracts the
two table initializations, both
ends of the input transfer and
the input descriptor from this
source. For each of the 256
possible placement patterns I
checked the 768 input sectors
and all 192 output sectors for
bounds, uniqueness, placement
and conflicts. The check covers
both halves of each output
sector. I also tested every 128
byte shift of the start address
within a page. For six patterns
and six turns each I recorded
the values at the input
producers and compared them at
the receiving positions over
9216 transfers and 113246208
bytes. The checker caught all 27
injected errors.

## Native comparison

Against the preceding four-slot
worker that used one input page,
the regular square kernel on
CUDA 13.4.92 went from 4504 to
4488 instruction slots. Its 168
registers and 152 matrix
instructions did not change.
Only the L3 publication still
uses barrier five. I checked the
arrival and wait instructions at
nine and fifteen, the eight
paired reductions with 256 byte
spacing, the load, reset and the
first multiply after the read.
The gap is 279 slots and
contains 22 matrix instructions
in the static listing.

The initial clear went from 344
to 336 slots and the opening
side kernel with the deferred
reader from 8312 to 8280. The
ordinary final reader grew from
4544 to 4760 while its register
count fell from 54 to 48. There
are 69 kernels, 54 byte
identical and none with stack or
local memory. The 1174 matrix
instructions use ordinary
integer accumulation.

The initial build used a
constant ring length of eight
even for the inactive branch in
CUDA 12. This changed two reader
bodies, although this branch
only sees a zero prefix. I
restored the original constants
in the inactive path and reran
the checks. All 64 CUDA 12
bodies then matched the
four-slot control, including its
80 byte frame. The 69 CUDA 13
bodies were unchanged.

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
