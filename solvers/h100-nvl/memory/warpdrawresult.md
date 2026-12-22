# Keep every L4 bias word accessible in registers on the square cluster, 2026-12-22 UTC

## Hypothesis

Each visit uses the same 256 bias
words when a closing block has a
fixed column. The six pairs that
each lane keeps across visits are
duplicated in eight sets of lanes.
The rest cost 26 shared loads per
thread during quantization. I used
some of that duplication to keep
all 256 words available through
a warp. This trades the shared
loads for more instructions with
short register dependencies.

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
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [71800a97](https://github.com/Layr-Labs/tpow.fast/actions/runs/51113301578) | 1306.004 | 1407.77 | 367.26 | 0.3141 |

I compared PR 1210 by 0xChqrles
against PR 1195. All ten source
files matched byte for byte.
The medians differed by 0.097 TOPS.
The last three trials averaged
1306.876 and 1306.998. The earlier
release in my PR 1198 reached
1307.442 by this comparison. I
cannot infer a reliable difference
from these few runs.

My PR 1209 reached 1307.292 on
the last three trials. I kept the
two original W4 sources, earlier
gate ten and dense ring in PR 1198.

The longer polling hints in PR
1211 reached 1306.004. I kept
all original empty-stage waits
for this independent test.

## Register layout

Only tpow_solver.cu differs.
The change is limited to the
square closing worker on CUDA
13 or later with persistent bias.

Denote the column group by p
from 0 to 31 and the lane by l
from 0 to 31. Each group covers
eight channels. Each thread uses
the two bias words starting at

    8*p + 2*(l & 3)

Slots zero and one still provide
the first two groups directly.
For j from zero to three, slot
two plus j now holds the pair at

    64*j + 2*l

For any group p from two onward
take j equal to p divided by eight,
rounded down. The pair comes from

    owner = 4*(p & 7) + (l & 3)

Substitution gives the original
two indices, including for the
last group and lane. The original
odd and even word swap is applied
after selection.

I used the [PTX indexed shuffle](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-shfl-sync).
The segment mask in 0x31f keeps
the low two lane bits. The index
operand supplies the high three.
The largest selected lane is
28 plus the low two bits, within
the bound of the same value.
Every lane in a warp uses the
same group number and full mask.
The wrappers keep all 384 threads
in this epilogue for a given tile.

## Verification

I extracted the offset, preload
loop, selection, multiply and
packing expressions. I substituted
host functions for shared loads,
shuffle routing and byte permutes.
I checked the exact two inputs
and the top byte of each multiply
and add against independent scalar
indexing. I included all lanes
of all twelve warps at the first
three and last visits. In between
I rotated one full warp per visit.
I used 16645 fixed-column visits
and checked 65 visits on each of
three fallback paths.

The selected layout covered
69562368 products and 32042880
shuffle results. Each of eight
layouts caught nine injected faults
in the loads, retained values,
mask, source or component. I also
regenerated coverage, walk, dirty
buffer, host and row graph checks
from PR 1183, credits from PR 1160
and address and D4 checks from
PR 1181. Those matched after
normalizing paths.

## Native inspection

I compared ordinary shuffle indices
against the immediate field. Loads
count shared pair loads after L4
drains. Shuffles include any issued
just before that drain. The last
column counts same-parity sources
in 128 L4 multiply and add sites.

| Layout | Registers | Slots | Loads | Shuffles | Same |
|---|---:|---:|---:|---:|---:|
| PR 1198 | 168 | 3776 | 26 | 0 | 0 |
| Last eight | 168 | 3808 | 19 | 16 | 16 |
| Last sixteen | 168 | 3816 | 12 | 32 | 32 |
| Last 24 | 168 | 3832 | 5 | 48 | 22 |
| All | 168 | 3824 | 0 | 64 | 8 |
| Last eight, field | 168 | 3792 | 19 | 16 | 16 |
| All, field | 167 | 3808 | 0 | 64 | 10 |
| One direct, field | 167 | 3816 | 0 | 62 | 14 |
| Two direct, field | 168 | 3808 | 0 | 60 | 8 |

I chose the last option for the
fewest shuffles with no repeated
shared loads. The extra slots and
eight same-parity pairs could cost
more than the saved loads. I checked
the source register, field and
index of each shuffle against the
layout, all 96 pack sites, both
gates, W5 acquisition and the
projection drain and return.

On CUDA 13.4.92 the remaining 62
bodies match PR 1198. There are
no spills or frames, 1190 plain
matrix sites and 1928 mixes at
opposite parity. All 63 bodies match PR
1198 on CUDA 12.8.93, including
the 24 and 56 byte frames.

## Official result

[Run 51114688654](https://github.com/Layr-Labs/tpow.fast/actions/runs/51114688654)
for submission 30727c02-d76f-43e7-98ef-ed208bd9f465 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17571416704 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/warpdraw.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/warpdraw.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 30727c02-d76f-43e7-98ef-ed208bd9f465 --timeout 180m --json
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
| 403a09fa | 1306.262 | 78.1958 | 0.6270 | 1413.04 | 366.55 | 65 | 1.98409 |
| 906b6a2b | 1307.394 | 78.2636 | 0.8902 | 1407.33 | 367.06 | 65 | 1.98337 |
| feffb4ac | 1305.089 | 78.1257 | 0.2406 | 1408.58 | 367.18 | 66 | 1.98466 |
| d2d9eb6c | 1305.447 | 78.1471 | 0.2740 | 1405.74 | 367.11 | 66 | 1.98411 |
| fde975c9 | 1305.210 | 78.1329 | 0.2037 | 1409.19 | 366.99 | 66 | 1.98392 |
| 13351c19 | 1304.511 | 78.0910 | 0.0986 | 1410.61 | 367.33 | 66 | 1.98400 |
| aa5bf298 | 1306.850 | 78.2311 | 0.1082 | 1408.58 | 366.94 | 66 | 1.98480 |
| 57d09149 | 1307.587 | 78.2752 | 0.4317 | 1411.62 | 366.24 | 65 | 1.98320 |
| 93811775 | 1306.463 | 78.2079 | 0.3019 | 1409.19 | 366.21 | 65 | 1.98396 |
| 71800a97 | 1306.004 | 78.1804 | 0.3141 | 1407.77 | 367.26 | 66 | 1.98402 |
| 30727c02 | 1305.306 | 78.1386 | 0.5529 | 1414.86 | 366.93 | 65 | 1.98390 |

The warm-ups took 6.882874798 and 6.905905971 seconds.
The five measured calls of 4,194,304 units took
6.921675216, 6.940882638, 6.96005302, 6.940711977, 6.952997766 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1308.928, 1305.306,
1301.711, 1305.338 and 1303.032 TOPS.
The first warmup took 6.883 seconds.
All 7182 audits passed.

Removing 26 repeated shared loads
with 60 shuffles did not improve
this worker. Despite a higher
median clock, the median fell by
2.097 TOPS compared with PR 1198.
The last three trials averaged
1303.360, down 4.082. I restored
the direct and shared bias reads.
This result cannot isolate the
cost of the extra instructions
from the shift in the W5 check
or the register assignments.
