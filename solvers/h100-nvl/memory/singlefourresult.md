# Keep one four word reset in the L2 square and use the immediate for all other groups, 2026-12-23 UTC

## Evidence

LotorSec reported a gain of
0.34 TOPS with an uncertainty
of 0.19 from changing the L2
reset from a quarter of the
values to an eighth in PR 1453.
Their estimate for L3 was only
0.04 with the same uncertainty.
Changing both in my PR 1454
gave 1308.145 TOPS. I kept only
the L2 change in PR 1457 and
measured 1310.423 TOPS.

In both the quarter and eighth
versions the compiler combines
all the repeated loads into one
vector load. The number of values
copied from those four registers
fell from 28 to 12. A late copy
cannot complete until the loaded
value is available. The sixteen
words in the eighth version use
four groups of four, one per
output store pair.

I want to keep the vector load
but eliminate every use of its
registers as a source of further
reset values. This affects the
three square L2 clusters. At
most a few tenths of a TOPS
would be plausible from the prior
numbers. My control is PR 1510.
It retains the eighth version
and the host changes of PR 1483.
It averaged 1310.327 TOPS with
the identical files of PR 1511
by 0xChqrles.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [a05ced20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310029942) | 1308.009 | 1404.93 | 366.35 | 0.9619 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [679f2ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784) | 1308.047 | 1409.19 | 367.03 | 0.1771 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8da01c85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51318173427) | 1305.577 | 1407.36 | 366.83 | 0.8199 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [b2db84ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51322038969) | 1308.701 | 1407.77 | 366.80 | 0.4065 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [e007400f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327883261) | 1307.720 | 1412.43 | 366.60 | 0.3766 |
| [1bcb48b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51334444879) | 1306.479 | 1412.64 | 367.05 | 0.1559 |
| [124e5c51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51335646860) | 1303.692 | 1406.15 | 367.04 | 1.0133 |
| [919046ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51336739100) | 1309.907 | 1416.49 | 365.91 | 0.4146 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [105f74be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341963447) | 1308.031 | 1410.41 | 366.04 | 0.3240 |
| [d30a8e09](https://github.com/Layr-Labs/tpow.fast/actions/runs/51342841207) | 1299.842 | 1409.80 | 368.70 | 0.4893 |
| [9a7788b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51343530360) | 1306.124 | 1417.30 | 366.37 | 0.2754 |
| [dec31781](https://github.com/Layr-Labs/tpow.fast/actions/runs/51344424520) | 1309.686 | 1415.88 | 365.81 | 0.2375 |
| [6fe4f44a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345154919) | 1302.432 | 1402.09 | 368.09 | 0.5542 |
| [8e70ed3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345846122) | 1307.901 | 1410.00 | 366.72 | 0.1970 |
| [25d44bf1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872) | 1308.828 | 1408.58 | 366.84 | 0.3062 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [20209763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51350245937) | 1308.823 | 1410.00 | 366.85 | 0.2676 |
| [e746f44e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51332805376) | 1308.301 | 1411.62 | 366.73 | 0.1134 |
| [ae6aa1e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351002354) | 1308.941 | 1407.33 | 367.30 | 0.2366 |
| [564f15f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351693586) | 1305.942 | 1407.97 | 367.30 | 0.3277 |
| [15f85cd8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51352402362) | 1307.597 | 1405.95 | 367.31 | 0.1559 |
| [8017e240](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353197753) | 1309.105 | 1411.82 | 366.62 | 0.2771 |
| [87825e33](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353963538) | 1308.486 | 1410.61 | 366.90 | 0.2021 |
| [50fabc50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51354683981) | 1308.921 | 1412.64 | 366.63 | 0.2517 |
| [a4e484e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51355631057) | 1307.755 | 1410.20 | 366.89 | 0.4779 |
| [c428877e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51356940307) | 1309.624 | 1415.07 | 365.88 | 0.4050 |
| [68147a24](https://github.com/Layr-Labs/tpow.fast/actions/runs/51357650093) | 1299.762 | 1414.05 | 367.95 | 0.2287 |
| [218a28e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51358345232) | 1308.183 | 1408.99 | 367.06 | 0.3279 |
| [8f9ffbe6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51359944327) | 1308.019 | 1410.62 | 366.24 | 1.0085 |
| [222d80eb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51360674463) | 1308.987 | 1411.62 | 366.30 | 0.3338 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [06ad7d07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51362258357) | 1303.803 | 1409.80 | 366.54 | 0.4184 |
| [927285ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51363013664) | 1306.851 | 1413.08 | 367.45 | 0.2911 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c24b61c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51365227358) | 1307.623 | 1410.81 | 366.48 | 0.2104 |
| [5c3d51c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51366383404) | 1306.494 | 1407.36 | 367.38 | 0.2167 |
| [e882bec2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51367136831) | 1309.053 | 1413.04 | 366.50 | 0.1965 |
| [16695f36](https://github.com/Layr-Labs/tpow.fast/actions/runs/51368398761) | 1309.463 | 1416.89 | 365.77 | 0.5923 |
| [f69f0803](https://github.com/Layr-Labs/tpow.fast/actions/runs/51369158172) | 1307.239 | 1418.72 | 366.01 | 0.1972 |
| [64ab7c50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51369920492) | 1304.770 | 1420.14 | 367.30 | 0.0978 |
| [41862121](https://github.com/Layr-Labs/tpow.fast/actions/runs/51370769153) | 1309.768 | 1413.85 | 366.05 | 0.1621 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [56d3c7ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51373651794) | 1309.276 | 1410.62 | 369.62 | 0.1901 |
| [98eebd41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51374431056) | 1309.069 | 1411.42 | 365.97 | 0.5223 |
| [3a29a975](https://github.com/Layr-Labs/tpow.fast/actions/runs/51375201115) | 1309.494 | 1413.85 | 366.06 | 0.2863 |
| [df516243](https://github.com/Layr-Labs/tpow.fast/actions/runs/51375992421) | 1309.960 | 1412.03 | 365.89 | 0.2423 |
| [926dc2f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51377277095) | 1308.318 | 1411.22 | 366.80 | 0.3751 |
| [65b80525](https://github.com/Layr-Labs/tpow.fast/actions/runs/51378168763) | 1301.699 | 1418.51 | 368.01 | 0.2451 |
| [d1caeb4b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51378934994) | 1304.061 | 1418.31 | 366.71 | 0.2526 |
| [ac8cc181](https://github.com/Layr-Labs/tpow.fast/actions/runs/51379699126) | 1309.606 | 1408.18 | 366.24 | 0.2542 |
| [49fcae3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51380476518) | 1309.584 | 1409.80 | 366.45 | 0.2751 |
| [e2c56fe7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51381222978) | 1309.319 | 1412.64 | 366.07 | 0.2809 |
| [2af323bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382027500) | 1308.509 | 1411.42 | 366.43 | 0.3224 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [021976fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51383563252) | 1308.911 | 1411.01 | 366.35 | 0.0841 |
| [8f092798](https://github.com/Layr-Labs/tpow.fast/actions/runs/51384308976) | 1309.929 | 1412.43 | 365.70 | 0.2230 |
| [6a515ef5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51385062827) | 1300.931 | 1411.22 | 367.90 | 0.1471 |
| [fd65ca02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51385842626) | 1309.688 | 1411.62 | 366.57 | 0.0846 |
| [d4d02436](https://github.com/Layr-Labs/tpow.fast/actions/runs/51386597065) | 1308.084 | 1413.24 | 366.82 | 0.2356 |
| [83fafe63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51387419922) | 1310.425 | 1414.46 | 366.17 | 0.1541 |
| [b1ea45c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51388125349) | 1308.863 | 1409.79 | 366.71 | 0.0937 |
| [6257a2fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51388908366) | 1307.979 | 1409.39 | 366.71 | 0.2415 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [2b99f01a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51390496213) | 1309.715 | 1418.31 | 365.94 | 0.3569 |
| [9fb4f456](https://github.com/Layr-Labs/tpow.fast/actions/runs/51391214522) | 1310.010 | 1412.03 | 366.35 | 0.1546 |
| [3387c7b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51392049988) | 1309.333 | 1412.23 | 366.28 | 0.2202 |
| [0af1597b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51392749771) | 1310.381 | 1413.65 | 366.58 | 0.3445 |
| [79d99bbf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51393464267) | 1308.751 | 1411.82 | 366.30 | 0.1932 |
| [e8bf1576](https://github.com/Layr-Labs/tpow.fast/actions/runs/51394165238) | 1307.012 | 1412.03 | 367.15 | 0.2386 |
| [c8d83512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51394867158) | 1309.830 | 1413.24 | 366.26 | 0.2431 |
| [268ff860](https://github.com/Layr-Labs/tpow.fast/actions/runs/51395593646) | 1309.376 | 1411.82 | 366.70 | 0.2077 |
| [3da5865a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51396345821) | 1282.474 | 1443.99 | 354.69 | 0.2134 |
| [40868640](https://github.com/Layr-Labs/tpow.fast/actions/runs/51397071244) | 1309.083 | 1410.81 | 366.48 | 0.4112 |
| [4eb04b0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51397765891) | 1308.303 | 1410.61 | 366.87 | 0.2642 |
| [c69053ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51398498544) | 1306.024 | 1403.11 | 366.95 | 0.4645 |
| [05fee160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399243961) | 1310.435 | 1417.09 | 365.98 | 0.2043 |
| [7166bc1d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399933074) | 1308.638 | 1411.62 | 366.73 | 0.1279 |
| [01cded80](https://github.com/Layr-Labs/tpow.fast/actions/runs/51400662290) | 1309.925 | 1411.82 | 367.40 | 0.4260 |
| [5c102fc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51401363018) | 1308.804 | 1411.42 | 366.19 | 0.2042 |
| [cc5ff2e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51402083068) | 1309.720 | 1411.82 | 366.25 | 0.1816 |
| [dd027a0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51402774289) | 1308.772 | 1412.43 | 365.73 | 0.2962 |
| [0a0bb1f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51403497760) | 1309.520 | 1414.46 | 366.30 | 0.3816 |
| [159cbf4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51404213899) | 1308.590 | 1413.45 | 366.71 | 0.1465 |
| [756bb8e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51405148280) | 1308.562 | 1406.92 | 367.17 | 0.2103 |
| [fd766bbf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51405857591) | 1305.381 | 1403.51 | 367.54 | 0.2121 |
| [084a03a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51406562906) | 1305.330 | 1404.53 | 367.80 | 0.2602 |
| [4c97b2af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51407248577) | 1310.054 | 1413.85 | 366.15 | 0.2277 |
| [3037439e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51407999249) | 1306.649 | 1408.58 | 367.08 | 0.3564 |
| [ae0ed902](https://github.com/Layr-Labs/tpow.fast/actions/runs/51408722879) | 1309.681 | 1414.26 | 366.25 | 0.1398 |
| [a9584998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51409443920) | 1308.470 | 1413.85 | 366.95 | 0.2286 |
| [b512503c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51410132467) | 1309.652 | 1412.23 | 366.33 | 0.1928 |
| [9821e727](https://github.com/Layr-Labs/tpow.fast/actions/runs/51411159828) | 1309.766 | 1415.47 | 365.63 | 0.4063 |
| [2d0c6a63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51411968228) | 1308.756 | 1406.51 | 367.50 | 0.4150 |
| [01c83c91](https://github.com/Layr-Labs/tpow.fast/actions/runs/51412660171) | 1309.669 | 1417.91 | 365.91 | 0.2262 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [a9b51691](https://github.com/Layr-Labs/tpow.fast/actions/runs/51415274592) | 1305.947 | 1408.78 | 367.21 | 0.2487 |
| [c3e1d585](https://github.com/Layr-Labs/tpow.fast/actions/runs/51416026240) | 1309.853 | 1413.24 | 366.10 | 0.2340 |
| [e1337f6c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51416671443) | 1309.257 | 1412.43 | 366.08 | 0.1144 |
| [3a65232c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51417395683) | 1309.863 | 1413.24 | 366.56 | 0.2256 |
| [19fca1a3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51418076167) | 1309.703 | 1410.81 | 366.38 | 0.1772 |
| [fb0cc122](https://github.com/Layr-Labs/tpow.fast/actions/runs/51418761122) | 1307.719 | 1407.12 | 366.71 | 0.3137 |
| [ca6055e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51419451270) | 1309.677 | 1411.22 | 366.19 | 0.3008 |
| [c403ad4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51420144756) | 1309.197 | 1412.26 | 366.37 | 0.1399 |
| [9d481ea1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51420899011) | 1309.952 | 1414.26 | 366.49 | 0.1180 |
| [116d3a54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51421597862) | 1310.374 | 1414.05 | 366.02 | 0.1625 |
| [0b61ccf5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51422272497) | 1212.152 | 1446.40 | 360.26 | 0.5344 |
| [360a27e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51423041436) | 1309.425 | 1413.70 | 367.38 | 0.5780 |

## Change

Only tpow_solver.cu differs.
The old reset test used the
position of a four word group
within each 32 word slice. It
used the load at position zero
in each of the four slices of
the square L2 kernel.

I number all 32 groups in order.
The low three bits are the old
index. All previous masks still
give the same result. I used
31 as the new mask for the routed
L2 group on CUDA 13. Only the
very first group now gets its
four words from the load.
The other 124 take the same
0x002a8000 value as an immediate.
I kept the order of the bias
reads and resets in the source.
The first layer still uses its
half pattern, the third its
quarter and the projection has
no change.

## Verification

I tested the control loop and
the extracted epilogue for the
two new masks of 15 and 31. I
also tested 15 with the page
length from PR 1579. I checked
the bias selection at five
retention counts, used different
accumulators including boundary
values and checked the route
and write count of every reset.
Each build covered 41184 loop
visits, 114688 input cases and
14680064 output words. Address
and undefined behavior sanitizers
were on. All 12 injected changes
were detected in each version.

CUDA 13.4.92 matches 63 device
bodies of PR 1510 out of 64.
All variants I compared on this
base use 166 registers and 4128
slots in the square opening. For
masks 7, 15 and 31 the compiled
copies number 12, 4 and 0, with
112, 120 and 124 immediates.
Each has one vector load into
registers 24 to 27.

The disassembly for 15 also
showed a few changes in the first
layer. In the build for 31 every
change of opcode or operand is
inside the L2 epilogue. I compared
the raw instruction words as well.
There were 334 differences of
which four have identical printed
instructions. One of these four
is at an earlier branch, slot 375.
I cannot assume that the timing
there stayed identical.

I traced the 32 pairs of bias
words, all 128 conversion products,
96 permutations and the registers
of all eight vector stores against
their output offsets. I checked
the final value of each accumulator
register. The checks caught 399
removed instructions in each of
the three builds. Separate reset
checks for the first three layers
caught 375 mutations. There are
no spills, 1158 plain matrix
instructions and opposite input
parity for all 1936 conversion
multiplies. The first layer loop
checks caught 68 mutations. The
first input test matched 9216
transfers and caught all 17 errors.
CUDA 12.8.93 matches the control
in all 64 kernel bodies.

## Decision

Compare all five rates and the
last three with both control runs.
The single late vector load could
still affect the first matrix
product of the next visit.

## Official result

[Run 51427069846](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846)
for submission 17105b00-6cf2-48aa-a554-de3e05db6e5b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17701673772 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/singlefour.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/singlefour.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 17105b00-6cf2-48aa-a554-de3e05db6e5b --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| f69f0803 | 1307.239 | 78.2544 | 0.1972 | 1418.72 | 366.01 | 65 | 1.98556 |
| 41862121 | 1309.768 | 78.4057 | 0.1621 | 1413.85 | 366.05 | 66 | 1.98490 |
| 774c1fde | 1310.461 | 78.4472 | 0.4061 | 1415.88 | 365.70 | 65 | 1.98520 |
| dd2ee0ff | 1310.193 | 78.4312 | 0.2071 | 1413.85 | 365.71 | 66 | 1.98449 |
| 8f092798 | 1309.929 | 78.4154 | 0.2230 | 1412.43 | 365.70 | 66 | 1.98485 |
| fd65ca02 | 1309.688 | 78.4009 | 0.0846 | 1411.62 | 366.57 | 66 | 1.98477 |
| 57b5e67c | 1310.489 | 78.4489 | 0.2136 | 1412.23 | 366.23 | 66 | 1.98451 |
| 83fafe63 | 1310.425 | 78.4451 | 0.1541 | 1414.46 | 366.17 | 66 | 1.98483 |
| 4ef13ba4 | 1308.223 | 78.3133 | 0.3490 | 1407.53 | 367.11 | 66 | 1.98470 |
| 3387c7b6 | 1309.333 | 78.3797 | 0.2202 | 1412.23 | 366.28 | 66 | 1.98471 |
| 9fb4f456 | 1310.010 | 78.4202 | 0.1546 | 1412.03 | 366.35 | 66 | 1.96215 |
| 0af1597b | 1310.381 | 78.4424 | 0.3445 | 1413.65 | 366.58 | 66 | 1.98438 |
| 268ff860 | 1309.376 | 78.3823 | 0.2077 | 1411.82 | 366.70 | 66 | 1.98485 |
| 40868640 | 1309.083 | 78.3647 | 0.4112 | 1410.81 | 366.48 | 65 | 1.98511 |
| 05fee160 | 1310.435 | 78.4457 | 0.2043 | 1417.09 | 365.98 | 65 | 1.98591 |
| 01cded80 | 1309.925 | 78.4151 | 0.4260 | 1411.82 | 367.40 | 66 | 1.98519 |
| dd027a0f | 1308.772 | 78.3461 | 0.2962 | 1412.43 | 365.73 | 66 | 1.98502 |
| 0a0bb1f2 | 1309.520 | 78.3909 | 0.3816 | 1414.46 | 366.30 | 66 | 1.98452 |
| 159cbf4d | 1308.590 | 78.3352 | 0.1465 | 1413.45 | 366.71 | 66 | 1.98474 |
| 756bb8e0 | 1308.562 | 78.3336 | 0.2103 | 1406.92 | 367.17 | 66 | 1.98451 |
| fd766bbf | 1305.381 | 78.1431 | 0.2121 | 1403.51 | 367.54 | 66 | 1.98455 |
| 084a03a8 | 1305.330 | 78.1401 | 0.2602 | 1404.53 | 367.80 | 66 | 1.98393 |
| 4c97b2af | 1310.054 | 78.4228 | 0.2277 | 1413.85 | 366.15 | 66 | 1.98450 |
| ae0ed902 | 1309.681 | 78.4006 | 0.1398 | 1414.26 | 366.25 | 66 | 1.98449 |
| a9584998 | 1308.470 | 78.3280 | 0.2286 | 1413.85 | 366.95 | 66 | 1.98206 |
| b512503c | 1309.652 | 78.3988 | 0.1928 | 1412.23 | 366.33 | 66 | 1.98548 |
| 9821e727 | 1309.766 | 78.4056 | 0.4063 | 1415.47 | 365.63 | 66 | 1.98439 |
| 2d0c6a63 | 1308.756 | 78.3452 | 0.4150 | 1406.51 | 367.50 | 65 | 1.98432 |
| 01c83c91 | 1309.669 | 78.3998 | 0.2262 | 1417.91 | 365.91 | 66 | 1.98542 |
| 0464ce92 | 1310.377 | 78.4422 | 0.0959 | 1414.86 | 366.17 | 66 | 1.98404 |
| 41372ed9 | 1308.288 | 78.3171 | 0.2170 | 1409.39 | 366.90 | 66 | 1.98562 |
| a9b51691 | 1305.947 | 78.1770 | 0.2487 | 1408.78 | 367.21 | 66 | 1.98439 |
| c3e1d585 | 1309.853 | 78.4108 | 0.2340 | 1413.24 | 366.10 | 66 | 1.98421 |
| e1337f6c | 1309.257 | 78.3752 | 0.1144 | 1412.43 | 366.08 | 66 | 1.96155 |
| 3a65232c | 1309.863 | 78.4114 | 0.2256 | 1413.24 | 366.56 | 66 | 1.98406 |
| 19fca1a3 | 1309.703 | 78.4019 | 0.1772 | 1410.81 | 366.38 | 66 | 1.98480 |
| fb0cc122 | 1307.719 | 78.2831 | 0.3137 | 1407.12 | 366.71 | 66 | 1.98250 |
| ca6055e2 | 1309.677 | 78.4003 | 0.3008 | 1411.22 | 366.19 | 66 | 1.98530 |
| c403ad4d | 1309.197 | 78.3715 | 0.1399 | 1412.26 | 366.37 | 66 | 1.98341 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| 116d3a54 | 1310.374 | 78.4420 | 0.1625 | 1414.05 | 366.02 | 66 | 1.98549 |
| 0b61ccf5 | 1212.152 | 72.5622 | 0.5344 | 1446.40 | 360.26 | 66 | 1.98439 |
| 360a27e3 | 1309.425 | 78.3852 | 0.5780 | 1413.70 | 367.38 | 66 | 1.98454 |
| ec5a8a0a | 1310.710 | 78.4621 | 0.3781 | 1413.65 | 366.25 | 66 | 1.98466 |
| 67a7954a | 1044.607 | 62.5326 | 0.1614 | 1571.21 | 371.23 | 67 | 1.98517 |
| d1f7ef51 | 1305.884 | 78.1732 | 0.3770 | 1405.74 | 366.93 | 66 | 1.98478 |
| 488979a2 | 1309.347 | 78.3805 | 0.3732 | 1414.05 | 366.48 | 66 | 1.98430 |
| 17105b00 | 1308.494 | 78.3295 | 0.1420 | 1412.64 | 366.90 | 66 | 1.98441 |

The warm-ups took 6.8846209609999995 and 6.905129383 seconds.
The five measured calls of 4,194,304 units took
6.929251935, 6.923851286, 6.923969938, 6.919417228, 6.927506625 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.497, 1308.517,
1308.494, 1309.355 and 1307.826.
All 7182 audits passed. The
6.923969938 s median missed the
time for promotion by 23.233 ms.

The last three averaged 1308.559.
The median was 1.833 below the
mean of PR 1510 and PR 1511.
Even the fastest trial was below
the two control medians. I kept
the twelve copies in square L2.
Removing those copies did not
eliminate the vector load or
reduce the instruction count.
