# Reduce the distance between middle activation planes from 128 MiB to 16 MiB, 2026-12-23 UTC

## Experiment

I tested the longer batch in PR 1395. Its
two opening and closing shapes use the same
static instruction counts as PR 1393. The
middle of a visit spans six widely spaced
locations. In the 128 MiB layout the distance
from first to last is 640 MiB. The two planes
written by a single warpgroup are separated by
128 MiB. A smaller distance requires more handles
and more setup. I want to isolate this tradeoff
with the same number of visits, strips assigned
to each shape, tensor requests and synchronizations.

In PR 1380, 0xChqrles reported that the cost in
the first two layers grew with the distance between
pages written together on their NVL. They measured
a 16 MiB first translation level entry and a small
extra cost on a miss. They also showed that changing
the handle size on its own had little effect on
isolated dependent reads. My aim here is to change
the pattern of writes under load. A shorter pitch
can also change the address bits used for memory
partitioning. The probe still decides the 4 KiB
choice at setup. It makes no promise about the
rate on any particular allocation.

My PR 1395 scored 1307.059. Its five rates were
within 0.2170 percent of one another by the published
spread metric. Its last three averaged 1307.957,
3.496 higher than in PR 1393, but the official
median was 0.017 lower. Neither build demonstrated
enough of an improvement to qualify for promotion.
In PR 1395 the five measured setup times were
0.713 to 0.809 seconds. Those provide a reference
for the cost of the new allocation.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |

## One constant

The only changed line selects eight 2 MiB pages
per virtual memory handle. A group is still six
handles. It now covers 16 strips in 96 MiB.
Each handle holds one plane for each of the
eight strip pairs. A store pair has 16 MiB between
its starts and the longest distance in the group
is 80 MiB for a single panel.

In the prior build, 7392 strip pairs rounded up
to 7424. Here 7392 divides by eight exactly.
There are 924 groups, 5544 independent handles,
44352 physical pages and 93012885504 bytes. This
saves 384 MiB of padding. There is no second mapping
of any handle. The full physical footprint is the
same as in my PR 1317. That build created one
handle per page and took over nine seconds to set
up. Reducing the number of handles by a factor
of eight from PR 1317 should limit setup work.

For a strip number s the group number is s / 16
and the slot within that handle is s modulo 16
in MiB. For plane j of one panel the relative byte
address before choosing the 4 KiB location is

~~~
((s / 16) * 6 + j) * 16777216 + (s % 16) * 1048576
~~~

The high fields do not overlap the 4 KiB selection
or the row and panel bits. Three consecutive plane
numbers still make a square transfer and six make a
narrow transfer, each using its tensor map with the
new pitch. The per-visit line remains in 128-byte
units. The distances do not change the multicast
masks, byte counts, advance order, memory fences
or any product, bias or pack operation.

## Checks on the mapping

The independent model used both possible local
phases. It checked the full 22708224 plane positions
and 5813305344 factored vector stores. The largest
end address was exactly the allocation size. A
second walk compared 42390464 writes, closing
inputs and projections apiece and 1356494848 panel
reads over complete and partial batches.

The check of the actual regular precomputation
compared it with the original line and independent
addresses for every plane. It included lengths
15, 16 and 17 around the new group edge. This
covered 3192 walks, 9954000 visits, 159264000
requests and 637056000 individual planes.
All three tests ran with address and undefined
behavior sanitizers. They detected nine changes to
the plane model, ten to the end-to-end walk and
thirteen to the saved-line calculation.

The allocation mock covered 66782 scenarios. The
128 original sets of page preferences all reached
the remapped path with these smaller groups. The
first test expected at least one of the patterns
to miss the agreement cutoff. That assumption
was false for the eight-page handles. I added two
cases that invert one in eight observations on
the second pass. Both reached the fallback, as
expected. I also checked the exact ninety percent
boundary, the allocation time limit, memory
headroom, partial maps, failed permission changes,
unmapping and release of individual handles.
All 66654 expected failure cases unwound cleanly.

## Scheduling and compiled code

I compared the regenerated model sources for the
opening credits, dispatch, coverage, ring, bias and
ordering against PR 1395. All six and the schedule
header were identical. The full model at 14784
opening steps had 756112896 events in the opening
and 731691264 events in the closing. All 22 positive
cases had complete credits and no cycles. The
28 negative ordering tests were detected.

59 of 65 CUDA 13.4.92 device bodies and 58 of 64
CUDA 12.8.93 bodies matched PR 1395 byte for byte.
On CUDA 13 the square opening and closing remained
at 4688 and 3808 instruction slots using 164 and
168 registers. There are 1190 plain matrix
instructions and no spills or frame. The release
and ring checks detected six and sixteen native
faults. The 80 bytes of CUDA 12 frame remain in
the square opening. I matched the staged CUDA 12
build to the local one on all 64 device bodies.

## Official result

[Run 51255719399](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399)
for submission 8078a530-8ac9-41da-959e-f28f602d8e19 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17630072218 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightpages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightpages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 8078a530-8ac9-41da-959e-f28f602d8e19 --timeout 180m --json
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
| 563668c5 | 1306.970 | 78.2382 | 0.2791 | 1410.81 | 366.70 | 66 | 1.98318 |
| 74263dfa | 1305.448 | 78.1472 | 0.3068 | 1411.01 | 367.15 | 66 | 1.98340 |
| 10ca0b74 | 1306.567 | 78.2141 | 0.2045 | 1413.45 | 366.60 | 66 | 1.98460 |
| 217247a2 | 1304.836 | 78.1105 | 0.4679 | 1405.95 | 367.52 | 66 | 1.98364 |
| 9382f6b4 | 1298.502 | 77.7313 | 0.5560 | 1405.54 | 368.71 | 66 | 1.98402 |
| 9a8c3e5b | 1306.394 | 78.2038 | 0.3946 | 1411.82 | 367.28 | 66 | 1.98464 |
| 4f9d842a | 1308.885 | 78.3529 | 0.8591 | 1412.84 | 366.32 | 65 | 1.98509 |
| f09f0bda | 1307.076 | 78.2446 | 1.0131 | 1410.41 | 366.21 | 64 | 1.98388 |
| d7467a27 | 1292.529 | 77.3738 | 0.6018 | 1419.32 | 367.83 | 65 | 1.98375 |
| 149fcc85 | 1307.059 | 78.2436 | 0.2170 | 1413.65 | 366.51 | 66 | 1.98512 |
| 8078a530 | 1307.873 | 78.2923 | 0.6322 | 1412.23 | 365.49 | 65 | 1.98491 |

The warm-ups took 6.851122448 and 6.880873346 seconds.
The five measured calls of 4,194,304 units took
6.891452197, 6.909623402, 6.928077127, 6.935070622, 6.9272618 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1314.669, 1311.211,
1307.719, 1306.400 and 1307.873 TOPS.
Yukon reported no failed audits in 7182.
The median was 1.505 above PR 1177,
0.814 above PR 1395 and 5.027 below the
next promotion threshold.

Only one measured rate cleared the threshold.
The first two averaged 1312.940 and started
at 43 and 46 C. The last three averaged
1307.330, down 0.627 on PR 1395. The spread
increased to 0.6322 percent from 0.2170.
Measured setup took 1.647 to 1.670 seconds.
That compares to 0.713 to 0.809 with 128 MiB
handles. The two allocations are too close
to infer a sustained gain from the smaller
handles. I am retaining the longer pitch for
work on overlap in the first two layers.
