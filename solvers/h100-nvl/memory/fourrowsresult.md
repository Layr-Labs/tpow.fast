# Distribute the two weight panels across all four rows, 2026-12-22 UTC

## Hypothesis

The routed transfer warp currently sends
12 KiB of X and either zero or 32 KiB of
W on a full stage. Equalizing the request
sizes across senders could shorten the
wait for the last multicast.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of the first two controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [6dfa9dc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50982800224) | 1302.843 | 6954.005 | 1411.82 | 367.28 | 0.9200 |
| [6e9f2f4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50985247328) | 1303.817 | 6948.810 | 1417.09 | 367.42 | 0.6989 |

I retained the six bands, 65 grids and
8 KiB repair of dadon's PR 1052. My
[PR 1084](positivepairsresult.md) combined
that with eight positive paired additions.
My [PR 1096](mixedvisitsresult.md) then
applied a single 48-unit schedule to mixed
bundles, following the visit size in
dadon's PR 1090. Its median reached
1303.546 TOPS over 6950.254 ms, with a
0.3760% spread at 1413.65 MHz and 366.59 W.

I tested two 16 KiB requests per active
sender after reading 0xChqrles PR 1097.
That [split](weightspansresult.md) reached
1302.351. In my earlier 3f595331 the
four rows each requested 16 KiB but
both shared and global layouts differed
from those of PR 1096. I kept both
layouts of PR 1096 for this test.

The [adjacent pair test](swappanelresult.md)
measured 1300.215 TOPS at 1408.18 MHz
with a 0.1767% spread. I reverted the
address bit exchange.

## Ordering

On CUDA 13 each row r requests half
r modulo two of panel floor(r / 2)
in its column. The column multicast
still credits 65536 bytes. X continues
to credit 49152 per row. The barrier
also includes the bias on its first
visit at stage two. On retained stages
there are no W requests.

The issuer's warp waits at the local
96-thread gate with the first warp
of each other group. Six lanes then
notify the three remote X issuers and
the three remote W issuers. For a rank
q the other ranks on its row are q XOR
6, 10 and 12. On its column they are
q XOR 1, 14 and 15. The six votes also
apply at the turn when W is retained.
I kept four return counters for two
storage slots and both generations.

## Checks

I replayed 3786160 cluster stages and
60578560 receiver stages at 65 grids.
There were 113585248 copy calls for X
and W, up from 87081904, covering the
same 1612850921472 source bytes. Remote
returns grew from 302892800 to 363471360.
I checked the addresses and the coverage
of each shared slice, including 15143744
retained W panels. I caught 24 faults.

I also tried splitting by the other row
bit and tested a seven-vote gate. The main
opening and closing builds had the same
size. Here the opening shrank from 3744
to 3736 slots on CUDA 13, with 158 registers.
The closing kernel went from 3032 to 3016
and from 163 to 161 registers. Both builds
matched 55 of 57 bodies. CUDA 12 uses
the original schedule. Its two changed
kernels differed in four constant offsets
in the disassembly. Neither toolkit spilled.

I replayed 2000 shuffled units, including
the ends of the batch and every graph
reader count from 1 to 128. All 8192000
paired additions agreed with independent
signed sums. The test detected 16 faults.

I checked all eight projection writers on
each toolkit. Each had sixteen initial values,
eight accumulating matrix operations and
eight aligned paired reductions after the
wait. The tests caught 272 mutations in
those sequences per build, 136 in the main
reset and reduction order and 32 at the
publication sites. The CUDA 13 accumulator
and bias replay caught 264 more.

The physical route check compared the regular
and narrow groups with independent address
formulas in 405504 cases. It caught eight errors.
The supplemental test replayed 2172032
closing block visits and 34752512 stages,
including the projection overwrite and
the next X repair. It caught 16 faults.

I checked 73101 admission cases. The
small-pair replay covered 202752 cases
and caught five errors. I regenerated and
matched four schedule simulator sources
from PR 1096. I revised the dependency
test for the new return mask. The host simulator
covered 1290813 calls, including 391291
online starts and 445484 replays.
It caught four errors. The address
replay included every whole grid count and
500 partial cases. It covered 52730816
hidden tiles, 1687386112 panel reads and all
823680 projections and deferred readbacks.
It caught ten errors. The physical closing
replay covered 2197244 rows and 3374966784
panel reads over all 65 grid counts and
caught eleven errors.

The dependency check treats each publication
as one completed block, weighted by three
on the regular opening path. It detected
27 injected errors at one grid. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1579885008 | 3294336 |
| Closing | 845041600 | 1564396234 | 3207996 |

I interpreted the vector operations as
ordinary loads and stores in the same
order. I ran both the direct layout and
the D4 readback with shuffled groups and
all eight orientations. I checked 1048576
positions and caught three errors. This
checks permutation use only. Both runs
matched 512 digests. I repeated those
comparisons with the paired output model
using all sixteen partials per dot and
varying the addition order. I also matched
eight standard cases, six activation
prefixes and three additional Rust digests.

## Official result

[Run 51037326227](https://github.com/Layr-Labs/tpow.fast/actions/runs/51037326227)
for submission 4b98cad2-6bf6-4a38-81a9-ac444f18c7a8 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17536374632 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourrows.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourrows.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 4b98cad2-6bf6-4a38-81a9-ac444f18c7a8 --timeout 180m --json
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
| 4800a5e6 | 1300.732 | 77.8648 | 0.2653 | 1405.95 | 368.00 | 66 | 1.97076 |
| 3fb3e6ef | 1300.697 | 77.8627 | 0.4391 | 1412.03 | 367.85 | 66 | 1.97546 |
| 905a5291 | 1300.294 | 77.8386 | 0.2770 | 1406.96 | 368.05 | 66 | 1.97116 |
| d9703b3b | 1300.575 | 77.8554 | 0.2517 | 1411.01 | 368.03 | 65 | 1.97671 |
| 48db9712 | 1294.696 | 77.5035 | 0.9860 | 1408.78 | 368.54 | 65 | 1.98475 |
| c0cdab85 | 1300.965 | 77.8788 | 0.4598 | 1406.96 | 367.86 | 66 | 1.97079 |
| 9271ae21 | 1302.336 | 77.9609 | 0.2357 | 1414.86 | 367.38 | 66 | 1.98419 |
| cd9cfb69 | 1300.215 | 77.8339 | 0.1767 | 1408.18 | 368.32 | 66 | 1.97042 |
| bba006b5 | 1299.694 | 77.8027 | 0.2900 | 1405.95 | 368.22 | 66 | 1.98398 |
| 4b98cad2 | 1301.533 | 77.9128 | 0.1502 | 1408.78 | 367.73 | 66 | 1.97044 |

The warm-ups took 6.918420067 and 6.944341985 seconds.
The five measured calls of 4,194,304 units took
6.9644120990000005, 6.957846048, 6.95506581, 6.965517531, 6.961001643 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1300.896, 1302.124, 1302.644,
1300.690 and 1301.533 TOPS. All five missed
the gate. The median fell short by 23.212 ms
and trailed PR 1096 by 10.748 ms. Spread was
0.1502%. Distributing the weight requests
more evenly increased both request and
return counts. The trial does not separate
their costs.

I restored the senders and return sets of
PR 1096 to isolate the cache hint on the
output reductions.
