# Use two weight views with paired outputs and mixed visits, 2026-12-22 UTC

## Hypothesis

I tested the independently ordered weight
views on the mixed visit schedule. More
uniform memory service could help when the
regular and supplemental groups change
rows at different times. Saving 40 cycles
per visit at 1.3 GHz would recover around
2.6 ms per trial. Packing and addressing
also take time.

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

My [PR 1093](secondmapresult.md) measured
1303.019 TOPS with two weight maps, scalar
outputs and a different partial schedule.
It adapted the five-dimensional arrangement
of AbdelStark's [PR 1087](https://github.com/Layr-Labs/tpow.fast/pull/1087).
I kept the setup comparisons and layout of
PR 1093, including the CUDA 12 fallback.
I kept the CPU implementation and original
reduction policy of PR 1096.

## Addressing

I kept the first 32 MiB of the original
weight scratch for the PR 1091 opening
view. After the ordinary repack I put a
second view in the next 32 MiB. L4 takes
the first role on this map because its
primary clusters run where L1 ran. L3
takes the second role. Each view is
rebuilt on every seed. I kept all four
ordinary layer buffers intact.

Each map uses byte strides of 128, 16384,
65536 and 262144. One box has dimensions
128 by 32 by 2 by 2 by 2. The eight 4 KiB
pieces select bits 14, 16 and 18. The strip
selects bits 12, 13, 15 and 17. Bit 19
picks one weight in the pair. Bits 20 to
24 select the panel. The two maps use
independent choices from setup comparisons
of both orders on dummy weights.

The four-row blocks use a fixed strip and
select one of two 32 KiB panels. The
two-rank paths issue both boxes locally.
A supplemental pair changes strips on each
visit and therefore derives the selector
from the current strip. The return masks,
activation copies, retained weights, bias
refreshes and 8 KiB repair are unchanged.

## Checks

I replayed 65536 masks and 28672 setup
requests per map. I tested 132098 ordered
timing comparisons including ties. Across
six patterns on each map I verified all
402653184 bytes for uniqueness, bounds and
agreement with the source. I checked the
fixed and variable strip paths and detected
16 injected errors.

I matched the generated map test from
PR 1093. Against PR 1096, CUDA 13.4.92
matched 51 of 57 bodies. The main opening
grew from 3744 slots to 3936 at 159
registers. The main closing went from
3032 to 3152 and from 163 to 164 registers.
CUDA 12.8.93 kept the closing transfers
and matched 54 of 57 bodies. Each toolkit
added two setup kernels. I found no stack
or spills in either build.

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
matched the five schedule simulator sources
from PR 1096, including the dependency test. The host simulator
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
| Opening | 873238080 | 1493398608 | 3294336 |
| Closing | 845041600 | 1480505434 | 3207996 |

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

[Run 51041586705](https://github.com/Layr-Labs/tpow.fast/actions/runs/51041586705)
for submission c73172cb-e3da-4f00-9b40-80d4e860f5fe completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17539309229 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedviews.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedviews.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c73172cb-e3da-4f00-9b40-80d4e860f5fe --timeout 180m --json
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
| c0cdab85 | 1300.965 | 77.8788 | 0.4598 | 1406.96 | 367.86 | 66 | 1.97079 |
| 9271ae21 | 1302.336 | 77.9609 | 0.2357 | 1414.86 | 367.38 | 66 | 1.98419 |
| cd9cfb69 | 1300.215 | 77.8339 | 0.1767 | 1408.18 | 368.32 | 66 | 1.97042 |
| bba006b5 | 1299.694 | 77.8027 | 0.2900 | 1405.95 | 368.22 | 66 | 1.98398 |
| 4b98cad2 | 1301.533 | 77.9128 | 0.1502 | 1408.78 | 367.73 | 66 | 1.97044 |
| 2d94c208 | 1300.271 | 77.8372 | 0.5277 | 1400.88 | 368.20 | 66 | 1.96916 |
| cfebab6d | 1302.066 | 77.9447 | 0.4487 | 1411.42 | 367.56 | 66 | 1.98364 |
| e108bd89 | 1300.016 | 77.8220 | 0.4580 | 1410.61 | 368.17 | 66 | 1.97117 |
| 3422fa00 | 1296.178 | 77.5922 | 0.0979 | 1415.07 | 368.78 | 66 | 1.96936 |
| b4b6e8ce | 1302.929 | 77.9963 | 0.2038 | 1407.57 | 367.82 | 66 | 1.98361 |
| c73172cb | 1299.094 | 77.7668 | 0.2391 | 1408.99 | 368.06 | 66 | 1.97071 |

The warm-ups took 6.928099179 and 6.9450952820000005 seconds.
The five measured calls of 4,194,304 units took
6.979680789, 6.963017679, 6.967047506, 6.974074033, 6.97570829 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1298.050, 1301.157, 1300.404,
1299.094 and 1298.789 TOPS. All five missed
the gate. The median fell short by 36.284 ms,
trailed PR 1096 by 23.820 ms and trailed
PR 1093 by 21.007 ms. The two measured
controls each beat even the fastest trial
of this combination.

I checked the ten top-level files and
archived results of [PR 1124](https://github.com/Layr-Labs/tpow.fast/pull/1124)
and [PR 1125](https://github.com/Layr-Labs/tpow.fast/pull/1125).
The two related runs used the front map
of PR 1095. They reached 1296.178 and
1302.929 TOPS respectively. The other
differences include the projection and
setup paths. Their times cannot isolate
the cost of weight placement.

I restored the original one-dimensional
weight transfers from PR 1096 to test the
order of the projection register resets.
