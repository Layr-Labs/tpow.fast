# Hold two projection vectors per outer thread and retain three early bias pairs

## The comparison

The projection column is a constant on a square L4 block.
The address may differ across blocks. Within a block one
8 KiB tile is enough for all visits. I tried replacing each
linear transfer with a tensor transfer in PR 1385. That
cost 1.995 TOPS compared with PR 1376.

Here I tested the other way of reusing this column from
toufic0710 PR 1383. That entry also moved a multicast
of part of the next activation ahead of its original
time and introduced another synchronization point.
It scored 1301.536 TOPS. It is difficult to identify
the cost of each change from that result. I used
only the projection storage idea and kept the timing
of both halves of the next activation from PR 1376.

These are the official medians and sampled telemetry
I used to choose the comparison. I recalculated the
rates from the individual trial durations. PR 1321
is an earlier ring implementation with a different
upper weight transfer. PR 1376 is the direct control.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [4bcca277](https://github.com/Layr-Labs/tpow.fast/actions/runs/51244719268) | 1301.536 | 1411.22 | 367.76 | 0.2207 |
| [4bea144c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245838968) | 1304.505 | 1412.84 | 367.40 | 0.2463 |

## Weight lifetime

Only the CUDA 13 regular 4 by 4 closing path uses the
new loads. Each thread in groups zero and two reads two
aligned vectors before the loop from the packed column
selected by bits four through seven of the block
metadata. The 128 threads in group zero cover the
first two 2 KiB intervals. The other 128 threads cover
the last two. They reuse all eight words until the
block exits. Group one has no local copy.

The packed column number is constant for this block
over all visits. The values come from the same
per-invocation packing kernel as in the direct
transfer. No data are carried over to a subsequent
invocation. The side path with a changing column
keeps one transfer and the original barrier count.
The 4 by 2 path also keeps its original data source.

The first trade is one bulk copy per square visit
for two vector stores per participating thread and
eight arrival signals. The second is three of the
six L4 bias pairs that PR 1376 held early. These
are still read from the same bias bank when needed.
The ten early L3 pairs fit in the other branch. I
tested the compiler limit separately. Four L4 pairs
required an eight byte frame with four bytes of
spill stores and twelve bytes of spill loads. Five
pairs required 24, 20 and 28 bytes respectively.
One, two and three pairs compiled cleanly.

## Shared memory and ownership

The stores fill the same 8 KiB at offset 188416 from
the aligned base. At step 15 group two first waits
for its lower product and joins all four of its warps
at barrier three. It releases group zero at barrier
ten before writing the second half of the column.
Group zero passes that release and commits its final
product before writing the first half. Neither
producer touches the other half. The final product
is using a different portion of the stage.

Each producing warp writes both vectors for each
thread, fences the shared async proxy, synchronizes
its lanes and posts one release arrival. There is no
transaction byte count on this path. All three groups
wait on the iteration parity before reading the column.
The phase changes only after the eighth arrival.
The final reduction still uses the four-strip ring,
the vector exchange and the full-block handoff before
reuse. The projection arithmetic is unchanged.

I extended the closing event model with eight writers
and a common publication. For a full 17,160-visit
opening the closing path has 16,645 regular visits.
I checked 1,065,280 square projection handoffs.
The model has 857,824,960 events and 1,524,181,338
dependencies. All 3,207,996 tested order relations
held and the graph remained acyclic. I also ran
lengths 34, 107, 142, 262, 264, 265, 521 and 1056.
At 264 the negative controls include reversing the
order for each of the eight writers. These checks
exercise the modeled schedule, with device behavior
left to the ranked run.

## Byte comparison

I extracted the packing code, column choice, load
indices, stage offset and vector positions into an
address and undefined behavior sanitized test. I
ran an identity channel order and seven shuffled
orders over the full 131072 bytes of input each.
I varied the four row positions, all sixteen columns,
the order of the eight warps and the elected lane
of each warp. I filled the stage with an unrelated
value before each modeled visit.

The test checked 262144 vector loads, 269792 visits,
2210136064 bytes written, 2158336 arrivals and
414400512 vector reads across three groups. It
compared the stage against the original packed
column after publication. All sixteen injected
faults were detected, including duplicated vector
indices, a wrong column, a missing arrival and a
corrupted vector between readers.

## Compiled code

On CUDA 13.4.92, 62 of 64 native bodies matched
PR 1376 byte for byte. The side kernel retained
5160 slots and the one-arrival behavior. The
square closing kernel went from 3792 to 3800 slots
at 168 registers. I checked the two vector loads,
the two pairs of stores, both proxy fences, the
two elected arrival sites and the phase test ahead
of the projection. The square kernel lost one
linear bulk request. The tensor transfer, matrix
instruction, named barrier and reduction counts
were unchanged. I rejected 20 handoff mutations
and 17 mutations of the exchange path for this
configuration. The CUDA 12.8.93 build matched all
63 original bodies. No compiler spills were accepted.
This comparison leaves the opening, CPU split and
supplemental work count fixed.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
