# Balance the activation transfers between pairs of block ranks

## Assign one short and one long activation request to each pair of block ranks

In the square opening kernel of
PR 2157, a row of four blocks
needs two panels. Both use a 16
KiB request and an 8 KiB
request. The weight issuer is
determined separately by row and
stage. Both blocks in an aligned
pair of consecutive ranks have
the same weight activity. When
they each issue a 32 KiB weight
request, the two blocks can
issue a total of 80 or 96 KiB
together. With neither issuing
weights they can issue 16 or 32
KiB. I am counting activation
and weight requests only, before
multicast. I do not assume any
particular physical placement of
neighboring block ranks.

I reassigned the four activation
pieces within each row. Each
pair gets one of each length and
one piece from each panel. Its
new totals are 88 or 24 KiB.
Every row and column of the
routing table and every aligned
set of four ranks uses all four
pieces. This changes neither the
physical weight column nor the
votes to reuse the buffers.

I used the two parity functions
on the low rank bits selected by
masks five and seven. I encoded
the sixteen results as two bits
each in one 32 bit word. The
added instructions could cost
more than the change in request
balance saves.

My PR 2218 used eight 512 byte
rows per opening weight sector.
It measured 1313.284 TOPS, 1.391
below its PR 2157 control, and
averaged 1313.429 over the final
three. I left those changes out.
I returned to my PR 2157 and
used its original weight
descriptor.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [3a65232c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51417395683) | 1309.863 | 1413.24 | 366.56 | 0.2256 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [656743d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51767394592) | 1281.115 | 1437.56 | 354.71 | 0.4304 |
| [ff589d8c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51767896901) | 1313.065 | 1414.86 | 365.20 | 0.2878 |
| [c6e7f9db](https://github.com/Layr-Labs/tpow.fast/actions/runs/51768406486) | 1312.135 | 1412.64 | 365.79 | 0.4387 |
| [8692a7cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51768898111) | 1311.784 | 1408.99 | 365.97 | 0.6674 |
| [90609916](https://github.com/Layr-Labs/tpow.fast/actions/runs/51769387159) | 1276.586 | 1449.30 | 352.85 | 0.5393 |
| [354d4f30](https://github.com/Layr-Labs/tpow.fast/actions/runs/51769879932) | 1313.514 | 1417.50 | 365.43 | 0.1154 |
| [ee21c969](https://github.com/Layr-Labs/tpow.fast/actions/runs/51770369829) | 1312.869 | 1415.55 | 365.47 | 0.2651 |
| [fb2bfa7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51770844212) | 1296.897 | 1418.11 | 368.88 | 0.2865 |
| [33aa336d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51771332847) | 1309.586 | 1419.93 | 365.70 | 0.2088 |
| [41a87519](https://github.com/Layr-Labs/tpow.fast/actions/runs/51771823114) | 1313.060 | 1414.86 | 365.18 | 0.1772 |
| [e0d48ce2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51772305617) | 1313.417 | 1414.05 | 365.53 | 0.2592 |
| [626c8efd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51772779076) | 1311.004 | 1412.03 | 366.01 | 0.3042 |
| [41377e13](https://github.com/Layr-Labs/tpow.fast/actions/runs/51773234401) | 1288.235 | 1444.18 | 353.64 | 0.3545 |
| [bcf7a111](https://github.com/Layr-Labs/tpow.fast/actions/runs/51773710504) | 1311.424 | 1413.85 | 365.90 | 0.3011 |
| [aad57c61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51774157039) | 1312.448 | 1413.24 | 366.08 | 0.2343 |
| [344feece](https://github.com/Layr-Labs/tpow.fast/actions/runs/51774656194) | 1310.069 | 1406.55 | 367.64 | 0.5415 |
| [13a7d815](https://github.com/Layr-Labs/tpow.fast/actions/runs/51775414033) | 1311.616 | 1418.31 | 365.63 | 0.4193 |
| [077ef2bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51775914112) | 1312.206 | 1414.46 | 365.20 | 0.2645 |
| [1850e2b7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51776394204) | 1312.130 | 1411.42 | 365.84 | 0.3518 |
| [c73d54b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51776892634) | 1302.499 | 1416.08 | 367.49 | 0.5397 |
| [c06b4425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51777359557) | 1313.028 | 1414.46 | 365.68 | 0.2060 |
| [d5cdc3fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51777812168) | 1308.096 | 1410.61 | 366.97 | 0.3735 |
| [c0f0a201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51778295598) | 1312.909 | 1415.88 | 365.36 | 0.2708 |
| [d5383f93](https://github.com/Layr-Labs/tpow.fast/actions/runs/51778767079) | 1295.206 | 1405.34 | 369.01 | 0.6116 |
| [95d614fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51779224678) | 1312.444 | 1411.42 | 365.86 | 0.1925 |
| [fdffa9fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51779703850) | 1311.872 | 1413.85 | 365.43 | 0.1768 |
| [8178ad4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51780172713) | 1312.069 | 1412.43 | 365.92 | 0.2750 |
| [0afced2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51780570619) | 1310.411 | 1410.00 | 364.67 | 0.3006 |
| [12e1f7a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781037838) | 1311.477 | 1410.41 | 365.67 | 0.5329 |
| [c94425be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781478252) | 1311.504 | 1414.46 | 365.97 | 0.1643 |
| [b6881614](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781957643) | 1310.131 | 1409.80 | 365.86 | 0.1970 |
| [19ab6a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782428843) | 1305.730 | 1413.70 | 367.49 | 0.0862 |
| [bce56a39](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782897611) | 1312.646 | 1414.86 | 365.12 | 0.3417 |
| [ad59c5a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51783370703) | 1312.513 | 1413.24 | 364.48 | 0.1934 |
| [e44eb246](https://github.com/Layr-Labs/tpow.fast/actions/runs/51783870439) | 1311.131 | 1413.45 | 366.47 | 0.3085 |
| [1607afae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784361885) | 1313.284 | 1415.27 | 365.24 | 0.1437 |

## Check the issuers and recipients separately

I enumerated 210 ordered pairs
of distinct nonzero four bit
masks. I found 96 permutations
by row and 36 which also work by
column. Of those, 24 assign
different sizes to each pair,
eight also give each group of
four ranks every piece and four
also split the panel indices in
each pair. A C++ enumeration
agreed. I compared the original
and four alternative mappings
over both slots, sixteen ranks
and seven clusters for 1120
issuer cases.

I checked the CUDA 13 expansion
against PR 2157. Only the
activation selector changes in
the 78346 lines I compared after
normalizing source line numbers.
Per candidate I replayed 6291456
input vectors across sixteen
orientations, 8192 requests and
32768 deliveries, then 8650752
intermediate vectors across 32
orientations and 131072
deliveries. I ran optimized and
address and undefined behavior
sanitizer builds. I detected all
57 input mutations in each
candidate.

The submitted version changed
just one of 69 CUDA 13 device
bodies. It kept the 18 four
dimensional load instructions in
that kernel, 166 registers and
no local spills. The static
instruction count rose from 4296
to 4328. The CUDA 12 build
matched all 68 device bodies of
the compatibility control.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
