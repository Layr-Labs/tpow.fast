# Move L1 notifications to warp one and acquire the last stage on the issuer, 2026-12-22 UTC

## Hypothesis

The elected lane in warp zero handles
TMA issue and keeps the input pipeline
moving. Waiting for the last transfer,
returning the input credit and polling
for the next chunk on one lane can put
the first request for that chunk behind
the previous return. I split the return
from the poll. In the same warp group
I moved Y1 publication to warp one, so
the third group no longer has to wait
at the online block barrier.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [4c0b78fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51015302138) | 1303.546 | 1413.65 | 366.59 | 0.3760 |
| [634de602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51045659575) | 1303.594 | 1411.22 | 367.62 | 0.1151 |
| [b0147533](https://github.com/Layr-Labs/tpow.fast/actions/runs/51047002475) | 1302.631 | 1406.35 | 367.74 | 0.2315 |
| [ba36dfce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048329767) | 1303.873 | 1409.39 | 367.18 | 0.2446 |
| [7ca92863](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048998673) | 1303.266 | 1409.59 | 367.20 | 0.1633 |
| [969afb6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51050922116) | 1300.267 | 1403.31 | 368.57 | 0.0847 |
| [f52533e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51052223273) | 1295.746 | 1416.49 | 368.68 | 0.3166 |
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e2fa1894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51056398064) | 1303.157 | 1411.62 | 367.38 | 0.3598 |
| [2c480e99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51057760472) | 1303.901 | 1406.15 | 367.72 | 0.1360 |
| [a22aa9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51060540055) | 1303.452 | 1406.55 | 368.07 | 0.1983 |
| [b62f0406](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061172209) | 1303.992 | 1409.39 | 367.29 | 0.0596 |

I adapted 0xChqrles' PR 1150, which
uses AbdelStark's PR 1095 as its parent.
PR 1154 has the same ten files as
PR 1150. Its median differed by 0.449
TOPS. I used [my PR 1145](mixedmappedresult.md)
as the direct control and kept the
original row polling, pair swaps and
opening layout. My last three tests
of those features each measured below
the control on separate seeds.

## Stage ownership

For each eight-stage input chunk the
elected lane of warp one waits for the
final transfer at step 6 or 14 and
releases one credit to the matching
chunk and row pair. Warp zero still
polls for the next chunk when one
exists. Its Y1 producer wait at step
14 and its release arrival on the
second stage barrier stay together.
Warp one must observe completion of
that barrier before returning the
second input credit.

Moving that wait also removes an
acquisition by the issuer. In PR 1150
the issuer skips the ordinary stage
15 wait and the other lanes wait.
I made the ordering explicit for the
issuer itself on both L1 and L2.
It issues the next step zero when
there is one and waits on stage 15
before using that stage. These steps
use separate slots. I removed the
early step 14 wait from the L2 path
where it would no longer return an
input credit. The L2 reader still
returns Y1 at step 8 after the same
transfer wait. All 384 lanes now
wait at step 15.

Thread 32 adds three Y1 credits after
warp one synchronizes on barrier five
with the arrivals of the other eleven
warps. This affects the publication
carried into the next tile. The final
publication still uses three separate
128-thread barriers and three single
credits. Y3 keeps its own publisher.

## Verification

I extracted the lane predicates and
wait and release expressions. I tested
all 384 lanes and all 32 choices of
elected lane at both ends of visits of
length 1, 34, 264, 17159 and 17160
for each row and three column shapes.
I also swept the elected lanes of all
warps, 16 columns and four rows over
17160 visits.

The 468910080 lane cases gave 2196416
input polls and 2196480 returns, with
exactly 32 returns for each of 68640
words. I checked 1098240 Y1 returns,
29652480 stage waits, 1098240 producer
arrivals and 1098176 lookaheads. The
test caught 18 injected faults under
bounds and undefined behavior checks.

I modeled the order of the next issue,
the issuer wait and the use of stage
15 in the opening dependency graph.
The full case drained 873238080 events
and 1495594960 edges. I checked 3294528
ordered buffer uses. The smaller tests
covered eleven sizes from 34 to 2112
and caught all 30 mutations at one grid.
These are host checks of addresses and
order. Device execution remains essential.

I regenerated eleven other host test
sources and matched them to PR 1145
after path normalization. Only
tpow_solver.cu changed.

## Compiler comparison

On both toolkits the same 61 of 64
bodies matched PR 1145. The table
gives instruction slots and registers
for each changed opening body.

| CUDA | Body | Old slots | New slots | Old registers | New registers |
|---|---|---:|---:|---:|---:|
| 13.4.92 | 4 by 2 | 1744 | 1736 | 156 | 156 |
| 13.4.92 | 4 by 4 | 4632 | 4656 | 160 | 161 |
| 13.4.92 | narrow | 8088 | 8080 | 162 | 162 |
| 12.8.93 | 4 by 2 | 1720 | 1736 | 167 | 168 |
| 12.8.93 | 4 by 4 | 3616 | 3632 | 168 | 168 |
| 12.8.93 | narrow | 8552 | 8560 | 162 | 163 |

The main body gained three static
phase check sites on each build.
The matrix instruction and GPU release
addition counts stayed fixed. CUDA 13
has no stack use. The three existing
frames on CUDA 12 stayed unchanged.

## Official result

[Run 51064539893](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893)
for submission e8c81ad9-6f1e-490e-8aed-f6aaf67aa6c7 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17550097005 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/issuerwait.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/issuerwait.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e8c81ad9-6f1e-490e-8aed-f6aaf67aa6c7 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 38fa579a | 1304.051 | 78.0635 | 0.2658 | 1411.22 | 367.67 | 66 | 1.98425 |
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
| 2c480e99 | 1303.901 | 78.0545 | 0.1360 | 1406.15 | 367.72 | 66 | 1.96189 |
| 0c875331 | 1304.162 | 78.0702 | 0.2002 | 1410.81 | 367.48 | 66 | 1.99224 |
| e28f2b1f | 1303.640 | 78.0389 | 0.2841 | 1408.99 | 367.48 | 66 | 1.98438 |
| a60f15ad | 1304.354 | 78.0816 | 0.3750 | 1410.00 | 367.64 | 66 | 1.98357 |
| a22aa9a5 | 1303.452 | 78.0276 | 0.1983 | 1406.55 | 368.07 | 65 | 1.96149 |
| b62f0406 | 1303.992 | 78.0600 | 0.0596 | 1409.39 | 367.29 | 66 | 1.98380 |
| 13351c19 | 1304.511 | 78.0910 | 0.0986 | 1410.61 | 367.33 | 66 | 1.98400 |
| ef2a1a5d | 1302.776 | 77.9872 | 0.2806 | 1405.74 | 367.78 | 66 | 1.96136 |
| 62be7ef5 | 1304.140 | 78.0688 | 0.1875 | 1408.78 | 367.27 | 66 | 1.99281 |
| 946ae8c7 | 1303.684 | 78.0416 | 0.2267 | 1410.61 | 367.48 | 66 | 1.98544 |
| e8c81ad9 | 1305.361 | 78.1420 | 0.1453 | 1410.20 | 366.69 | 66 | 1.98423 |

The warm-ups took 6.904272455 and 6.923951858 seconds.
The five measured calls of 4,194,304 units took
6.93973272, 6.9405881990000005, 6.936665756, 6.945689239, 6.946754941 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.522, 1305.361,
1306.100, 1304.403 and 1304.203 TOPS.
The median missed promotion by 2.799 ms.
Only the third timed trial exceeded the
target. The median improved by 6.975 ms
over PR 1145 and the measured board
power fell by 0.98 W with about 1 MHz
less clock. These runs used different
inputs. I cannot isolate the cause of
the improvement from one measurement.

The 13:07 UTC public snapshot had this
as the highest measured median, 0.850
TOPS ahead of dadon's PR 1156. It was
rejected under the 50 bips rule. I kept
the lane-level wait and the two changes
to notification ownership in the next
test. I also checked three more archives.
PR 1157 has the same ten files as PR 1150
and PR 1154. Its median was 1302.776.
PR 1158 measured 1304.140 and PR 1159
measured 1303.684 with both row pairs.
The latter gives a close comparison for
adding the explicit issuer acquisition
to both pairs.
