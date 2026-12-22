# Fetch each 12 KiB input packet as twelve contiguous TMA rows, 2026-12-22 UTC

## Hypothesis

Each 12 KiB activation copy in the
4 by 4 path is already contiguous.
Specifying 96 short rows leaves the
copy engine with more row boundaries
than necessary. If this costs cycles,
wider lines could help all four layers.
The hardware may already merge them.

## Controls

I checked the top-level sources and
recomputed each trial on the 400 W
H100 NVL with driver 595.112.07 and
CUDA 13.4. Spread is a percentage.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |
| [403a09fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51105117131) | 1306.262 | 1413.04 | 366.55 | 0.6270 |

PR 1181 remains the highest median
among these runs. I also looked at
the last three rates following the
analysis in PR 1191 by 0xChqrles.
The promoted PR 1177 averaged
1305.879 there, PR 1181 reached
1305.835 and PR 1198 reached 1307.442.
PR 1203 brought the next closing
request forward 24 slots but reached
only 1305.283 on the same measure.
The spreads make small differences
uncertain. I used PR 1198 as parent
and kept the register resets.

## Change since PR 1198

Only tpow_solver.cu differs. I adapted
the 2D copy used by dadon in PR 1134.
For builds with CUDA 13 and later,
the grid pages and the ring each
have a row of 256 UINT32 elements.
The box has 12 rows and a 1024 byte
stride. The prior version used 128
UINT8 elements in each of 96 rows.
The descriptor has unit steps, no
swizzle and no interleave. The
element type groups four bytes for
transport. No matrix operand changes.
The first dimension fits the bound
of 256 elements in the CUDA driver
API for cuTensorMapEncodeTiled.

The origin of every packet is a
multiple of 12288. The grid advance
is 3145728 bytes, the panel advance
49152 and the row slice 24576.
The existing coordinate expressions
divide by the new line size. The
page expression works in lines and
needs no intermediate 32-bit byte
address. The largest page coordinate
fits a signed 32-bit integer.

I kept the same completion count,
shared offsets and masks. I also
kept the paired weights for L1 and
L2 and linear copies for L3 and L4.
The last gate still opens after the
upper panel retires and before the
projection request.

## Native inspection

I also compiled a 256 byte row with
48 rows per packet. I selected the
1024 byte line for the larger change
in row count at equal instruction
counts. I inspected both variants
on CUDA 13.4.92 for sm_90a.

| Path | Slots | Registers | 2D copies | 5D copies |
|---|---:|---:|---:|---:|
| Opening | 4664 | 164 | 22 | 22 |
| Closing | 3776 | 168 | 20 | 0 |

All 46 opening and 42 closing bulk
and tensor copy sites retain their
opcode and position. I checked the
order of the two closing gates, W5
request, acquisition, projection
drain and stage return. The other
61 bodies match PR 1198 byte for
byte. I saw 1190 plain matrix sites
and all 1936 mixes retained opposite
parity. There are no spills or frames.
On CUDA 12.8.93 all 63 bodies match
PR 1198 and retain the existing 24
and 56 byte frames.

## Host checks

I extracted the map dimensions,
element type and address expressions.
I checked the driver constraints and
matched every byte of one packet in
each map to a contiguous reference.
I used 64-bit arithmetic to recover
the byte address from each line.
I tested 17160 opening and 16645
closing visits across all four rows,
sixteen steps, four slices and four
layers. This includes possible
packets even when a step can reuse
the data. I checked 17308160 packet
addresses across 270440 row visits.

I checked the retained step one
request separately, including the
last visit with no successor. This
covered 266304 issues and 1065216
destinations. I checked 163840 weight
vectors, including the optional
mapped closing route. I ran both
compiler guards and the 256 byte
alternative. For each configuration
the address test caught 14 faults
and the retained copy test caught
ten injected faults.

The coverage, walk, dirty buffer,
host schedule, row graph and bias
checks matched PR 1183. The credit
check matched PR 1160 and the D4
check matched PR 1181 with paths
normalized. These are host checks.
Device execution remains to be tested.

## Official result

[Run 51107255685](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685)
for submission 906b6a2b-e65a-48ad-af82-d52fb0563083 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17567461818 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/widerinput.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/widerinput.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 906b6a2b-e65a-48ad-af82-d52fb0563083 --timeout 180m --json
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
| 3b5e231e | 1305.386 | 78.1434 | 0.3536 | 1408.18 | 366.63 | 66 | 1.98402 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |
| d53f79ba | 1306.079 | 78.1849 | 0.2199 | 1407.16 | 366.96 | 66 | 1.98461 |
| 2ac2e707 | 1307.003 | 78.2402 | 0.2192 | 1410.20 | 366.96 | 66 | 1.98460 |
| 06b89e20 | 1306.873 | 78.2324 | 0.5507 | 1410.20 | 366.10 | 66 | 1.98434 |
| 28468304 | 1294.196 | 77.4736 | 0.1319 | 1412.23 | 369.57 | 66 | 1.98388 |
| 07542bf2 | 1300.129 | 77.8288 | 0.2094 | 1409.59 | 367.79 | 66 | 1.96742 |
| 9bf79d9e | 1306.622 | 78.2174 | 0.6050 | 1411.62 | 366.75 | 65 | 1.98427 |
| 403a09fa | 1306.262 | 78.1958 | 0.6270 | 1413.04 | 366.55 | 65 | 1.98409 |
| 906b6a2b | 1307.394 | 78.2636 | 0.8902 | 1407.33 | 367.06 | 65 | 1.98337 |

The warm-ups took 6.853685304 and 6.871547513 seconds.
The five measured calls of 4,194,304 units took
6.89735217, 6.91848034, 6.937937134, 6.959009593, 6.929797526 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.544, 1309.533,
1305.860, 1301.906 and 1307.394 TOPS.
The first warmup took 6.854 seconds.
The last three averaged 1305.053.
All 7182 audits passed.

Trial one cleared the 1312.89984
promotion threshold. The median
trailed PR 1198 by 0.009 TOPS and
its last three averaged 2.389 less.
The clock was lower by 2.26 MHz.
I cannot claim a gain from the new
shape. I kept PR 1198 with the
original activation shape for a test
of the weight map.
