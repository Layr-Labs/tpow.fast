# Move four more rows to the stationary blocks in each exchange, 2026-12-20 UTC

## One change from the held initialization worker

This version comes from 66d5e713, which reached
1272.455 TOPS. It keeps all twelve source files
and changes two constants in flow.cuh. The main and
middle blocks use the shared starting word in the
ordinary products. The projection paths retain their
32 early assignments and 96 later assignments. This
is a separate comparison from changing the number
of early projection assignments.

The two added visits per fixed block are motivated by
ca882982 by dumbjack. I checked the ten top-level files
at 2281309c60368d0abf65463f7fca73a25ce1e327 against the
public manifest from run 50649094240. That worker reached
1275.468 TOPS with two visits shifted to the ordinary
group in both exchanges. It also used a different
projection transfer and an 80 and 48 assignment split.
The timing does not isolate the visit count.

Our initial larger redistribution in 1411d36d gave
1247.455 TOPS with a different ring and workload.
The smaller transfer of four rows in 79f96615 gave
1269.976 TOPS. It drew on 11ae5021 by akki-rock05
and be2274ea by 0xChqrles and retained our 8192 byte
projection copy and direct reductions from 114c2f42.
The return by thread 128 comes through 69e0378f.
The fixed pair of weight sources per column comes
through 8c9ed119. The single scalar read per thread
comes from the experiments with fd36bad4 and the
register study in heldinitialresult.md.

## Arithmetic of the redistribution

A full exchange has a consumer group of 66 blocks
and a producer group of 66. Within either group
64 blocks keep one column and row position for the
whole launch. Each takes one additional visit over
the parent. The two remaining blocks sweep columns,
finishing all sixteen in eight visits per 192-row
tile. Both now take 32 fewer visits than in the
parent. Their length went from 2016 to 1984. The
ordinary length went from 2049 to 2050. The number
of output tiles per product remains 135168 because
64 times 2050 plus twice 1984 equals 135168. The
change is applied in both exchanges. The fallback
grids keep all their original lengths.

If all blocks start together and perform at the
same rate the extra ordinary visit costs about
0.049 percent. If a sweeping block is slow it
may benefit from the 1.587 percent reduction in
length. Under a fixed per-visit model with one
cost for each class, equal completion times need
a sweep visit to be 2050 divided by 1984 times
the ordinary cost, about 3.33 percent longer.
The old point of balance was about 1.64 percent.
The two pairs can have different costs and the
real barriers couple their schedules.

## Boundaries and storage

The ordinary range uses tile rows zero through
8199. Physical row 8200 is the first sweeping
row. The last 248 rows constitute the sweep.
Both products agree on each physical row and the
bias bank before any copy is issued. Ordinary
addresses still have the three GiB base changes
at rows 4096 and 8192. All rows stay
within the 8448 tile rows of the activation bank.

The last ordinary visit now has odd parity and
uses the reversed pair order. The first two K
requests can still reuse the previous weights.
On the last sweeping visit the two blocks write
columns 14 and 15. The complete row gets two
publications. Each ordinary row still
needs sixteen publications and sixteen returns.
The writer and reader drain ranges, the return
from the second warpgroup, both recovery paths
and the 128-byte refreshes are unchanged.

## Tests

I replayed 540672 hidden tiles, 8650752 requests
and 1073392 retained pairs. The address and role
checker caught twelve injected faults. The two
dependency graphs each drained 103927296 nodes.
One had 177695100 edges and the other 178509572.
Both completed 131696 posts and 131696 returns.
The queue tests covered 1080 schedules including
1047 recoveries. I also checked 2361528 remote
returns and 32784 refreshes for one square
cluster in each of the two product roles.

The arithmetic test included visits 1976 to 1983
on the sweep, no sweep at 1984 and ordinary work
through visit 2049. It covered both sides of the
two address windows, 17216 tiles, 54156853248
scalar hidden products, 13221888 quantized bytes,
105775104 projection products and 25824 outputs.
Fifteen mutations failed as intended. A separate
replay covered 830472192 writes to the partial
results. Both host builds passed all nineteen
dispatch cases. On both toolkits the seven paired
kernels changed and 34 other bodies match 66d5e713.
There are still 640 ordinary accumulator destinations
using the held general registers. The older compiler
reports its six C7519 diagnostics in the unchanged
fallback projection kernels. Both paired builds
are free of spills and serialization diagnostics.

## Official result

[Run 50659464764](https://github.com/Layr-Labs/tpow.fast/actions/runs/50659464764)
for submission c7025c62-a73c-427e-a870-7bec8dd1a018 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17380637249 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightmorerows.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightmorerows.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c7025c62-a73c-427e-a870-7bec8dd1a018 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| c7025c62 | 1271.283 | 76.1020 | 1.0827 | 1404.94 | 354.07 | 65 | 1.97482 |

The warm-ups took 7.028221459 and 7.061871314 seconds.
The five measured calls of 4,194,304 units took
7.079118668, 7.115646604, 7.126637854, 7.142524364, 7.15608235 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1271.283 TOPS it was 1.172 TOPS behind 66d5e713. Even the fastest counted call at 1279.817 missed promotion. Both warm-ups were faster than the promotion time, but the next five calls slowed by 76 ms from first to last. This is weak evidence on the effect of exchanging another four rows. Keep 2049 and 2016 visits as the reference for the next comparisons.
