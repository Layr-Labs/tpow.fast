# Read three more bias pairs during the last multiply of layer four

## When to read the next bias

I studied the regular fourth
layer of my PR 1799. The bias of
a column does not change between
visits. Each thread needs 32
pairs of bias values. Five
persist from the first visit and
27 are read during conversion. I
move three of those 27 reads to
the last step of the main
multiply. These pair numbers are
five, six and seven starting at
zero. The first two sets of
sixteen accumulators then have
all their bias loads issued
before the wait. I leave the
five retained pairs alone.
Keeping all eight indefinitely
would lengthen the life of six
more registers across the entire
inner loop.

This tests a possible delay in
the fourth layer. In PR 1816
LotorSec reported 240 to 252
lost cycles on layer four per
visit versus 49152 cycles of
multiplies. Their tests used
another H100 NVL. PR 1638
explains the placement of the
three projections around the
beginning and end of the visit.
The first projection matters
because group one must wait for
group two to queue it. My PR
1824 changed that split and gave
1311.337 TOPS, up 0.508. Its
last three rates averaged 0.085
less than PR 1799. I return to
the original six and five split
and try to shorten the
conversion instead. A reduction
in the visible delay of 25
cycles in the back half of the
work would be worth about 0.33
TOPS or 1.8 ms in a full trial.

I tried four ways of ordering
the bias reads among the
multiplies of the conversion
itself. I varied the intended
distance from fetch to use
between four and six pairs. I
tried explicit multiply and pack
instructions. All four builds
produced the same 68 compiled
kernels as PR 1799. I omitted
these edits. Moving the reads
across the final wait for matrix
work gave a different result.
Only the regular square kernel
of the last two layers changed.

I tested a different setup in my
PR 1843, adding the distance
between opposite positions
within each group of four. It
scored 1310.873 against 1310.829
in PR 1799. The final three
averaged 1308.631 versus
1311.740. The discrepancy and
the 0.6502 percent spread argue
against keeping the change on
the strength of the median. I
return to PR 1799 as my control
here.

I verified nine entries with the
files of dadon PR 1745. Their
median scores had mean 1310.770
and sample deviation 1.045. The
five versions of LotorSec PR
1816 through PR 1840 differing
only in comments had mean
1310.139 and sample deviation
1.671. Even a useful change can
fall inside this variation. I
will compare the median against
the control and check the last
three trials separately.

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

## Bias storage

The regular square uses bank
zero on every visit. The first
tile already loads the shared
bias array. The earlier loads
require neither a new copy into
this array nor another barrier.
Each pair starts at the bias
base plus 32 times the pair
index plus eight times the low
two bits of the thread index, in
bytes. The last of the extra
reads ends at byte 255, counting
the first byte as zero. They
read no accumulator. All reads
of the accumulator in the
conversion stay after the final
wait.

Five pairs are loaded on the
first visit. The following three
are loaded on every visit before
the wait. The original
conversion still takes the first
pairs by index. It now takes the
first eight there and reads the
remaining 24 from shared memory.
The middle and side roles have
the same behavior as before. On
CUDA 12 the number of extra
reads is zero. In the alternate
source path with persistent bias
disabled the two bounds are
equal so there is no new loop.

## Compiled results

These are four builds of the
square kernel on CUDA 13.4.92,
compared with PR 1799. I counted
register use, all instruction
slots including padding and the
span from the wait for the last
multiply to the first projection
instruction. I also measured the
number of instruction slots from
each nonpersistent bias read to
the first multiply using it. The
table shows the minimum and
median for those 27 pairs. These
are static distances. The vote
positions refer to source
order. The vote lets an early
quarter of the next input use
space from the current visit.

| Fresh reads before wait | Registers | Slots | Span | Minimum | Median |
|---|---:|---:|---:|---:|---:|
| None | 167 | 4448 | 298 | 20 | 34 |
| One after the group one vote | 166 | 4448 | 294 | 7 | 36 |
| Two after the vote | 168 | 4456 | 290 | 14 | 38 |
| One before the vote | 167 | 4448 | 295 | 19 | 36 |
| Three before the vote | 168 | 4432 | 295 | 22 | 37 |

A short span with little room
for a shared memory operation
can still stall. I chose three
for the minimum distance, number
of instruction slots and absence
of spills. I cannot tell how
many cycles the machine will
take from these distances alone.
This build shifts the relative
positions of other instructions
too.

In the chosen kernel the three
fresh loads occur at slots 3597,
3603 and 3604. They surround the
five conditional loads. All
three are before the wait at
3624. The first projection is at
3919. I compared the order of
opcodes within each of twenty
instruction families with PR
1799 over 642 sites. These
include 152 integer matrix
instructions, 65 shared memory
loads and 184 synchronization
operations of the SYNCS family.
Those sequences matched in all
four builds.

I tracked the register values of
the 128 results from the main
multiply through the application
of each bias, the 96 byte
permutations and all eight
projection instructions. I
checked the initial projection
offsets and the complete operand
mapping for the eight
instructions. I tested removal
of each of the 282 checked
instructions. The checker
initially accepted the removal
of the final wait by finding an
older one. I added a check that
this wait is after the last main
multiply. All 282 omissions were
then detected on PR 1799 and on
all four builds. A second check
verified the projection weight
offsets were 0, 2, 4, 6,
256, 258, 260 and 262 in units
of sixteen bytes. It also checked
the two handoffs and the final
wait. It caught the removal of
each of its 25 instructions.

## Source and host checks

I compared the changed file
against PR 1799 by reversing the
edits and matched all nine other
files. I extracted the
persistent and fresh load loops
and the original conversion for
a host replay. The model uses
host copies for the two word
loads and a software byte
selector. I checked the reads of
every pair against the visit
number and compared every output
byte with an independent scalar
calculation using the unadjusted
bias and accumulator. I used the
two possible arrangements of the
bias words, all 384 threads and
six sets of data over 32 visits
each. I also tested each low
lane index for a full 10296
visits with the actual ordering.
The test originally continued
past the loop with an invalid
choice of arrangement for the
final test. I added a range
check and selected the actual
setting for those long runs.

With address and undefined
behavior sanitizers the test
matched 24145920 bytes and
detected ten injected errors on
each of the four builds. It
included extreme unsigned words
and random accumulator and bias
values. This does not test the
scheduling of warps on the GPU.
The two host suites passed. In
both of the versions I built on
CUDA 12.8.93, one fresh read
before the vote and three before
the vote, all 64 kernels matched
PR 1799 with the same 80 stack
bytes. All kernels on CUDA 13
had zero stack and local bytes.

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
