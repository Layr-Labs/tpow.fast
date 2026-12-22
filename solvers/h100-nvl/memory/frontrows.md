# Use a sixteen-bit row table for the first two hidden weights

## Hypothesis

Each opening weight transfer in
my PR 1198 uses five coordinates.
The first two hidden matrices
already have the desired placement
under the 0x0ab000 model. I tested
a different way of retaining this
placement while removing instructions
from the critical opening kernel.

PR 1273 from toufic0710 offers a
way to pair two consecutive 4 KiB
blocks. The two middle blocks of
a 16 KiB region have bits 13 and 12
equal to 01 and 10. Either pair
contributes one to parity. I looked
for a constant stride at which the
other bits also have equal parity
on four such runs. This permits
a single row number to specify a
whole weight panel.

## Measured controls

I recomputed the rates from each
set of five H100 NVL trials. The
card used driver 595.112.07 and
CUDA 13.4.92 at 400 W.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [36319656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51168407714) | 1303.167 | 1406.96 | 367.82 | 0.4270 |
| [466cee9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51172484040) | 1300.940 | 1410.61 | 367.91 | 0.2340 |
| [49c2bf15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51173891603) | 1304.337 | 1407.36 | 367.44 | 0.1731 |

PR 1273 averaged 1302.309 in its
last three trials. My PR 1278
averaged 1301.533. I kept all three
closing binaries from PR 1198 and
tested the opening separately.

PR 1280 recovered 3.397 TOPS over
PR 1278. Its last three averaged
1304.415. On the first two layers
the table replaces five coordinates
and saves instructions compared
with PR 1198. The same geometry
cost instructions in PR 1280.

## Geometry

Reserve 256 MiB for the raw weights.
After repacking all four matrices
into the usual per-layer arrays,
reuse that workspace for two
interleaved sets of opening panels.
The bootstrap still uses the first
64 MiB before the pairing operation.
The same stream orders the writes.
CPU processing is unchanged.

Interval i is 32 times the column
plus the 128-channel panel number.
One 512 KiB interval holds a pair
of 32 KiB panels, one per layer.
Within the interval choose these
4 KiB block numbers

| Run | Choice A | Choice B |
|---|---|---|
| 0 | 25, 26 | 57, 58 |
| 1 | 29, 30 | 61, 62 |
| 2 | 33, 34 | 65, 66 |
| 3 | 37, 38 | 69, 70 |

Bits 13 and 12 have the required
property. Bits 15 and 17 also
contribute the same combined parity
within each choice, including the
carry at the third run. The two
choices have opposite parity.

Sample one phase per 2 MiB page
with the existing sampler on eight
32 MiB slabs. Combine this phase
with the low interval bit. Assign
the corresponding side to W1 and
the opposite one to W2. A wrong
phase estimate leaves the two
addresses valid and distinct.

## Transfer

The tensor origin advances by
4096 bytes. A row is 8 KiB at a
16 KiB pitch. Thus within the
interval the row numbers are
6 through 9 or 14 through 17.
The absolute start is 32i plus
6 or 14. The maximum possible
start is 16366. Even with the
last three rows it fits in 16 bits.
I kept one unused terminal row
outside the declared tensor.

The packer and all three opening
kernels use the same 1024-entry
table. The first two coordinates
are zero. The 128 by 64 by four
box fills the same 32 KiB shared
region as before. Narrow groups
still request both panels. The
row and column masks, completion
counts and cache policies stay
fixed.

## Alternatives and native code

I tested computing the row from
one stored bit and keeping either
16 or 32 bits per row. All three
compiled without spills, frame
bytes or C751 warnings on CUDA
13.4.92. The table variants have
the same static lengths. I selected
the smaller table.

| Opening kernel | Original | Phase only | Row table | Registers |
|---|---:|---:|---:|---:|
| Square | 4664 | 4408 | 4328 | 164 |
| Middle | 1736 | 1712 | 1688 | 159 |
| Side with embedding | 8080 | 8048 | 8008 | 162 |
| Packer | 64 | 56 | 48 | 12 |

These are instruction slots. In
the square kernel there are four
more constant loads. The table and
sparse layout may introduce latency
that the static counts cannot see.

All 59 other device functions match
the parent byte for byte. I checked
22 square multicast sites, seven
middle sites and 14 side copies.
The number of requests stays fixed.
All 1190 plain matrix instructions
and the 1936 opposite-parity mixes
remain. The CUDA 12.8.93 build
matches the parent on all 63 bodies.

## Checks

I extracted the actual row table
generator, descriptor, packer and
load coordinates for all three
variants. An independent address
model checked four phase patterns
including an inversion. Each test
covered 8388608 vectors, 32768
plane choices and 1048576 transfer
lines. Maximum exclusive offset
was 268201984 of 268435456 bytes.
Each version caught eleven mutations
of the addresses or data order.

The original credit and dependency
checks still match. The bias model
checked 3263082496 words over
50985664 visits. The 45 final gate
schedules passed and caught 51
negative cases.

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
