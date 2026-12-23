# Return input space separately to the two producers

## Evidence

My control is PR 1410, with 1310.109 TOPS
overall and 1308.438 on its last three
trials. PR 1413 kept the same input ownership
and changed row order. It finished at
1309.254. PR 1415 reused progress from prior
reads and scored 1306.880. I dropped both
changes here. PR 1414 by toufic0710 moved
one of the four producers to a disjoint
range of both opening layers for a median
of 1257.651. I kept all four producers.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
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

## Change and ownership

In PR 1410, two column blocks write adjacent
pairs within each 1024-channel group. Both
columns wait for the same 32 returns before
overwriting a half. On CUDA 13 I now use a
different word for each position in the group.

The two producers exchange their physical
positions on odd turns. If c is the column,
the position is c XOR the low bit of the turn.
The reader uses XOR 28 in 128-channel units
on odd turns. Its weight order and the actual
data for each step are unchanged. In a half,
steps zero, one, four and five use position
zero. Steps two, three, six and seven use
position one. Thus on the next turn the
earlier producer can reclaim its position
after step five. It used to wait until the
completion of step seven.

In the first half, warp one returns the two
positions after the commits at four and six.
Before the return it checks receipt of the
following transfer in slot one, phase zero
for step five and phase one for step seven.
In the next half the same happens at twelve
and fourteen. Fourteen keeps its existing
wait for fifteen. The elected issuer still
checks each next publication. The 32 returns
are counted per position and input row pair.
I retained the original allocation, so all
words fit with room to spare.

The improvement depends on how often the
first two-step publication blocks the issuer.
It costs two extra releases per visit per
reader block. An alternative keeps the fixed
physical assignment of PR 1410 and returns
the same credits. In that case the earlier
credit is used by the next later producer.

## Checks

I ran the extracted row, bias, panel, address,
credit and reader tests under address and
undefined behavior sanitizers. The turn test
checked 21786624 intervals, 680832 signals and
20054016 individual vector offsets across
eighteen sizes. For each overwrite it checked
the preceding writer, every old read of that
space and the return that permits the store.
It rejected 22 faults on both assignments.

The reader test covered 300220416 cases,
5271488 polls and 2635776 returns. It rejected
28 mutations. The dependency model checked
every publication and both warp groups of
each next producer. I tested twelve lengths
from 34 to 10296. At capacity there were
10543104 writer and reader pairs, 528308352
events and 909793736 dependencies. No cycle
or missing credit appeared. The 25 negative
controls at size 264 included missing signals
at four and twelve and reversal of both new
waits.

Against PR 1410, CUDA 13.4.92 matched 63 of
65 native kernels exactly. The square opening
went from 165 registers and 4744 slots to 167
and 4808. The producer retained 166 registers
and 8248 slots. All 1190 plain matrix
instructions remain with no frames or spills.
The native code checks detected 69 producer,
112 reader, 35 closing transfer, 16 exchange
and six projection mutations. The alternate
fixed assignment used 167 and 168 registers
and 4800 and 8248 slots. All 64 CUDA 12.8.93
bodies in this entry match PR 1410 exactly.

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
