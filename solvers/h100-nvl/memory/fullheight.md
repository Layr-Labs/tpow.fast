# Fetch the middle and side L3 input panels as full-height tensor copies

## Hypothesis

I am testing the transfer method
of the two regular narrow L3
routes. Each rank reads a full
24 KiB activation panel and
sends it to itself and its
partner. The square clusters
already use a tensor map for
each half panel. A full-height
map on the remaining routes
may shorten address generation
and change memory service at
the same byte count.

Saving even ten exposed cycles
per step on the slowest route
would be worth about 1.89 ms
per 16645-visit launch at
1410 MHz. This depends on the
other routes having slack.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [7c4905c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51121435294) | 1305.810 | 1410.61 | 366.56 | 0.9298 |
| [a40a5759](https://github.com/Layr-Labs/tpow.fast/actions/runs/51122959859) | 1306.103 | 1409.80 | 366.66 | 0.8331 |

I kept the schedule of PR 1198.
It averaged 1307.442 over the
last three trials. The early
return in PR 1217 gave 1303.738
in those trials and the cache
priority mix from PR 1218 gave
1304.680. I restored the usual
early eviction hint on regular
X3 reads for this test.

In my PR 1204 the first trial
of wider rows on the square
clusters reached 1313.544,
but the last three averaged
1305.053. I kept the original
128 byte rows for this test.
I added no speculative reads,
progress checks or additional
waiting.

## Implementation

Only tpow_solver.cu differs.
The host helper now takes a
compile-time height of 96 or
192. Its default is still 96.
On CUDA 13 the host encodes
one more tensor map with the
same source, extent, type,
promotion, strides and unit
steps. The box is 128 by 192.
I checked the box limits in
the [CUDA driver reference](https://docs.nvidia.com/cuda/cuda-driver-api/cuda_driver_api/group__CUDA__TENSOR__MEMORY.html).
On a driver or encoding error
the original dispatch check
rejects this path.

In the 4 by 2 and 1 by 2
launches this map occupies
the existing X3 parameter.
The square launch still uses
128 by 96. I limited the
new tensor copies to the
middle and regular side
branches of issue_l3. The
supplemental pairs retain
their ordinary bulk copies.
The L4 input uses a separate
map and stays unchanged.

In the middle cluster each
column selects one panel and
multicasts it to the pair
of readers four ranks apart.
In a side pair rank parity
selects the panel and both
ranks receive the copy. A
panel goes at offset zero or
57344 within the shared stage.
All 24576 bytes remain within
the activation portion. Each
receiver gets 49152 activation
bytes, including when both
weight panels are retained.

## Verification

I tested the extracted host
encoder using a stub for driver
lookup and encoding. I checked
the data type, addresses,
array dimensions, stride, box,
promotion and result. The test
covered both heights on 66
sizes, 132 positive cases and
792 failures including lookup
status, null function, encoding
failure, alignment of the byte
count and a line count beyond
the signed coordinate limit.
These tests do not invoke a GPU.

I extended the address trace
of PR 1218. For each of 16645
visits I checked the output
of transfer, global coordinate,
receiver mask, byte count and
shared destination against an
independent model. I also
checked that all five sets of
readers received every half.

| Group | Requests | Logical bytes |
|---|---:|---:|
| Square | 12783360 | 157081927680 |
| Middle | 2130560 | 52360642560 |
| Side | 2130560 | 52360642560 |

The sweep covered 52360642560
unique bytes, 21305600 half-panel
reads and fourteen detected
faults. The separate address
test checked 17308160 activation
half-panels and 65536 opening
weight vectors. I matched the
coverage, bias, credit, walk,
graph, host, dirty buffer and
D4 tests to the control after
path normalization.

## Native inspection

I built the changes separately
and together. On CUDA 13.4.92
the individual builds each
changed exactly one body.
Both matched the corresponding
body in the combined build
byte for byte. Each replaces
eleven bulk multicast sites
with eleven 2D tensor sites.
The middle body falls from
2136 to 2112 slots with 155
registers. The side body stays
at 4896 slots and 160 registers.
I checked the barriers and
instruction counts for phase
checks and matrix operations.
The other 61 bodies match PR
1198. All 1190 plain matrix
sites and 1936 mixes at opposite
parity remain. No frames or
spills.

On CUDA 12.8.93 all 63 bodies
match PR 1198 including the
24 byte opening frame and
56 byte closing frame.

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
