# Reuse the measured progress of each input producer

## Evidence

My control is PR 1410. Its first two trials
averaged 1312.283 TOPS and its last three
1308.438. Reordering the rows to use shorter
sweeps in PR 1413 gave 1309.254 overall and
1308.246 for its last three. I kept PR 1410
and looked for work on the issue path that
the four independent producers can eliminate.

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

## One count for each producer

Each producer supplies the same two panels
of each 1024-channel group and all three
128-row tiles of its input pair. On CUDA 13
it writes a strictly increasing count into
its own word. The four words are spaced by
128 bytes. The counter range is 1 through
41184. The existing bundle reset still
clears all four. I retained the original
allocation, the two return points and the
32 returns needed to reuse an input half.

For successive 512-channel groups q, the
column is the low bit of q XOR the low bit
of the visit number. The visit number is q
shifted right three places. The required
counter value is one plus floor(q / 2).

At the end of the last row in each sweep,
256 writers join. Thread zero performs a
device release store. Each later release
by this same thread also orders its earlier
writes and the earlier joins. The reader
is elected once before its loop. It keeps
a lower bound on each column's completed
count. If that bound is too small it loads
with device acquire until it sees at least
the required count, performs the async
proxy fence and updates the bound. A hit
uses the previously acquired publication
and fence in the same issuing thread.
The first read starts from zero. The final
group has no lookahead past the end.

This can remove repeated global polling and
invalidation when the producer is ahead. It
adds compares, two saved values and repeated
writes to the same four cache lines. CUDA 12
continues using the two-writer flags.

## Checks

I restored only the counter code back to
the PR 1410 text in a copy and checked both
changed sources byte for byte. The original
producer, reader and credit order and the
activation addresses are unchanged. This
keeps the dependency from the requested
producer write, including the case where
the reader observes a later write by that
producer. It never waits for a future group.

I extracted the new acquire code and the
writer address. The model enumerated prior
observations of both columns and possible
new values with zero and two retries. The
range of each observation is bounded above
by the two halves available to its writer,
including the half that may just have been
returned. Tests included both column orders
and fourteen lengths from 1 to 10296. Under
address and undefined behavior sanitizers,
164736 publications and 35530544 reader
cases passed. The case enumeration took
12436480 load paths and 23094064 reuse paths.
The hardware hit rate remains unknown. All 13 injected faults
were caught. An uncached comparison read
every time and detected ten injected faults.

## Device code

Against PR 1410, CUDA 13.4.92 matched 63
of 65 native bodies exactly. The square
opening used 167 registers and 4760 slots,
previously 165 and 4744. The producer used
166 registers and 8240 slots, previously
166 and 8248. There were 1190 plain matrix
instructions and no frames or spills.
I inspected the issue lane, local state,
retry targets, comparisons, release store
and both kinds of fences. The native tests
detected 60 producer and 99 reader mutations.
The closing, exchange and projection checks
caught 35, sixteen and six more. In CUDA
12.8.93, 63 of 64 bodies matched PR 1410.
The opening square retained 3760 slots,
168 registers and an 80-byte frame.

Packing both counts into one register in
the source produced 168 registers and 4784
opening slots. Omitting the saved counts
gave 167 and 4736. Both alternatives had
the same producer as this version.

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
