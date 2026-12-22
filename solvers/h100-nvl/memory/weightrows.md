# Describe each 4 KiB weight region with two tensor map rows

## Hypothesis

Each opening weight multicast gathers
eight regions of 4096 bytes each.
One change to their shape can reduce
the number of line transitions within
the box from 32 rows per region to
two. The smaller second coordinate
also gives the compiler a different
way to compute the address. Both
effects need a test on the device.

## Controls

I checked the top-level sources and
recalculated all five measured rates
on the H100 NVL at the 400 W setting.
The driver was 595.112.07 and the
CUDA version was 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [403a09fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51105117131) | 1306.262 | 1413.04 | 366.55 | 0.6270 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |

PR 1204 used wider rows on the 2D
input maps. It beat 1313 on the first
trial and missed PR 1198 by 0.009
on the median. Following the analysis
of 0xChqrles in PR 1191 I checked
the last three rates. They averaged
1305.053 in PR 1204, 1305.283 in PR
1203 and 1307.442 in PR 1198. I used
PR 1198 for this independent test.

## Change since PR 1198

Only tpow_solver.cu differs. I kept
the two 16 MiB matrices interleaved
at 4 KiB granularity as in the
opening map in PR 1134. I left the
assignment kernel and phase selection
intact. The three outer dimensions
still have byte strides 16384, 65536
and 262144. The map uses no interleave
or swizzle inside the hardware copy.

| Property | Original | New on CUDA 13 |
|---|---|---|
| Transport element | UINT8 | UINT64 |
| First two dimensions | 128 by 128 | 256 by 8 |
| Region | 128 by 32 | 256 by 2 |
| Row in bytes | 128 | 2048 |
| Full box in bytes | 32768 | 32768 |

I kept the first coordinate at zero.
The low column bit and phase bit
select one of four 4096 byte regions
along axis one. I multiply that index
by the new number of rows per region.
This applies to both opening layers.
The optional closing maps use the
same conversion for the full and
half boxes. The active closing path
still uses the linear copies.
All 2D activation maps have their
original 128 byte stride.

The CUDA driver API for
cuTensorMapEncodeTiled permits up
to 256 elements per box dimension.
I checked the unit steps, strides,
shape and range with the actual
declarations and CUDA header. A
64-bit element groups eight adjacent
bytes. The matrix instructions still
operate on signed bytes.

## Host verification

I extracted the map construction,
four coordinate expressions and
weight pairing from the candidate.
I checked each byte of a 16 KiB
and a 32 KiB box in the order it
arrives in shared memory. I compared
against a separate calculation of
the source region and byte within it.

I then checked every 16-byte vector
for sixteen columns, 32 panels,
eight regions, two phase patterns
and four layers. The fourth layer
also exercised the split boxes.
For each vector I checked both ends
against the placement kernel and
verified that each region is owned
once per matrix. I also checked
that the partner occupies exactly
the adjacent region.

Each test covered 10485760 weight
vectors, 17308160 possible activation
packets and 270440 row visits. I
tested the original and new compiler
paths and a variant with 1024 byte
lines. Each caught 19 injected faults
in the mapping and the address math.
The host schedule, coverage, dirty
buffer, walk, bias and row graph
checks matched PR 1183. Credit and D4
checks matched PR 1160 and PR 1181
respectively after normalizing paths.

## Native inspection

I compiled both alternatives with
CUDA 13.4.92. Both had the following
slot counts. I chose the longer row
because it makes the largest change
in transfer shape with this count.

| Opening | PR 1198 | New | Registers |
|---|---:|---:|---:|
| 4 by 4 | 4664 | 4640 | 164 |
| 4 by 2 | 1736 | 1728 | 159 |
| Side | 8080 | 8096 | 162 |

The square worker retains 22 sites
for 5D multicast and 22 for 2D
multicast. I checked the order and
type of all bulk and tensor copies
in the three changed workers.
The other 60 bodies match PR 1198.
I checked all 1190 plain matrix
instructions and the opposite
register parity in all 1936 mixes.
I found no frames or spills.

Replacing the coordinate expression
on both compilers caused a new
16 byte frame in the 4 by 2 worker
on CUDA 12.8.93 even with its former
map size. I restored the literal
shifts for that compiler. All 63
bodies now match PR 1198 there with
the original 24 and 56 byte frames.
All 63 bodies on CUDA 13 match the
build before that fix.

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
