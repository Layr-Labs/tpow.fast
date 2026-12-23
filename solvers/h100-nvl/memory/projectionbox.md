# Send the 8 KiB projection weight slice as four contiguous tensor rows

## Reason for this comparison

I returned to my 65-grid solver from PR 1376. In the 66-grid
version (PR 1381), the event after the last full closing
phase restored peak CPU use but gave up 3.952 TOPS on
the median. This test leaves batch scheduling alone.
It changes how the third group of the closing kernel
presents an 8192-byte transfer to the copy engine.

The regular column is already known when projection
starts. The older address path read the block index
again, recovered a cluster role, and added a multiple of
8192 to a global address. PR 1305 by toufic0710 showed
how to reuse the four column bits in the block metadata
and the existing warp election. I tried that on the
two-dimensional closing weights in PR 1350 with the old
linear request for the projection. PR 1350 was close
to its control. Here I combine the metadata path with
a dedicated two-dimensional tensor map for this smaller
request, on the four-slot version with the exchange.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [5a93eb03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243675999) | 1302.548 | 1405.14 | 367.53 | 0.5260 |

These are earlier official results. The difference between
PR 1348 and PR 1350 is below the variation seen on repeated
identical sources. I used the instruction counts to choose
which variant to send for measurement.

## Transfer dimensions and selection

The packed projection weights still occupy 131072 bytes.
The new view uses unsigned 64-bit elements and 256 elements
per row. Its 64 rows have a byte stride of 2048. One box
is the full width and four rows high. The two element
strides are one. There is no map interleave or additional
swizzle. The storage already has the order used by the
register-by-shared matrix instructions. Repacking or
requesting a hardware swizzle here would change the
meaning of the bytes.

For column c the box starts at row 4c. The byte address
of element x and byte b in row j of that box is

    (4c + j) * 2048 + 8x + b

where c is in [0,16), j in [0,4), x in [0,256) and b in
[0,8). This enumerates the original contiguous slice at
8192c through 8192c + 8191. The last byte for column 15
is 131071. The map goes through the three existing closing
launches as a grid constant. Its encoding is checked with
the other maps at initialization. A failed encoding
therefore cannot start the optimized pipe.

For a routed block the upper four bits of the metadata
are four times the cluster's logical column group plus the
column in the four-by-four route. This equals the original
expression using the low two bits of the group index.
I keep the opaque register constraint and elected lane
from the PR 1305 approach only on that CUDA 13 route.
On the side path the two supplemental lanes still
traverse the same eight pairs forward and backward.
The first thread of group two initiates that request.

## Order through the last step

The third group has waited down to one outstanding
matrix group when its four warps join on barrier three.
On the square path it signals barrier ten to the first
group immediately. The weight transfer uses the high
input that has just been consumed. The shared destination
starts at 188416 and ends at 196608, exclusive. It leaves
the retained weight panels intact. One elected thread in
warp eight supplies the 8192-byte expectation and sends
the box, retaining the high-priority L2 hint. Both the
address and thread choice are uniform over their required
scopes.

The existing phase test remains ahead of all eight
projection products. There is no additional arrival,
shared scratch space or synchronization between the
group issuing the transfer and the group handling the
new input. The output reduction, four-slot reuse,
exchange and final count passed to both digest paths
are the original ones. The old linear transfer remains
available with the CUDA 12 build.

## Local checks

I extracted the two tensor dimensions, column expressions,
packing body, route functions and destination into a
host test compiled with address and undefined behavior
sanitizers. It checked the identity permutation and 31
shuffles, all 131072 packed byte positions for each, and
the mapping back to their original weight values. I
compared the row view and the original linear view on
4194304 bytes in 512 transfers. The route checks covered
402504 selections, including both swap directions,
all square block ranks under the possible logical group
indices, and the supplemental role on each side block
through 16736 visits. Fourteen deliberate indexing,
packing or stride faults were rejected. These checks
exercise addresses and values on the host. They cannot
establish timing or GPU concurrency.

I compared three CUDA 13.4.92 builds. Using a fixed issuer
and the direct metadata expression gave 3784 instruction
slots on the square closing. Keeping the metadata
constraint with a fixed issuer gave 3792. The selected
elected version gave 3784, with one election instruction
in the kernel instead of two. It has 90 R2UR instructions
against 93 on PR 1376. The square closing uses 168
registers. The side closing stays at 160 and 5160 slots.

After matching the added argument on the closing kernels,
62 of 64 CUDA 13 bodies match PR 1376 byte for byte.
Each of the two changed bodies replaces one plain bulk
copy with a two-dimensional load. I checked the order
from the last group join through the transaction and
phase check to the first projection instruction. I also
checked the exchange and early bias loads. These checks
rejected 10 handoff faults and 17 changes around the
exchange and conversion. The full binary has 1190 plain
integer matrix operations and zero frame bytes. The
staged CUDA 12.8 build keeps 80 aggregate frame bytes.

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
