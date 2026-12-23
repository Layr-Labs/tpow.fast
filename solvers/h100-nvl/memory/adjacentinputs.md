# Have one writer release both input steps of a 512-channel group

## Evidence

My PR 1407 is the control for this change.
It used four input sweeps and two writers per
publication. The last three readings averaged
1308.084. My PR 1404 used eight sweeps with two
writers per publication and averaged 1308.183
on its last three. Publishing every second
sweep in PR 1409 gave 1306.858. Here I use
the original four sweeps but change the work
assigned to the two producers so that each
can publish independently.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |
| [ed6c6e5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234) | 1307.880 | 1413.45 | 366.18 | 0.6199 |

## Consecutive input steps

Each of the two producer blocks assigned to
a pair of rows used to supply alternating
256-channel panels. Both had to finish before
even the first input transfer could start.

On CUDA 13 I give each producer a consecutive
pair of panels. For each of its eight weight
slots p and column c, the source panel is

    4 * floor(p / 2) + 2 * c + (p & 1)

The same expression selects the bias. Both
panels in a block are stored with two
128-channel plane strides between them.
The other column starts four planes later.
The sweep still covers 1024 channels and three
128-row tiles. The input layout uses the same
odd-turn xor of 24 as the four-sweep control.

After the final row in each sweep the two
writer groups join. Thread zero issues one GPU
release store to its own word. With sweep index
q counted across turns, the index is

    2 * (2 * q + (c xor (turn & 1))) + row_pair

Every word has one writer. On odd turns the
second column produces the first two reader
steps because the opening reverses the order
of the channel pairs. The reader acquires
one signal before its first transfer and one
after the even step commits for each following
pair. The async proxy fence remains. The
word arrays now have 164736 entries each.
They are cleared on the existing stream with
the rest of the counters.

Both column blocks still wait for 32 reader
releases before replacing each half. The
signals for the previous input slots and the
projection schedule remain as in PR 1407.
CUDA 12 retains the two original publishers
per word. The only other local variant kept
a release add instead of a store at each of
the new single-writer addresses.

## Functional checks

With the address and undefined behavior
sanitizers I ran the extracted weight, bias,
row, publication and reader expressions over
18 lengths including 10295 and 10296. Both
compiler paths were included. The comparison
covered 21786624 intervals, 680832 signals,
10893312 reads and 20054016 individual vector
checks. It detected 20 injected faults. The
credit test covered 300220416 cases including
5271488 polls and 1317888 returns. It caught
22 deliberately incorrect cases.

I changed the dependency model to verify
which column releases each word, including
the order of the two writer groups at each
of the three row visits. It checks every
reader and the return edge to each later
writer. All twelve positive sizes from 34
to 10296 completed with zero cycles and
credit mismatches. At capacity there were
528308352 events and 907157960 dependencies.
It detected 21 faults at size 264 including
two deliberate reversals of store order
and a duplicate writer.

## Device code

Against PR 1407 the CUDA 13.4.92 compiler
matched 56 of 65 device bodies exactly. In
seven more I checked every differing
instruction. Only the admission offset moved
with the size of the counters. The square
opening went from 4720 to 4744 slots and 164
to 165 registers. The producer went from 8216
to 8248 and kept 166 registers. The 1190 plain
matrix instructions and zero frame and spill
counts remain.

I traced the reuse condition, both input
products, the join of the writers, the eight
stores, both release fences, the new address
calculation and the final store in the native
instructions. It detected 66 mutations.
The closing transfer, projection and exchange
checks detected 35, six and sixteen changes.
All 64 CUDA 12.8.93 bodies matched PR 1407.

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
