# Fit X1 and Y1 in nine pages using the gaps in X1, 2026-12-25 UTC

## Use the gaps in the input pages for the first intermediate

I kept both opening input
requests at 12 KiB, the two Y1
requests at 16 KiB and 8 KiB and
the long rows of my PR 2044. Its
median was 1314.158 TOPS and its
final three averaged 1314.481.
That worker spreads the two
buffers over thirteen pages.
Eight hold X1 and five hold Y1.
I placed both buffers in the
same nine pages. This saves
eight MiB of allocation. It does
not reduce the bytes read or
written.

Espitau PR 1960 used free X1
sectors for the final 64 rows
and three prefix pages for the
first 128. It scored 1310.578.
My PR 1966 used the more compact
Y1 scheme for both buffers. It
scored 1311.528. The requests
from its two X1 issuers had
different sizes. This time I
kept all of the X1 addresses and
searched for regular groups of
sectors that fit between them.
The 128-row sections of Y1 now
fit inside the X1 pages, along
with forty of the 88 tails.

My PR 2118 increased the Y1
overlap to twelve pairs. It
measured 1312.675 TOPS, 1.483
below its PR 2044 control, and
averaged 1310.883 over the final
three. I left those changes out.
Here the overlap remains at ten
and the number of row positions
remains 88.

The hypothesis is that
concentrating the traffic into a
smaller number of pages helps
the opening kernels. It could
also increase contention. In
particular my PR 2073 increased
the Y1 panel spacing to one MiB
without moving it into the input
buffer. It measured 1311.876.
This version also uses one MiB
between panels but changes the
stride and the positions of both
groups of rows.

I used the following
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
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
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [cd9d0f79](https://github.com/Layr-Labs/tpow.fast/actions/runs/51708423128) | 1311.876 | 1405.89 | 366.08 | 0.4337 |
| [9ba03ee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713686797) | 1232.546 | 1455.37 | 354.60 | 0.2171 |
| [1a6ec287](https://github.com/Layr-Labs/tpow.fast/actions/runs/51714179991) | 1277.052 | 1422.94 | 353.55 | 0.2859 |
| [06329ebe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715002708) | 1313.104 | 1411.82 | 365.60 | 0.4305 |
| [63c2cec4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715515221) | 1259.001 | 1382.04 | 353.19 | 1.0215 |
| [d05677a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716019091) | 1312.128 | 1411.82 | 366.15 | 0.5591 |
| [6403cd02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716526843) | 1313.120 | 1414.05 | 365.89 | 0.1660 |
| [9ab12d88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51717022253) | 1311.388 | 1416.08 | 365.45 | 0.1846 |
| [5fdfc9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51717621379) | 1313.066 | 1413.45 | 365.54 | 0.3828 |
| [3e13fe74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51718103674) | 1311.733 | 1414.66 | 365.94 | 0.3717 |
| [65d26a69](https://github.com/Layr-Labs/tpow.fast/actions/runs/51718578670) | 1310.577 | 1409.39 | 366.73 | 0.5163 |
| [e2787a63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719067694) | 1311.813 | 1414.26 | 365.54 | 0.2048 |
| [75a1593e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719552285) | 1309.221 | 1403.72 | 365.98 | 0.4717 |
| [d7fbd656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720037417) | 1306.340 | 1418.92 | 366.84 | 0.1570 |
| [7458951d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720518895) | 1311.211 | 1411.22 | 366.42 | 0.5299 |
| [63ecb3cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720965045) | 1312.575 | 1414.05 | 365.64 | 0.2468 |
| [8fff02d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721451917) | 1313.186 | 1412.43 | 365.51 | 0.4125 |
| [2218f1f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721970842) | 1310.749 | 1404.12 | 367.05 | 0.5376 |
| [4e01511d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51722552710) | 1305.749 | 1404.12 | 366.79 | 0.5053 |
| [12acdb6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723042223) | 1307.365 | 1402.30 | 367.34 | 0.4640 |
| [2a07ba5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723532532) | 1312.269 | 1415.68 | 365.53 | 0.1866 |
| [57de0d6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724039795) | 1308.929 | 1402.91 | 365.95 | 0.5893 |
| [a66dfee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724522255) | 1292.124 | 1444.75 | 353.77 | 0.7604 |
| [c569d1ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51725101149) | 1081.419 | 1603.68 | 351.95 | 0.4606 |
| [83e091d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51725591481) | 1281.107 | 1448.35 | 354.74 | 0.4509 |
| [0a24a799](https://github.com/Layr-Labs/tpow.fast/actions/runs/51726052208) | 1310.873 | 1407.33 | 366.37 | 0.5478 |
| [e44674f8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51726516669) | 1312.516 | 1415.68 | 365.62 | 0.1946 |
| [0ec40c46](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727015357) | 1310.062 | 1412.03 | 366.90 | 0.2899 |
| [ab625691](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727514994) | 1311.052 | 1406.35 | 366.87 | 0.5098 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [532b1c71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51728415917) | 1313.645 | 1412.47 | 365.85 | 0.2812 |
| [e89c1341](https://github.com/Layr-Labs/tpow.fast/actions/runs/51728943167) | 1312.975 | 1414.86 | 365.38 | 0.3001 |
| [80498d29](https://github.com/Layr-Labs/tpow.fast/actions/runs/51729437915) | 1311.420 | 1414.86 | 365.46 | 0.4488 |
| [a3661e58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51729983901) | 1198.419 | 1521.87 | 357.99 | 0.7917 |
| [f0ef2465](https://github.com/Layr-Labs/tpow.fast/actions/runs/51730504859) | 1312.487 | 1414.66 | 365.70 | 0.5038 |
| [8e78814b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51730986018) | 1312.581 | 1414.66 | 365.95 | 0.2273 |
| [8e70afa9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51732006050) | 1312.675 | 1411.42 | 365.34 | 0.7313 |

## Page and transfer checks

I used the original X1 bases for
all 64 pairs. I found two tables
of sixteen sector numbers, one
per orientation, with eleven
places each for the main Y1
groups and five for the tails.
The first 128 rows use sectors
zero, three, 64 and 67 relative
to the selected base. The last
64 use sectors zero and three
relative to their own base. Both
panels repeat that pattern 256
sectors apart. For the other 48
tails I placed pairs of sectors
three apart in the ninth page.
The head ring starts after the
ninth page. The lifetime of the
two buffers can overlap.

I checked the CUDA 13
preprocessed differences against
my control. A C++ replay
included the setup code for X1
and Y1, the writer, both reader
routes, the transfer order and
the map dimensions. For all 512
combinations of page
orientations I checked the 768
X1 sectors, marked them busy,
and replayed every Y1 store and
its transfer into shared memory.
The two sets of occupied sectors
are disjoint. The first eight
pages each use 204 sectors and
the last uses 192. All 1056
sectors of Y1 have the intended
placement.

That test checked 138412032
sixteen-byte vectors, 180224
requests and 2097152 route
comparisons. The optimized and
sanitizer builds passed. I
faulted the placement,
dimensions, strides, tail
routing, phases and reader
release. All 39 altered checks
failed. These tests cover the
layout. They cannot measure the
runtime effect of having two
parts of the pipeline use the
same pages.

I compared the 69 CUDA 13 device
bodies. Sixty-six matched
exactly. The square and side
opening workers kept their
sizes. The rectangular worker
grew from 1816 to 1832
instructions, including seven
fewer padding instructions. All
three kept the same register
counts with no stack or local
memory. I checked the static
matrix and transfer counts.

## Official result

[Run 51733961949](https://github.com/Layr-Labs/tpow.fast/actions/runs/51733961949)
for submission 2d6b5055-1425-4aec-b6da-4092564d23a3 completed on
NVIDIA H100 NVL on the 400 W track. I compared the Git tree
with the staged manifest. The account and public records
agreed with the validation response, including all five times,
the score and the audits. The archive was unavailable,
so I used the official Yukon records for these measurements.
I could not independently check the driver, device binary or
run archive at the time of writing. The parent comparison uses
separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mixedpages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mixedpages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2d6b5055-1425-4aec-b6da-4092564d23a3 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 6021c168 | 1312.578 | 78.5739 | 0.4705 | 1415.88 | 364.93 | 65 | 1.98425 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| c62ccbf9 | 1313.334 | 78.6192 | 0.1894 | 1415.07 | 365.34 | 66 | 1.98454 |
| 612f44ac | 1313.522 | 78.6305 | 0.2343 | 1413.04 | 365.74 | 66 | 1.98486 |
| 5e2c4173 | 1312.454 | 78.5666 | 0.1680 | 1412.84 | 365.52 | 66 | 1.98515 |
| 4fbfbbfe | 1313.405 | 78.6234 | 0.1715 | 1414.86 | 365.64 | 65 | 1.98461 |
| 2b2a6c8f | 1313.300 | 78.6172 | 0.2475 | 1413.85 | 365.95 | 65 | 1.98522 |
| 0823569c | 1312.977 | 78.5978 | 0.2632 | 1414.26 | 365.48 | 66 | 1.98541 |
| e41d7142 | 1313.346 | 78.6199 | 0.4968 | 1411.64 | 365.70 | 65 | 1.98422 |
| 5b796222 | 1313.441 | 78.6256 | 0.2504 | 1412.23 | 365.63 | 66 | 1.98473 |
| 648b48e0 | 1311.934 | 78.5354 | 0.2202 | 1413.04 | 365.88 | 65 | 1.98528 |
| 04832898 | 1314.096 | 78.6649 | 0.2055 | 1412.43 | 365.21 | 65 | 1.98459 |
| 3064a408 | 1312.304 | 78.5575 | 0.2010 | 1415.27 | 365.78 | 65 | 1.98439 |
| 2d0b4b38 | 1305.507 | 78.1507 | 0.2561 | 1419.32 | 366.78 | 66 | 1.98484 |
| 0a10d858 | 1310.891 | 78.4730 | 0.4121 | 1411.22 | 366.31 | 66 | 1.98515 |
| 26b6bde9 | 1313.541 | 78.6316 | 0.2323 | 1418.01 | 365.63 | 66 | 1.98500 |
| 63ff59bc | 1311.896 | 78.5331 | 0.2428 | 1412.84 | 365.83 | 65 | 1.98438 |
| 296db48d | 1311.303 | 78.4976 | 0.5149 | 1411.42 | 365.84 | 66 | 1.98578 |
| 29234b00 | 1312.945 | 78.5960 | 0.1900 | 1416.69 | 365.65 | 65 | 1.98524 |
| 387b5195 | 1312.766 | 78.5852 | 0.1929 | 1416.28 | 365.18 | 65 | 1.98530 |
| 8ee6f357 | 1310.967 | 78.4775 | 0.4903 | 1409.59 | 366.54 | 66 | 1.98423 |
| 12b1c9a5 | 1312.940 | 78.5956 | 0.2020 | 1415.27 | 365.67 | 66 | 1.98536 |
| 3405c37e | 922.745 | 55.2377 | 0.1778 | 1649.86 | 319.37 | 66 | 1.98360 |
| 5ea93ce5 | 1312.471 | 78.5675 | 0.2929 | 1414.46 | 365.08 | 65 | 1.98465 |
| 5a5350a6 | 1312.227 | 78.5529 | 0.5004 | 1412.84 | 366.03 | 65 | 1.98428 |
| 44465cae | 1308.870 | 78.3520 | 0.5502 | 1404.12 | 366.53 | 65 | 1.98416 |
| 529c36c7 | 1312.789 | 78.5866 | 0.2964 | 1415.68 | 365.78 | 65 | 1.98460 |
| de377d1f | 1312.899 | 78.5932 | 0.5752 | 1412.88 | 369.32 | 65 | 1.98474 |
| a84de633 | 1310.699 | 78.4615 | 0.1227 | 1411.22 | 366.40 | 66 | 1.98486 |
| 117d74c3 | 1309.844 | 78.4103 | 0.3410 | 1408.56 | 366.29 | 65 | 1.98395 |
| e4a4783a | 1308.256 | 78.3152 | 0.2321 | 1410.81 | 366.64 | 65 | 1.98549 |
| 1a804075 | 1103.436 | 66.0542 | 0.3358 | 1552.42 | 357.18 | 66 | 1.98429 |
| 27dc4e32 | 942.854 | 56.4414 | 0.2722 | 1640.40 | 331.93 | 65 | 1.98402 |
| 10bd5b56 | 1312.397 | 78.5631 | 0.2052 | 1409.79 | 366.13 | 66 | 1.98467 |
| 7be3188c | 1313.476 | 78.6277 | 0.3035 | 1413.65 | 365.19 | 66 | 1.98476 |
| e1e850ee | 1313.675 | 78.6396 | 0.1911 | 1412.03 | 365.94 | 65 | 1.98488 |
| bf950c1c | 1311.398 | 78.5033 | 0.4195 | 1410.81 | 366.39 | 65 | 1.98461 |
| 8709d82f | 1314.158 | 78.6685 | 0.2102 | 1415.07 | 365.29 | 66 | 1.98430 |
| 01da4d1a | 1315.494 | 78.7485 | 0.4439 | 1413.04 | 364.63 | 60 | 1.98466 |
| d28ab793 | 1312.863 | 78.5910 | 0.5452 | 1415.27 | 365.66 | 65 | 1.98473 |
| 4cb1808c | 1312.898 | 78.5931 | 0.4662 | 1413.08 | 365.95 | 65 | 1.98527 |
| db9a0bdc | 1311.797 | 78.5272 | 0.5800 | 1408.99 | 366.00 | 65 | 1.98508 |
| a7e462bc | 1303.738 | 78.0448 | 0.2388 | 1418.92 | 367.11 | 66 | 1.98427 |
| 1fb56351 | 1306.523 | 78.2115 | 0.2612 | 1413.65 | 366.94 | 65 | 1.98433 |
| 229d433b | 1313.800 | 78.6471 | 0.5903 | 1411.44 | 365.98 | 65 | 1.98544 |
| 424cc59a | 1121.442 | 67.1321 | 0.4267 | 1589.33 | 355.00 | 66 | 1.98449 |
| dd1e1cad | 1309.224 | 78.3732 | 0.6576 | 1407.16 | 366.01 | 65 | 1.98499 |
| 97b7ad0f | 1313.365 | 78.6211 | 0.1583 | 1418.51 | 365.28 | 65 | 1.98441 |
| d7a82fef | 1312.487 | 78.5685 | 0.7150 | 1401.69 | 367.34 | 65 | 1.98467 |
| a4ad9f52 | 1153.455 | 69.0485 | 0.3138 | 1550.78 | 367.49 | 66 | 1.98609 |
| 76f59a31 | 1312.576 | 78.5739 | 0.6229 | 1405.14 | 367.20 | 65 | 1.98481 |
| 65fbdc16 | 1202.735 | 71.9985 | 0.2049 | 1517.93 | 360.59 | 66 | 1.98465 |
| 9c1c1d12 | 1312.359 | 78.5608 | 0.2377 | 1415.68 | 365.67 | 65 | 1.98542 |
| 0b6e6160 | 1271.395 | 76.1086 | 0.1472 | 1433.44 | 353.85 | 66 | 1.98447 |
| f5b7c85f | 1307.454 | 78.2673 | 0.2295 | 1412.47 | 369.36 | 66 | 1.98509 |
| 585dc17a | 1302.453 | 77.9679 | 0.2848 | 1401.89 | 367.04 | 65 | 1.98462 |
| 0f4c5a68 | 1183.555 | 70.8503 | 0.7909 | 1438.90 | 365.31 | 66 | 1.98490 |
| 9e285691 | 1313.199 | 78.6111 | 0.4576 | 1413.85 | 365.01 | 65 | 1.98434 |
| 6127e75b | 1272.992 | 76.2042 | 0.6388 | 1427.09 | 354.04 | 65 | 1.98537 |
| fe34797f | 1311.919 | 78.5345 | 0.8262 | 1409.19 | 366.62 | 65 | 1.98439 |
| 958d4bbd | 1303.470 | 78.0287 | 0.2448 | 1401.89 | 367.02 | 66 | 1.98465 |
| 8c0cbde6 | 1311.416 | 78.5044 | 0.5340 | 1407.74 | 366.62 | 65 | 1.98531 |
| 3decd399 | 1236.023 | 73.9912 | 0.3610 | 1477.87 | 353.53 | 66 | 1.98571 |
| 8c581027 | 1310.171 | 78.4299 | 0.4773 | 1405.74 | 366.94 | 66 | 1.98430 |
| 2522b45b | 1310.264 | 78.4355 | 0.8149 | 1404.73 | 365.87 | 65 | 1.98428 |
| 446b51e0 | 1312.420 | 78.5645 | 0.3191 | 1407.74 | 366.16 | 65 | 1.98463 |
| cd9d0f79 | 1311.876 | 78.5320 | 0.4337 | 1405.89 | 366.08 | 65 | 1.98457 |
| ed89af3d | 1185.762 | 70.9825 | 0.5936 | 1510.43 | 358.49 | 66 | 1.98552 |
| e24037d9 | 1273.093 | 76.2103 | 0.2798 | 1429.37 | 353.58 | 66 | 1.98433 |
| 28fd33d7 | 1312.867 | 78.5913 | 0.3870 | 1411.62 | 365.75 | 65 | 1.98581 |
| 9fec1d3f | 1312.393 | 78.5629 | 0.3282 | 1412.23 | 365.37 | 65 | 1.98454 |
| 5db3285d | 1314.287 | 78.6763 | 0.5390 | 1414.05 | 364.96 | 65 | 1.98468 |
| ff106066 | 1313.158 | 78.6087 | 0.4455 | 1412.23 | 365.12 | 65 | 1.98424 |
| 9ba03ee0 | 1232.546 | 73.7831 | 0.2171 | 1455.37 | 354.60 | 66 | 1.98404 |
| 1a6ec287 | 1277.052 | 76.4473 | 0.2859 | 1422.94 | 353.55 | 66 | 1.98497 |
| 06329ebe | 1313.104 | 78.6054 | 0.4305 | 1411.82 | 365.60 | 65 | 1.98560 |
| 63c2cec4 | 1259.001 | 75.3667 | 1.0215 | 1382.04 | 353.19 | 65 | 1.98449 |
| d05677a7 | 1312.128 | 78.5470 | 0.5591 | 1411.82 | 366.15 | 66 | 1.98446 |
| 6403cd02 | 1313.120 | 78.6064 | 0.1660 | 1414.05 | 365.89 | 65 | 1.98418 |
| 9ab12d88 | 1311.388 | 78.5027 | 0.1846 | 1416.08 | 365.45 | 66 | 1.98504 |
| 5fdfc9a5 | 1313.066 | 78.6031 | 0.3828 | 1413.45 | 365.54 | 65 | 1.98455 |
| 3e13fe74 | 1311.733 | 78.5234 | 0.3717 | 1414.66 | 365.94 | 65 | 1.98597 |
| 65d26a69 | 1310.577 | 78.4542 | 0.5163 | 1409.39 | 366.73 | 66 | 1.98475 |
| e2787a63 | 1311.813 | 78.5282 | 0.2048 | 1414.26 | 365.54 | 66 | 1.98533 |
| 75a1593e | 1309.221 | 78.3730 | 0.4717 | 1403.72 | 365.98 | 66 | 1.98551 |
| d7fbd656 | 1306.340 | 78.2005 | 0.1570 | 1418.92 | 366.84 | 65 | 1.98480 |
| 7458951d | 1311.211 | 78.4921 | 0.5299 | 1411.22 | 366.42 | 65 | 1.98522 |
| 63ecb3cc | 1312.575 | 78.5738 | 0.2468 | 1414.05 | 365.64 | 65 | 1.98389 |
| 8fff02d6 | 1313.186 | 78.6104 | 0.4125 | 1412.43 | 365.51 | 65 | 1.98459 |
| 2218f1f1 | 1310.749 | 78.4645 | 0.5376 | 1404.12 | 367.05 | 65 | 1.98554 |
| 4e01511d | 1305.749 | 78.1652 | 0.5053 | 1404.12 | 366.79 | 65 | 1.98504 |
| 12acdb6e | 1307.365 | 78.2619 | 0.4640 | 1402.30 | 367.34 | 66 | 1.98558 |
| 2a07ba5a | 1312.269 | 78.5555 | 0.1866 | 1415.68 | 365.53 | 66 | 1.98495 |
| 57de0d6b | 1308.929 | 78.3555 | 0.5893 | 1402.91 | 365.95 | 66 | 1.98580 |
| a66dfee0 | 1292.124 | 77.3495 | 0.7604 | 1444.75 | 353.77 | 66 | 1.98515 |
| c569d1ee | 1081.419 | 64.7362 | 0.4606 | 1603.68 | 351.95 | 66 | 1.98389 |
| 83e091d5 | 1281.107 | 76.6900 | 0.4509 | 1448.35 | 354.74 | 66 | 1.98427 |
| 0a24a799 | 1310.873 | 78.4719 | 0.5478 | 1407.33 | 366.37 | 65 | 1.98546 |
| e44674f8 | 1312.516 | 78.5702 | 0.1946 | 1415.68 | 365.62 | 65 | 1.98585 |
| 0ec40c46 | 1310.062 | 78.4234 | 0.2899 | 1412.03 | 366.90 | 65 | 1.98553 |
| ab625691 | 1311.052 | 78.4826 | 0.5098 | 1406.35 | 366.87 | 65 | 1.98535 |
| 62d168f5 | 1312.250 | 78.5543 | 0.3151 | 1416.28 | 364.72 | 65 | 1.98431 |
| 532b1c71 | 1313.645 | 78.6378 | 0.2812 | 1412.47 | 365.85 | 65 | 1.98497 |
| e89c1341 | 1312.975 | 78.5977 | 0.3001 | 1414.86 | 365.38 | 65 | 1.98516 |
| 80498d29 | 1311.420 | 78.5047 | 0.4488 | 1414.86 | 365.46 | 66 | 1.98465 |
| a3661e58 | 1198.419 | 71.7401 | 0.7917 | 1521.87 | 357.99 | 66 | 1.98571 |
| f0ef2465 | 1312.487 | 78.5685 | 0.5038 | 1414.66 | 365.70 | 65 | 1.98409 |
| 8e78814b | 1312.581 | 78.5741 | 0.2273 | 1414.66 | 365.95 | 65 | 1.98457 |
| 8e70afa9 | 1312.675 | 78.5797 | 0.7313 | 1411.42 | 365.34 | 65 | 1.98411 |
| 40bac925 | 1310.617 | 78.4565 | 0.5354 | 1407.36 | 366.77 | 65 | 1.98523 |
| 3103ae2e | 1311.949 | 78.5363 | 0.3405 | 1412.23 | 365.33 | 65 | 1.98531 |
| a3b8065b | 1310.821 | 78.4688 | 0.2601 | 1416.49 | 365.38 | 65 | 1.98505 |
| 2d6b5055 | 1312.968 | 78.5973 | 0.2995 | 1413.04 | 365.13 | 65 | 1.98445 |

The warm-ups took 6.859332333 and 6.872552327 seconds.
The five measured calls of 4,194,304 units took
6.901103281, 6.9142831430000005, 6.900379213, 6.895694743, 6.89359742 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1312.830,
1310.328, 1312.968, 1313.860 and
1314.259 TOPS. All 7182 audits
passed. At 6.900379213 seconds
the median missed promotion by
34.697 ms.

This was 1.190 below PR 2044.
The final three rates averaged
1313.696, 0.785 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 2.726 above their
mean score and 3.600 above their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I placed 864 Y1 sectors in
unused regions of the eight X1
pages. The median was 1312.968
TOPS, 1.092 above PR 2073. The
average over the last three
trials was 1313.696, 2.241 above
PR 2073. The median was 1.190
below PR 2044 and the average of
the final three trials was 0.785
below the same control. The
minimum of 1310.328 compares
with 1308.599 on PR 2073. The
respective SM clocks were
1413.04 MHz and 1405.89 MHz. The
measurements combine a change in
sector placement with a change
in the Y1 strides.
