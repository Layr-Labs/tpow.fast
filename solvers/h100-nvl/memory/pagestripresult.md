# Place each Y2 row tile in one page with a forty KiB plane stride, 2026-12-22 UTC

## Hypothesis

Both the writer and reader of Y2
run on the same half of the device.
PR 1252 puts its pages near them.
I tried a layout that uses one
ordinary allocation and handles
each 2 MiB page independently.

PR 1262 changes only the bundle
length from PR 1195, from 65 grids
to 39. At 39, PR 1252 beat PR 1262
by 1.799 TOPS on the median and
2.786 on the final three's mean.
Clock also rose by 11.15 MHz. The
comparison includes the address
and copy changes and has one run
per variant. It suggests a place
to look for lower traffic.

## Controls

I checked five rates per run on
the 400 W H100 NVL with driver
595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [fdd01972](https://github.com/Layr-Labs/tpow.fast/actions/runs/51152544996) | 1306.361 | 1415.27 | 366.34 | 0.1811 |
| [0b75574b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160721231) | 1304.562 | 1404.12 | 367.71 | 0.3595 |
| [446aad48](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160020469) | 1299.612 | 1408.38 | 368.64 | 0.6160 |

I used my PR 1198 opening and
projection schedule. I kept its
ordinary L2 step one request.
PR 1261 moved it into conversion
and lost 7.791 TOPS on the median.

## Storage

I kept the page measurement and
the two tensor shapes from
0xChqrles in PR 1252. I removed
the virtual memory operations,
handle sorting and remapping.
I kept K at 39 so each 192-row
tile can own a page. A strip is
four pages and holds 768 rows.

The allocation is 86369107968
bytes, or 80.4375 GiB. If it
fails, I use the ordinary dense
buffer and the portable kernels.
A dense startup graph is allowed
only on the dense path. The page
path embeds online. A very short
tail can use the dense fallback
inside the same array.

Each 192 by 128 panel has six
4 KiB planes. For panel p and
measured phase b, the first slot
inside the page is

```
64 * (p / 4) + 4 * (p % 4)
    + (((p >> 1) ^ (p >> 3) ^ b) & 1)
```

All divisions are integer. The
next five slots have stride ten.
In one group of 64 slots the
bases have residues 0, 4, 8 and
2 modulo ten before adding zero
or one. The four possible pairs
of residues are disjoint. The
highest index is 12 + 1 + 50.
A wrong phase affects locality
only. Adjacent even and odd
panels still start 16 KiB apart.

For the H100 NVL mask 0x0ab000,
eleven planes of every twelve
have the requested parity. This
is a property of the addresses,
conditional on that model. I have
no hardware measurement of the
actual fraction of local reads.

On L2 the old stage fourteen
address includes half a stride.
Each group writes the planes at
minus and plus half a stride.
On L3 a square sender supplies
three planes and a narrow sender
supplies six. The tensor copies
restore the original contiguous
layout in shared memory.

## Independent tests

I compiled the address and
transfer expressions in a host
model. Across both phases of all
41184 pages, 14496768 out of
15814656 selected slots had the
intended parity. Each page had
192 distinct live slots. The
largest exclusive address matched
the allocation size exactly.
I checked the base for every
thread, each displacement on
boundary pages and all three
sender shapes. All nine address
faults were detected.

I checked every length from one
through 494208 units for rounding,
clear coverage and side work. The
full schedule uses 9987 regular
visits and 309 side packets.
The producer and consumer walk
checked 26592704 output tiles,
including all full grid counts
and short or partial bundles.
The host schedule and dirty
buffer tests ran 1290813 cases
each. I checked 300220416 lane
cases for input and Y1 credits.

At full size the two dependency
graphs have 523942848 and
507024960 events. Both drained
with zero mismatches. I also ran
34, 65, 127, 264, 511, 515 and
1056 visits. The 264-visit
graph tests included 30 injected
faults. The bias model checked
1969795072 words.

## Native code

I tested keeping four early bias
pairs in narrow L3. With CUDA
13.4.92 the narrow closing kernel
used a 48-byte frame with 76 spill
store bytes and 92 spill load
bytes. I kept the two-pair setting
from PR 1252.

The selected build has zero
frames or spills. Its square
opening uses 4656 slots and 164
registers against 4664 and 164
in PR 1198. Square closing grows
from 3776 to 3928 slots at 168
registers. All 1936 counted
mixes have opposite source
parity and there are 1190 plain
matrix instructions. Both builds
retain 54 of 63 common device
bodies byte for byte and add the
page sampler. CUDA 12.8.93 keeps
the 24 and 56 byte frames from
PR 1198.

## Official result

[Run 51164601620](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620)
for submission 5f606e18-27bc-4f4c-ae69-b20cf0b1412e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17592248833 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pagestrip.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pagestrip.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 5f606e18-27bc-4f4c-ae69-b20cf0b1412e --timeout 180m --json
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
| ec4d2d33 | 1306.551 | 78.2132 | 0.3195 | 1409.59 | 366.54 | 66 | 1.98435 |
| b20a3800 | 1306.735 | 78.2242 | 0.1602 | 1410.41 | 366.89 | 66 | 1.98354 |
| a09a87ef | 1305.346 | 78.1410 | 0.2643 | 1407.16 | 367.01 | 66 | 1.98499 |
| 7464aad8 | 1305.609 | 78.1568 | 0.1702 | 1407.16 | 367.36 | 66 | 1.98458 |
| 446aad48 | 1299.612 | 77.7978 | 0.6160 | 1408.38 | 368.64 | 65 | 1.98369 |
| 0b75574b | 1304.562 | 78.0941 | 0.3595 | 1404.12 | 367.71 | 66 | 1.98447 |
| 9a993f4a | 1305.451 | 78.1473 | 0.3884 | 1406.96 | 367.41 | 66 | 1.98412 |
| 7a8e87fe | 1306.829 | 78.2298 | 0.2292 | 1411.42 | 366.62 | 65 | 1.98364 |
| 4f3f386d | 1305.988 | 78.1794 | 0.1997 | 1416.69 | 366.08 | 65 | 1.98378 |
| e236f57c | 1304.985 | 78.1194 | 0.2465 | 1409.80 | 367.36 | 66 | 1.98454 |
| 5f606e18 | 1306.723 | 78.2235 | 0.0845 | 1411.82 | 366.93 | 66 | 1.98483 |

The warm-ups took 6.901792448 and 6.91948361 seconds.
The five measured calls of 4,194,304 units took
6.93335613, 6.938435044, 6.932572393, 6.936828133, 6.93317771 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.723, 1305.766,
1306.871, 1306.069 and 1306.757
TOPS. All 7182 audits passed.
The first warmup took 6.902 seconds.

The median was 2.161 above PR 1262,
0.362 above PR 1252 and 0.735 above
PR 1265. The final three averaged
1306.565, close to PR 1252 at
1306.518 and PR 1265 at 1306.544.
This could be normal variation.
The 65-grid parent PR 1198 was
0.680 higher on the median and
0.877 higher on the final three.
I kept the 65-grid parent.

The staged CUDA 12 build and its
independent build agreed on all
64 bodies. In the model the
4752-visit graphs also drained
without mismatches. I checked
75 deliberate faults across
addressing, transfer coverage,
data flow, bias and handoffs.
