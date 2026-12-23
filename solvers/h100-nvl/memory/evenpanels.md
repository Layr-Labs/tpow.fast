# Send two complete 56 KiB panels for the last step of layer four

## Motivation

My PR 1398 used a 44 KiB request followed by
a 68 KiB request for the final 112 KiB stage
of the square layer four path. The earlier
request had two 12 KiB weights, one 8 KiB
weight and one 12 KiB input slice. That gets
the first four products of the third warpgroup
under way. All groups need more data before
they can finish the last four products.

This change uses the earlier retirement of the
entire upper panel at step thirteen. I move the
remaining 12 KiB upper input to that request.
It removes one later activation request per
row of the cluster. Each stage still moves
the same number of bytes. The earlier packet
may now take longer to arrive, and its slowest
sender grows from 12 to 16 KiB. The benefit
depends on how much time can be saved on the
other packet.

In my PR 1209 three weight senders worked well
with just the last 12 KiB of input. My PR 1355
redistributed the original 68 KiB second packet.
Its median finished 0.099 below PR 1350 with
a higher average on the final three trials.
Here I change which data are in each packet.
The two weight requests in the second packet
keep their previous locations.

The control is PR 1398. Its last three averaged
1308.145 against 1308.183 in PR 1404 with eight
input sweeps. The median of PR 1398 was 0.358
higher. The difference is small. I held the
opening at four sweeps to isolate the closing.
I recomputed these rates from the public H100
NVL measurements. The target based on PR 1177
is 1312.89984 TOPS.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [20b96d5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51227949224) | 1306.155 | 1410.41 | 367.11 | 0.2353 |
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

## Order of the transfers

The change is local to the CUDA 13 four by four
closing with linear weights. At step thirteen
the two K128 products are committed separately.
The upper one goes first. Warpgroup zero waits
until at most one group is outstanding. Its
first warp joins the first warps of groups one
and two on barrier seven. The other groups have
drained step thirteen. The upper half can now
be replaced. The lower half is still protected
by the original second return.

Let d be the xor of the row and column of a
source. A source at d equal to zero or one
takes the corresponding 16 KiB of the 32 KiB
upper weight and sends to its column. The
source at two takes the last 12 KiB of input
and the source at three takes the preceding
12 KiB. Both send to their respective rows.
Every destination receives these four parts
and every sender must see four permissions.
I generated the 16 return masks by inverting
this assignment over the seven destinations
already mapped by the dense return path.
The separate upper barrier still receives
four arrivals per source per visit.

After waiting for all of its outstanding work,
group zero posts the ordinary lower permissions.
The first two columns of each row take the
two 12 KiB input halves. Rows two and three
of each column take the two 16 KiB weight
halves. The existing permission mask covers
these senders including the local drain. The
other permissions still arrive to close the
ordinary odd phase. This leaves four sources
sending 28 KiB each and four sending nothing
in the second packet. The other eight send
one request each. Both transaction barriers
expect 57344 bytes per receiver.

I kept the wait for the lower data between
the two groups of four matrix instructions
in warpgroup two. The other groups still
wait on both sets of data before the first
matrix instruction of step fifteen. The
projection weight replaces only the last
8 KiB of the upper input after the prior
readers finish. The two projection gates,
the output ring, publication, panel order,
arithmetic and host code are unchanged.

## Tests

Only tpow_solver.cu differs from PR 1398.
I extracted the transfer code, routing table
and dense return routine and checked both
compiler paths with address and undefined
behavior sanitizers. For each path I covered
9987 regular visits, four clusters and sixteen
ranks. I checked both turn directions, real
panel strides and all source and destination
offsets at 256-byte resolution. Each path
made 639168 stage checks, 1278336 requests
and 5113344 deliveries. The model verified
73304899584 delivered bytes, no overlaps or
gaps and exactly the required upper return
set. The checks detected 20 injected faults
on CUDA 13 and 14 on the older path.

I added the early permission, request and
receipt to the dependency model. Every remote
early request depends on its actual destinations
retiring the upper product. I checked that the
lower request still waits for the full drain
and that group two cannot consume the lower
panel before its own receipt. I ran twelve
batch sizes from 34 to 10296 including the
sizes either side of the final packet boundary.
The full case has 9987 regular visits, 511499136
events and 910992442 dependencies, with no cycle
or mismatch. The 264 case detected 37 injected
ordering and credit errors. This is a dependency
test without a hardware timing model.

With CUDA 13.4.92, 64 of 65 device bodies are
identical. The square closing went from 4040
to 4048 slots with 167 registers. There are
1190 plain matrix instructions and no frame
or spill. I checked the native ordering of the
two waits, the copies, the 56 KiB counts and
the final groups of four matrix instructions.
The check detected 34 changes. The projection
and ring checks detected another six and sixteen.
CUDA 12.8.93 retains all 64 bodies of PR 1398
including the original 80 bytes of frame.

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
