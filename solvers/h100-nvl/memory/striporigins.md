# Precompute the activation line for each strip

## Evidence

My control is PR 1410. Its measured median
was 1310.109 TOPS. Its last three trials
averaged 1308.438. Four ordinary weight
sources in the closing layers in PR 1411
lost 2.843 against PR 1407, so I retained
the original two sources. Here I test if
shorter address calculation in the second
and third layers reduces issue overhead.
The cost is a larger constant table. It
can miss in the constant cache.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |
| [ed6c6e5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234) | 1307.880 | 1413.45 | 366.18 | 0.6199 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [25ecc36c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749) | 1306.600 | 1411.22 | 366.93 | 0.5936 |

PR 1401 by toufic0710 precomputed a page
origin in a different layout. Its changed
grouping, ordering, coordinates, batch size
and packing make the independent effect
uncertain. My earlier PR 1393 and PR 1403
folded the first line into a register at
the start of each visit. Both lost against
their controls. Here no value depends on
which lane issued a previous transfer.

## Change and identity

I keep the layout of my PR 1392 derived
from 0xChqrles PR 1380. The allocator
already knows the phase bit for every
pair of strips. For CUDA 13 it uploads one
32-bit value per strip after each choice
of placement, including the dense fallback.
That is 41184 bytes in place of 648.
For strip s let p be floor(s / 2).
The page in the first of six handles is
384 times floor(p / 64) plus p modulo 64.
In 128-byte lines the page starts at
page times 16384. Strip parity contributes
bit 13. The preferred phase contributes
bit five. The existing per-block formula
uses only bits below 13. It has a parity
term in bit five, which the preferred
phase toggles. So a single exclusive OR
with the uploaded value reproduces the
old sum and phase adjustment. The other
five planes keep their old displacement.
The original page boundaries, addresses,
strip lengths, slot mapping and panel
orders are unchanged. CUDA 12 still reads
the original packed bits.

## Checks

I ran the extracted address and traversal
calculations under address and undefined
behavior sanitizers. The plane check covered
15814656 blocks across both possible phases,
1518206976 tensor lines and 4048551936
factored vector stores. The walk covered
26592704 writes through the hidden and
projection stages, 850966528 panel reads
and 494208 finalized outputs. The exclusive
upper address was 65154318336 bytes in a
65229815808 byte allocation. Nine plane
faults and ten walk faults were detected.

The allocation simulation checked the
actual origin table during the upload.
It checked 6184 scenarios, including 6067
injected failures, 117 remaps and eleven
fallbacks among the successful setups.
The extracted input ownership, credit
and dependency programs match PR 1410
byte for byte.

## Device code

Against PR 1410 the CUDA 13.4.92 compiler
matched 59 of 65 bodies exactly. The square
opening used 4728 slots instead of 4744.
The middle went from 1768 to 1752 and the
side from 8248 to 8232. In the closing
layers the square went from 4040 to 3960,
the middle from 2224 to 2136 and the narrow
kernel from 5488 to 5344. All six register
counts stayed unchanged. The 1190 plain
matrix instructions remain with zero frame
and spill bytes. I checked the native input,
closing, exchange and gate order. Those
checks caught 66, 35, 16 and six mutations
respectively. All 64 CUDA 12.8.93 device
bodies matched PR 1410 exactly.

I also compiled two smaller tables on PR
1407 using one value per pair. A complete
32-bit page and phase gave 3984 square
closing slots. A 16-bit code gave 4016.
The per-strip version gave 3960 there as
well. Slot counts alone cannot resolve the
cost of more constant data.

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
