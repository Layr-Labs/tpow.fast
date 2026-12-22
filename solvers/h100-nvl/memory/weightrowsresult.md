# Describe each 4 KiB weight region with two tensor map rows, 2026-12-22 UTC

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

## Official result

[Run 51108821907](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108821907)
for submission d2d9eb6c-a8b0-45c7-951e-985e73dea6ea completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17566834008 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/weightrows.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/weightrows.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait d2d9eb6c-a8b0-45c7-951e-985e73dea6ea --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 23c5b96f | 1296.506 | 77.6118 | 0.3543 | 1404.12 | 368.89 | 66 | 1.95492 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |
| d53f79ba | 1306.079 | 78.1849 | 0.2199 | 1407.16 | 366.96 | 66 | 1.98461 |
| 2ac2e707 | 1307.003 | 78.2402 | 0.2192 | 1410.20 | 366.96 | 66 | 1.98460 |
| 06b89e20 | 1306.873 | 78.2324 | 0.5507 | 1410.20 | 366.10 | 66 | 1.98434 |
| 28468304 | 1294.196 | 77.4736 | 0.1319 | 1412.23 | 369.57 | 66 | 1.98388 |
| 07542bf2 | 1300.129 | 77.8288 | 0.2094 | 1409.59 | 367.79 | 66 | 1.96742 |
| 9bf79d9e | 1306.622 | 78.2174 | 0.6050 | 1411.62 | 366.75 | 65 | 1.98427 |
| 403a09fa | 1306.262 | 78.1958 | 0.6270 | 1413.04 | 366.55 | 65 | 1.98409 |
| 906b6a2b | 1307.394 | 78.2636 | 0.8902 | 1407.33 | 367.06 | 65 | 1.98337 |
| feffb4ac | 1305.089 | 78.1257 | 0.2406 | 1408.58 | 367.18 | 66 | 1.98466 |
| d2d9eb6c | 1305.447 | 78.1471 | 0.2740 | 1405.74 | 367.11 | 66 | 1.98411 |

The warm-ups took 6.89877541 and 6.9184812 seconds.
The five measured calls of 4,194,304 units took
6.934089516, 6.950052125, 6.931030743, 6.942097368, 6.940135291 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.585, 1303.584,
1307.161, 1305.078 and 1305.447 TOPS.
The first warmup took 6.899 seconds.
The last three averaged 1305.895.
All 7182 audits passed.

The opening worker saved 24 slots.
The median trailed PR 1198 by 1.956
TOPS and the later mean trailed by
1.547. The median clock was lower by
3.85 MHz. I restored the original
descriptor for the next experiment.
