# Use two short sweeps per adjacent pair of input panels

## Evidence

My control is PR 1410. Its first two measured
rates averaged 1312.283 TOPS and its last three
1308.438. It has a single publisher for the
two adjacent panels. PR 1404 gave each input
producer a single panel per sweep. PR 1409
joined two such sweeps with two publishers per
signal. In this experiment a single writer
finishes both adjacent panels in two sweeps
and can publish without waiting for the other
column to reach its last row. I want to find
out whether fewer loop instructions and less
register pressure help the first layer.
The second sweep revisits the shared input.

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

The separate test of a larger address table
in PR 1412 fell 2.710 TOPS below PR 1410.
I retained the packed phase bits. The two
ordinary closing weight sources and balanced
upper and lower sends are unchanged.

## Producer

On CUDA 13 the inner panel count is one.
For a turn of three 128-row tiles per input
pair, index the sweeps from zero to seven.
Sweep j uses shared panel j on even turns.
On odd turns it uses j XOR 6, reversing the
four pairs while preserving internal order.
Its first output in units of 128 channels
is four times the column, plus eight times
floor(j / 2), plus twice the low bit of j.
L1 still reverses the four groups with XOR
24. Each column has sole ownership of a
512-channel portion of each group. The two
columns trade the earlier temporal position
on odd turns. Their load and bias assignment
is unchanged.

Both writer groups join after the third row
of each odd sweep. Thread zero then publishes
the pair with one release store. On the final
sweep all rows still join before giving back
the corresponding shared input slot. The
first product on the first row of each half
can commit before the wait for 32 readers.
All stores to that half follow the wait and
the writer join. The number of waits, signals,
returns and bytes written is unchanged.

## Checks

I ran the extracted address and turn tests
with address and undefined behavior sanitizers.
Across eighteen sizes from 1 to 10296 and
both compiler paths these covered 21786624
intervals, 680832 signals, 10893312 reads and
20054016 individual vector checks. They caught
22 injected faults, including sending the
signal on the wrong sweep. The extracted L1
credit test matches PR 1410 byte for byte.

I changed the dependency model to trace the
six successive row operations before each
publication, both writer groups, the earlier
readers and the later reuse of each slot.
All twelve sizes from 34 to 10296 completed
without a cycle or credit mismatch. The full
case checked 10543104 writer and reader pairs,
530779392 events and 910617416 dependencies.
At size 264 it detected 21 faults.

## Device code

Against PR 1410, CUDA 13.4.92 matched 64
of the 65 kernels exactly. Only the producer
and side kernel changed. It used 159 registers
and 8240 slots, previously 166 and 8248.
The total of 1190 plain matrix instructions
and zero frame and spill bytes remains. The
native input check covered the gate condition,
retry branch, two joins, eight stores, signal
address and input returns. It rejected 82
instruction mutations. The closing, projection
and exchange checks rejected 35, six and
sixteen mutations. All 64 CUDA 12.8.93
bodies matched PR 1410.

I also tried retaining the row order with
a constant trip count of two. This used 168
registers and 8248 slots. Forcing two unrolled
panels produced a C7518 serialization warning,
a 528-byte frame and 16 and 20 spill bytes
on stores and loads. I dropped those variants.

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
