# Place regular Y3 near its writers and use one tensor request per quarter

## Question

PR 1162 placed activations near readers.
For the regular Y3 ring I want to test
the opposite choice. On the swapped
closing schedule, group B writes Y3 and
group A consumes it. I put those stores
on B's side of L2 using the existing
16-page latency probe. This is a single
change to the storage path in PR 1198.
I kept its weight paths, early release
before W5, bias retention, opening
layers and supplemental strips.

## Evidence and limits

I recalculated five rated trials per
row on the 400 W H100 NVL with driver
595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [b399f29a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51209379380) | 1292.041 | 1413.24 | 369.50 | 0.6265 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |

The older reader placements of dadon
in PRs 1156 and 1162 also changed other
parts of the pipeline. Their last three
means were 1304.099 and 1304.010. My
input-only PR 1173 averaged 1304.234.
None of those tests isolates stores
in the current L3 schedule.

The [relay store tests in PR 1301](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/swarm_2026-12-22/relay_stores.md)
by 0xChqrles found different power
for near and far stores on SXM at
equal traffic. TMA reads hitting L2
showed little difference on that
test. Those measurements concern
a different board. The NVL tests
there concerned Y2 and the three-way
split for reads was expensive. I
use one request for every 12 KiB
quarter on the regular path. Any
extra latency on reads or overhead
of the addressing could still cost
more than the placement saves.

The direct control is PR 1198. Its
last three trials averaged 1307.442.
PR 1326 mixed a side weight rotation
with a different last upper panel.
I removed both for this test. I
also avoided the change in W
retention measured in PR 1327.
PR 1329 with the exchange averaged
1306.386 on its last three trials.
I kept the original projection.

## Physical layout

I align a 32 MiB view inside a single
allocation. The old 9 MiB remains
available at the start. The regular
Y3 array starts at 12 MiB. I use
twenty 1 MiB slabs. In a visit the
slab is the output column in units
of 256 channels plus four for odd
visits. This leaves twelve slabs
shared by neighboring visits. These
are the first twelve reads in each
visit's existing K order. The read
credits and final publication are
unchanged.

Each slab contains two groups of six
4 KiB planes per row tile. The four
row offsets in 4 KiB units are
0, 3, 9 and 10. A phase bit from
the page probe toggles their low
bit. I add four for the second
128-channel panel. Successive planes
add forty. These steps preserve
parity under the NVL mask 0x0ab000
at all used offsets. I invert the
page choice for group B. An incorrect
placement prediction still gives the
same addresses to both ends of a
transfer.

The producer writes the original
16-byte vectors into those planes.
The coordinates of a read are zero,
32 times the selected offset, either
zero or three for the starting plane,
and the slab number. Each box covers
128 by 32 by 3 bytes. The regular
loads, the step-one lookahead and
both paths through the final split
use the same descriptor. The existing
multicast destinations, completion
barriers and shared byte offsets are
unchanged.

## Checks

I ran the extracted host calculations
with address and undefined behavior
sanitizers for all 1024 combinations
of the ten page bits. I checked 8192
row visits, 1572864 plane locations
and 50331648 tensor lines. Every
location had the requested parity.
All 589824 overlaps fell inside the
twelve-step prefix. The highest
exclusive end was 33390592 bytes of
33554432. The 3072 vectors in one
output tile covered every 16-byte
slot exactly once with the SW64
permutation. The tests caught all
thirteen injected errors.

The schedule, dirty buffer, coverage,
address, bias and credit checks agree
with the parent apart from the two
new address expressions. I checked
the gate on 45 schedules with 51
faults. The separate return test
ordered 45056 events and caught five
faults. I checked the order around
W5 in the generated instructions
and caught six more errors.

## Generated code

CUDA 13.4.92 has 63 bodies and no
spills or frames. Of these, 49 match
PR 1198 byte for byte. Eleven differ
only in 180 relocated references to
constant data. The other three are
the closing kernels. The square,
middle and side retain respectively
3776, 2136 and 4896 instruction
slots and 168, 155 and 160 registers.
I counted 1190 plain matrix
instructions and opposite source
parity for all 1936 mixes. CUDA
12.8.93 matches all 63 bodies of
PR 1198 including its two frames.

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
