# Halve the depth of each opening weight request on the three-source closing worker, 2026-12-22 UTC

## Hypothesis

A pair of shorter weight transfers
can reduce the delay from one
slow sender. The cluster still
receives exactly the same data
and the application still waits
for the whole packet. This tests
the transfer size separately from
changing the credit protocol.

## Prior evidence

I read the
[opening transfer measurements](https://github.com/Layr-Labs/tpow.fast/blob/a9fcc400691847d96b576a704717bc5dde7d4715/solvers/h100-nvl/memory/swarm_2026-12-22/round5_port_split.md)
published by 0xChqrles in PR 1150.
On c526d140 the author measured
about +0.35 TOPS in two private
eight-pair comparisons on H100 NVL.
Fifteen of the sixteen differences
favored the split. Including the
later layers lost most of the gain.
The change is small and the code
has changed since those tests.

These are independent official
measurements on the 400 W H100 NVL,
using CUDA 13.4.92 and driver
595.112.07. I recomputed each
rate from the recorded times.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [97d416ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51182284278) | 1303.117 | 1399.26 | 368.06 | 0.5279 |
| [e5db5074](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187148790) | 1306.107 | 1407.57 | 367.35 | 0.2127 |
| [d84b500c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187835866) | 1305.001 | 1405.74 | 367.08 | 0.3237 |
| [6ec48b6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51188506885) | 1305.589 | 1407.57 | 367.19 | 0.2364 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |

The same ten sources appeared
in PRs 1195, 1291 and 1298. The
variation across those runs is
larger than the effect of this
one change in the earlier tests.

My PR 1299 used a second map for
half panels within a reordering
of the opening layers. It reached
1305.001 TOPS and I reverted the
reordering. Here I test a single
map for the two halves on my PR
1209. It has the three sources
on the early weight transfer of
layer four and the release from
PR 1198. Their last three trials
averaged 1307.292 and 1307.442.
My earlier PR 1181 averaged
1305.835 despite the higher
five-trial median.

## Implementation

I changed only the live first and
second layer weight requests on
CUDA 13. The existing map has
five dimensions. Its fifth depth
changes from two to one. The
starting coordinate of the first
piece is still four times the
panel plus bit one from the high
bit of the column index. This
number is even. The second piece
uses the next coordinate. The
largest base is 126 and the last
piece is inside the extent of 128.

The fifth global stride is 256 KiB.
Each piece gathers four 4 KiB
regions into a 16 KiB interval
in shared memory. The slowest
dimension is still outermost in
the packed destination. Two
contiguous intervals cover the
same 32 KiB at the same address
as before. Each uses the existing
destination mask, barrier word
and cache hint. Side blocks still
receive both panels privately.
The closing weights stay linear.

## Checks

I compared the request and writer
expressions after extracting them
from the actual worker. I covered
all panels, column groups and
roles, both values of every phase
bit and all 256 vectors in each
4 KiB block. The computed addresses
matched in both toolkit paths.
The combined checks including
the other map expressions covered
10485760 weight vectors and
17308160 activation half panels
per path. I used 17160 visits
in the opening and 16645 for the
regular closing. The tests caught
15 injected errors on CUDA 12
and 17 on CUDA 13. The two
extra faults affect the second
transfer only.

The coverage, walk, host, dirty
buffer, credit, graph, bias and
channel tests match earlier
controls after path normalization.
I also verified the three-source
return graph with 45056 events,
64 early votes and 80 later votes
per cluster. All five deliberate
graph errors were detected.

## Compiled code

I compared the native functions
with PR 1209. On CUDA 13.4.92
only the three live opening bodies
change. The number of five-dimensional
transfer sites doubles in each.
The register counts and counts of
barrier instructions stay the same.

| Shape | Registers | Slots | Old sites | New sites |
|---|---:|---:|---:|---:|
| Square | 164 | 4824 | 22 | 44 |
| Middle | 159 | 1824 | 7 | 14 |
| Side | 162 | 8248 | 14 | 28 |

I checked the same split on PR 1198
and PR 1181. The three opening bodies
on PR 1198 match this build exactly.
The separate PR 1181 build using
saturation also keeps the counts
of weight requests and registers.
I left both as offline checks.

The selected CUDA 13 build has
1190 plain matrix sites and all
1936 inspected mixes use opposite
operand parity. There are no
spills, frames or C751 diagnostics.
On CUDA 12.8.93 a single depth-two
request remains. All 63 bodies
match the parent and keep its
existing C7519 message.

## Official result

[Run 51192492387](https://github.com/Layr-Labs/tpow.fast/actions/runs/51192492387)
for submission 03d17f05-2897-4014-bf36-04e4f3ef86ae completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17604317995 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/frontboxes.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/frontboxes.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 03d17f05-2897-4014-bf36-04e4f3ef86ae --timeout 180m --json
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
| af9ec309 | 1305.067 | 78.1243 | 0.1949 | 1406.55 | 367.12 | 66 | 1.98466 |
| 76ede133 | 1284.055 | 76.8665 | 0.2396 | 1438.86 | 354.65 | 65 | 1.98435 |
| e5db5074 | 1306.107 | 78.1866 | 0.2127 | 1407.57 | 367.35 | 66 | 1.98319 |
| d84b500c | 1305.001 | 78.1204 | 0.3237 | 1405.74 | 367.08 | 66 | 1.98390 |
| 6ec48b6b | 1305.589 | 78.1556 | 0.2364 | 1407.57 | 367.19 | 66 | 1.98453 |
| bef62efb | 1305.656 | 78.1596 | 0.2993 | 1410.81 | 366.09 | 65 | 1.98392 |
| 85c3a1bd | 1306.655 | 78.2194 | 0.3735 | 1405.54 | 367.07 | 66 | 1.98451 |
| 216f226e | 1305.094 | 78.1260 | 0.2890 | 1406.35 | 367.24 | 66 | 1.98415 |
| 50f7e057 | 1306.097 | 78.1860 | 0.2848 | 1407.77 | 366.91 | 66 | 1.98431 |
| c8b24e7f | 1306.921 | 78.2353 | 0.2355 | 1409.39 | 367.03 | 66 | 1.98364 |
| 03d17f05 | 1304.768 | 78.1065 | 0.3249 | 1407.77 | 366.79 | 66 | 1.98321 |

The warm-ups took 6.909439201 and 6.920254873 seconds.
The five measured calls of 4,194,304 units took
6.956930743, 6.936148116, 6.934360871, 6.943742951, 6.944392466 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1302.295, 1306.197,
1306.534, 1304.768 and 1304.646
TOPS. All 7182 audits passed.
The last three averaged 1305.316
TOPS against 1307.292 in PR 1209.

The smaller transfers cost 2.819
TOPS on the median. I found no evidence
that the improvement on the older
schedule transfers to PR 1209.
I restored the full opening boxes.
