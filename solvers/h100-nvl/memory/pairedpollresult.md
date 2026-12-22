# Poll the Y1 reuse word and the next input word together in the issuing warp, 2026-12-22 UTC

## Hypothesis

The elected transfer lane has two
independent global checks at step 14
of the L1 writer. It waits for the
previous Y1 row to be free and checks
when the next chunk of input becomes
available. With adjacent lanes in the
same warp a single load instruction
can check both counters. The cost is
a stronger ordering condition. I must
see the next input before completing
step 15 of the current visit.

## Evidence

I compared the top-level sources with
the public manifests. I recomputed
the medians from the five measured
trials for each H100 NVL run below.
The runs used CUDA 13.4 with driver
595.112.07 at the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [18a8ca08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51070962486) | 1303.113 | 1410.61 | 367.57 | 0.0777 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |

I used my PR 1160 source exactly as
the starting point. The paired L2 and
supplemental kernels of PR 1163 ran
1.164 TOPS below it. Moving more
notifications to warp one cost 9.102 ms
in PR 1165. PR 1173 changed only input
placement and measured 1304.351 TOPS.
I kept the dense input of PR 1160.

## Change

Only the online L1 writer changes.
The elected lane checks the next input
word. A shuffle with distance one picks
its neighbor to check the previous Y1
row. The target for the first lane is
two. The target for the second is 64
times the current zero-based visit.
The test for the first visit disables
the previous-row lane. The test for
the last visit disables the next-input
lane before forming that address.

Each active lane executes the same
GPU acquire load loop. A full-warp
synchronization follows both loads.
The issuer still executes the global
async proxy fence before using the
next input and still makes the release
arrival after reserving the transaction
count. This uses no additional named
barrier. My PR 1171 had a collision
between a named barrier and the
existing slot release.

The corrected [PR 1175](reusegateresult.md)
with a separate barrier measured
1305.174 TOPS. That result trailed
PR 1160 by 0.187 TOPS. The single-warp
path tests whether a shared load site
works better on this schedule.

Warp one keeps the same input returns
at steps 6 and 14. Warp zero still
checks for the second chunk at step 6.
After the optional issue of the next
step zero the issuer acquires the
completion of step 15 itself. The row
publisher, Y1 reader, closing path, CPU
settings and all math are unchanged.

## Dependencies

On the second chunk of visit i the
early input check is for the first
chunk of visit i plus one. That input
reuses the first chunk of visit i.
The return at step 6 must therefore
provide the credit for reuse before
the step 14 check can succeed. No
producer has to wait on the current
second chunk to write that first chunk.

I moved the graph edge from the next
input publication to step 15 ready
instead of the release of step 14.
The stage completion still precedes
that release. For each of the 64
writers I checked the exact word and
the required transfer, acquire and use
order on every visit. I checked twelve
sizes from 34 to 17160. All drained.
At full size the graph had 873238080
events and 1495594960 edges. I checked
3294528 ordered uses. All thirty
injected faults at one grid triggered
a cycle or a mismatch.

## Lane checks

I extracted the predicates, addresses
and load loop. I modeled a failed poll
one below target and a second load at
or above the target. I checked every
thread with all elected positions at
both ends of five schedule lengths.
On the full schedule I varied the
elected lane by row, visit and column
and checked its neighbor on every
step 14.

The 471106560 cases included 2196416
polls for input, 2196480 input returns,
1098240 Y1 returns, 1098240 arrivals
and 1098176 lookaheads. The 68640
words each had 32 returns. I detected
26 mutations under bounds and undefined
behavior checks. I also matched eleven
other generated tests against PR 1145.
These checks cannot establish runtime
on an H100.

## Compiler comparison

The CUDA 13.4.92 main opening went
from 4656 to 4648 instruction slots
and from 161 to 158 registers. There
was no stack. All other 63 bodies
matched PR 1160 byte for byte. I saw
one SHFL.BFLY at distance one and a
single strong global load site before
warp synchronization, the proxy fence
and the stage arrival. All 1190 static
integer matrix sites kept saturation.

On CUDA 12.8.93, the first build with
paired loads grew the main opening
frame from 24 to 40 bytes. Reducing
the prefetched bias and changing the
descriptor calculation separately left
40 bytes. A different loop shape and
a build using two fixed lanes each
used 32. I kept the original two polls
on CUDA 12. I compared the code for
each compiler branch with its control
and verified all 64 CUDA 12 kernel
bodies against PR 1160 and all 64
CUDA 13 bodies against the initial
paired load build.

## Official result

[Run 51077246870](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870)
for submission 30f0bbef-19e1-407a-9749-049c854c1e73 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17554891655 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedpoll.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedpoll.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 30f0bbef-19e1-407a-9749-049c854c1e73 --timeout 180m --json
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
| 38f07d2e | 1303.355 | 78.0218 | 0.2465 | 1411.42 | 366.81 | 66 | 1.98352 |
| 45379ece | 1303.178 | 78.0113 | 0.1294 | 1405.54 | 367.41 | 66 | 1.96237 |
| 18a8ca08 | 1303.113 | 78.0074 | 0.0777 | 1410.61 | 367.57 | 66 | 1.98400 |
| 1412e26e | 1302.312 | 77.9594 | 0.2110 | 1401.69 | 368.14 | 66 | 1.96191 |
| 964d9efc | 1301.700 | 77.9228 | 0.6295 | 1402.91 | 368.00 | 66 | 1.99176 |
| a3ae8fe3 | 1304.351 | 78.0815 | 0.2480 | 1409.80 | 367.34 | 66 | 1.98389 |
| c5373a22 | 1304.892 | 78.1139 | 0.1387 | 1410.41 | 366.72 | 66 | 1.99212 |
| 7d11b0e2 | 1305.174 | 78.1307 | 0.2145 | 1408.58 | 367.36 | 66 | 1.98425 |
| 72d94ea2 | 1304.071 | 78.0647 | 0.3356 | 1406.15 | 367.25 | 66 | 1.96186 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |

The warm-ups took 6.903255695 and 6.920623665 seconds.
The five measured calls of 4,194,304 units took
6.935703222, 6.955188251, 6.940934153, 6.943555921, 6.944906816 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.281, 1302.621,
1305.296, 1304.803 and 1304.550 TOPS.
The paired load finished 2.968 ms
behind PR 1160 and 1.971 ms behind
PR 1175. I dropped this version. All
audits passed. I cannot separate the
timing effect of the stronger ordering
from run variation on this evidence.

PR 1177 was promoted while this job
was in flight. Its 1306.368 TOPS put
the new 50 basis point target at
1312.89984 TOPS. I verified all 473
files at commit 68731d5a against the
benchmark manifest. That source changes
bias lifetime and four other settings
relative to PR 1160. The opening
control in PR 1160 remains useful for
isolating changes to the poll policy.
