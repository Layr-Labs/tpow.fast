# Publish once per pair of 512-channel sweeps during the opening

## Evidence

My first four-sweep test in PR 1398 and the
eight-sweep test in PR 1404 averaged 1308.145
and 1308.183 over their last three trials.
The latter used a smaller inner loop with more
frequent publications. I wanted to measure
the smaller loop on the original publication
schedule. I used PR 1405 because it retained
the four-sweep opening and set a higher median
on that schedule. I also checked the redistributed
senders in PR 1407, which scored within 0.037
TOPS, and the loss from fewer waits in PR 1408.
The closing here is unchanged from PR 1405.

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

## Split the sweep and publication counts

PR 1404 changed two things together. Each
input producer performed one 256-channel panel
per row before changing rows, and its readers
waited for eight publications per turn. The
first change gives the compiler a known single
panel. The second adds a wait every two steps.

Here a producer still covers a 128-row tile in
one panel before advancing to the next tile.
The two column blocks collectively produce
512 channels for three consecutive tiles. Each
pair of sweeps now completes one quarter of
the input. The first six tiles of work in each
block, for example, produce the first two
sweeps. Only then do both writer groups join
before releasing the quarter. The two column
blocks each increment the same quarter counter.
The last sweep still joins once per row to
return the source slots after their final use.

The eight-sweep layout in global memory stays
the same as in PR 1404. The odd turn reverses
the groups of four 128-channel planes. The xor
on the reader is 28. With four sweeps it was
24. Choosing the xor from the publication count
would reverse pairs of panels within a quarter.
I use the number of sweeps for the layout, and
the number of publications for the counter
addresses. For writer sequence q the counter
is twice floor(q/2) plus the row pair. There are
82368 words per array. All 32 releases per half
remain in place before reuse. The input still
occupies 3 MiB. The older compiler retains its
two sweeps and two publications.

## Checks

I ran the actual extracted row, panel, address,
signal and reuse expressions with both compiler
paths under the address and undefined behavior
sanitizers. I checked 18 lengths up through
10296, including the final partial capacity.
The test counted 21786624 intervals, 680832
publications, 10893312 reader observations
and 20054016 individual vector checks. It
rejected 17 mutations including an early
publication and using the sweep index directly.
The separate credit test covered 300220416
cases, 2635712 polls and 1317888 returns. It
detected 22 mutations.

In the dependency model I checked the order
of both writer groups for all six row visits
before each signal and the paths from the
signal to each reader. I also checked half
reuse and the eight source slots. All twelve
sizes from 34 to 10296 completed. The largest
had 10543104 writer-reader pairs, 530779392
events and 907981640 edges without a cycle
or credit mismatch. It detected 18 deliberately
incorrect schedules at 264.

## Native comparison

CUDA 13.4.92 matched 63 of 65 device bodies
against PR 1405. The square opening stayed at
4720 instruction slots and used 165 registers
instead of 164. The producer fell from 8216
to 8200 slots and from 166 to 162 registers.
The matrix count stayed at 1190 plain operations
and no device function spilled or needed a
stack frame. I traced the writer predicate,
the join of the two writer groups, the eight stores,
the release address and both source returns.
The native check rejected 74 mutations. The
unchanged closing also passed the transfer,
projection and exchange checks with 34, six
and sixteen injected faults. All 64 CUDA
12.8.93 device bodies matched PR 1405.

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
