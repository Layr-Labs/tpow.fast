# Keep two generations of the online input in separate banks

## Evidence

My control is PR 1410. Its median of 1310.109
TOPS is 2.791 below promotion. The last three
trials averaged 1308.438. PR 1416 with separate
returns per position finished at 1309.034 with
a last-three mean of 1308.585. I kept PR 1410
as the control. I dropped the extra middle
registers of PR 1418 and the larger publication
groups of PR 1419.

The earlier 57f57ebc test by akki-rock05
extended the buffer from two full generations
to three. It measured 1282.815 against a
1291.269 parent. PR 1399 reduced the footprint
of PR 1398 to 1.5 MiB and lost 1.876 TOPS.
The current input uses one 3 MiB generation,
four sweeps, a signal for two consecutive
steps and one return for a whole half.
Here I tested two full generations with
that signal layout. The aim is to let the
four input producers absorb variation while
their third warp groups finish the preceding
output. A second 3 MiB of input may evict
other data before it is read.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |
| [ed6c6e5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234) | 1307.880 | 1413.45 | 366.18 | 0.6199 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [25ecc36c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749) | 1306.600 | 1411.22 | 366.93 | 0.5936 |
| [9f6a77b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51277525573) | 1307.399 | 1408.58 | 366.23 | 1.2995 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [34dc9203](https://github.com/Layr-Labs/tpow.fast/actions/runs/51279598165) | 1257.651 | 1451.44 | 353.60 | 0.5582 |
| [59ce2bed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51280204769) | 1306.880 | 1412.84 | 366.39 | 0.1538 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |
| [3578f041](https://github.com/Layr-Labs/tpow.fast/actions/runs/51285195497) | 1306.575 | 1406.15 | 366.70 | 0.8558 |
| [b1fa8c4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51286672728) | 1307.577 | 1414.05 | 366.22 | 0.8254 |

## Order and reuse

In the CUDA 13 input branch, 64 times the
49152-byte activation stride is 3145728 bytes.
I added that many bytes to the ring allocation
and to its extent in the tensor map. The input
region begins after the same 6 MiB used for the
first regular intermediate. The closing phase
still uses the first 3 MiB of the supplemental
region. The online reader uses panel numbers
0 through 31 and the row contributes either
zero or another 32 strides before the within-row
offset. This leaves bit six free to select
the second bank.

On an odd turn each producer adds 64 strides
to the address. The reader folds that bit
into the existing 24 mask, making it 88. This
changes only the physical location. The same
weight and bias pair, step and publisher are
used. A producer checks reuse every two sweeps
as before. Its first eight sweeps fill both
banks. After those, it waits on the half last
used eight sweeps ago. Each half still has 32
reader returns, checked after the first product
and before the first store. The number of
counter words and the eight input row slots
remain unchanged. The other compiler branch
keeps one bank.

## Checks

I checked the actual producer and consumer
expressions, including the reversed panel order
on odd turns. I ran both compiler paths and an
alternative layout with the second bank in
logical weight order. For each layout the model
checked 18 lengths, 10893312 reads and 20054016
vector positions. It checked the tensor lines
of all four slices, the 3 MiB boundary, the
release target and address reuse. It detected
25 faults. The separate credit test covered
300220416 cases, 5271488 polls and 1317888
returns. It detected 22 changes. Both tests
used address and undefined behavior sanitizers.

The event model checked 12 lengths. With
10296 visits it compared 10543104 producer
and reader pairings over 528308352 events
and 907157944 edges. Every reuse after two
turns received its matching credit. There
was no edge to the intervening bank. There
were no missing arrivals or circular waits.
All 25 injected errors at 264 visits were
detected.

I matched 63 of 65 CUDA 13.4.92 device bodies
to PR 1410. The opening square still uses
165 registers and 4744 slots. The producer
uses 166 registers and 8248 slots. The
alternative arrangement grew the square
to 4768 slots. The selected build has 1190
plain matrix instructions, no spills and no
frame. The checks of the bank selection,
release targets, polling, joins and stores
caught changes to 75 producer and 103 reader
instructions. The checks of the final packet
pair, ring and handoff caught 35, 16 and six
changes. All 64 CUDA 12.8.93 bodies matched
PR 1410, including the 80 byte opening frame.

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
