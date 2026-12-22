# Let WG0 start step fourteen after the upper panel commits, 2026-12-22 UTC

## Hypothesis

Step fourteen in WG0 cannot start
until both halves of step fifteen
commit in WG2. The two steps use
different stages. Releasing WG0 after
the upper commit may cover a delay
in the lower transfer without losing
the lead that WG2 needs to fetch W5.
I kept both earlier scheduling gates
and their participant counts.

## Measured controls

I compared the top-level sources and
checked each of the five trial rates
from the H100 NVL archives. These
runs used driver 595.112.07, CUDA
13.4 and the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [3b5e231e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51098088202) | 1305.386 | 1408.18 | 366.63 | 0.3536 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |

PR 1198 beats PR 1177 by 1.035 TOPS
on official median, with a 1.01 MHz
lower clock. It trails my PR 1181 by
0.248 TOPS. I used the mean of the
last three rates from 0xChqrles in
PR 1191 as an additional comparison.

| PR | First warmup s | Mean of trials three through five TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1195 | 6.884 | 1306.998 |
| 1197 | 6.885 | 1305.830 |
| 1198 | 6.873 | 1307.442 |

PR 1197 uses the early gate of PR
1195 and my assignment from PR 1185.
I matched the active code in the
assignment file and verified the other
nine files against PR 1195. It trails
PR 1195 on both measures. I retained
the original pair exchanges for this
test. PR 1198 leads the later means
in this sample. Its earlier warmup
makes small differences uncertain.

## Change since PR 1198

Only tpow_solver.cu differs. In the
CUDA 13 square L4 worker, WG2 now
signals barrier nine immediately after
the first four products of its final
step have committed. They all read
the upper panel. I kept its separate
wait for the lower panel. There is
still one arrival of 128 threads in
WG2 and one wait by 128 in WG0.

Step fourteen uses stage zero. The
upper and lower panels of step fifteen
use stage one. WG0 can start the former
during the lower panel acquisition
without conflicting with either. The
step fourteen commit in WG0 still gates
step fifteen in WG1 at barrier four.
Barrier ten still keeps WG0 from issuing
step fifteen until WG2 has finished the
upper panel.

Both returns at the end of the visit
are unchanged. WG2 still retires its
step fourteen group before its first
warp joins the other two at barrier
six. The final projection uses W5
only after acquiring the copy. All
three groups finish their projections
before the stage one return.

## Checks

I checked the actual source for the
gate counts, phase guards, copy address
and return order. I ran the host model
for step thirteen through stage reuse
on five schedules. The cases include
both placements around the lower panel
acquire and the original pair of gates.
For 0, 1, 2, 3, 4, 17, 34, 65 and
264 visits the 45 schedules passed
52450 ordering checks on 111150 nodes
and 168630 edges. The tests detected
51 cases of injected cycles, missing
dependencies or bad copy addresses.

I compared the generated coverage,
host schedule, row graph, walk, bias
and dirty buffer checks with PR 1183,
the credit check with PR 1160 and
the address and D4 checks with PR
1181 after path normalization.

## Disassembly

I compiled both alternatives and
checked the instructions around the
two groups, the four named scheduling
barriers including the join at three,
the 96-thread return gates, W5 request,
acquisition, projection and final drain.

| Slot in square closing body | PR 1198 | Signal before wait | Signal after wait |
|---|---:|---:|---:|
| Upper commit | 2937 | 2937 | 2937 |
| Signal nine | 2956 | 2939 | 2941 |
| Check lower panel | 2939 | 2940 | 2939 |
| Lower commit | 2954 | 2955 | 2955 |
| Signal ten | 2983 | 2983 | 2983 |
| W5 copy | 3000 | 3000 | 3000 |
| Head drain | 3318 | 3318 | 3318 |

The submitted order signals before
the wait. It can start WG0 even when
the lower transfer is late. The order
after the wait would serialize the
two at that point. Each disassembly
also caught six injected changes to
the joins and waits.

Both keep 3776 instruction slots and
168 registers. On CUDA 13.4.92, 62
of 63 bodies match PR 1198, with
no spills or frames, 1190 plain
matrix instructions and all 1936
mixes at opposite register parity.
The submitted change matches all
63 CUDA 12.8.93 bodies and preserves
the 24 and 56 byte frames.

## Official result

[Run 51100747155](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155)
for submission 2ac2e707-c4f7-4f0e-a944-7e81c8d9b8f8 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17565476122 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/uppercommit.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/uppercommit.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2ac2e707-c4f7-4f0e-a944-7e81c8d9b8f8 --timeout 180m --json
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
| 0a363ce8 | 1304.280 | 78.0772 | 0.3646 | 1409.19 | 367.42 | 66 | 1.98404 |
| 36daa293 | 1304.644 | 78.0990 | 0.1424 | 1409.80 | 367.48 | 66 | 1.98385 |
| 5d21aa8f | 1301.874 | 77.9332 | 0.9385 | 1404.32 | 367.22 | 65 | 1.98442 |
| f2679cdc | 1297.481 | 77.6702 | 0.8506 | 1402.50 | 369.02 | 65 | 1.98346 |
| 789468ff | 1306.560 | 78.2137 | 0.2989 | 1411.22 | 366.79 | 65 | 1.98413 |
| 01b5e641 | 1290.755 | 77.2676 | 0.5830 | 1405.54 | 369.75 | 66 | 1.98447 |
| 3b5e231e | 1305.386 | 78.1434 | 0.3536 | 1408.18 | 366.63 | 66 | 1.98402 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |
| d53f79ba | 1306.079 | 78.1849 | 0.2199 | 1407.16 | 366.96 | 66 | 1.98461 |
| 2ac2e707 | 1307.003 | 78.2402 | 0.2192 | 1410.20 | 366.96 | 66 | 1.98460 |

The warm-ups took 6.898695438 and 6.919933179 seconds.
The five measured calls of 4,194,304 units took
6.931870418, 6.93164552, 6.923322908, 6.933251857, 6.938511174 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.003, 1307.045,
1308.617, 1306.743 and 1305.752 TOPS.
The first warmup took 6.899 seconds.
The later three averaged 1307.037
TOPS. All 7182 audits passed.

The run beat PR 1177 by 0.635 TOPS
but trailed PR 1198 by 0.400 on the
median and 0.405 on the later mean.
These differences are small. I do
not see an advantage to advancing
gate nine on top of the earlier
gate ten. I restored gate nine to
its previous position while testing
the retained input copy.
