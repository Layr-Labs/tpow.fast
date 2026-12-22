# Use the two possible ring phases for later activation requests, 2026-12-22 UTC

## Hypothesis

I inspected the actual CUDA 13
instructions around step fifteen.
The elected lane issues step zero
of the next visit after a bounds
check. The generic copy function
still contains code to acquire the
very first input and load the first
weight. That arm is unreachable in
this call. It adds instructions for
checking the visit and may affect
scheduling across the empty wait.

I want to remove the redundant
tests from the live path. The
first transfer of the entire loop
remains separate. I kept identical
addresses, requests and barriers.

## Controls

I checked the archives and recomputed
all five rates on the 400 W H100 NVL
with driver 595.112.07 and CUDA
13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [03b831dd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51140547948) | 1304.886 | 1410.00 | 367.35 | 0.2084 |
| [446aad48](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160020469) | 1299.612 | 1408.38 | 368.64 | 0.6160 |
| [07c1a452](https://github.com/Layr-Labs/tpow.fast/actions/runs/51175569048) | 1303.009 | 1405.34 | 367.44 | 0.5215 |
| [b8363a7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177111952) | 1300.077 | 1405.74 | 367.74 | 0.6324 |

PR 1238 had an extra warp for
transfers and PR 1261 moved the
second request. I restored the
original scheduling of both. PR
1282 removed 336 instruction slots
by changing the weight layout. The
last three trials averaged 1301.516.
I reverted that change. I keep
PR 1198 as the control. Moving the
request to warp four in PR 1284
lost 7.326 TOPS. I retained warp
zero for this experiment.

## Why the shorter index works

In the two-sweep opening there are
three facts about the call to issue
step zero.

1. Its visit j is iter plus one.
   It is a later visit even on the
   first loop iteration. The actual
   bounds check uses j.
2. The L1 source is the fixed
   input ring. Its K panel is zero
   for even j and twelve for odd j.
   L2 reads a pair of overlapping
   Y1 pages. Its K panel is zero or
   twenty-eight. The Y1 shift uses
   the same parity bit. The two
   weights left in shared memory
   are from step fourteen of the
   preceding visit. Their physical
   K indices always match.
3. No new bias or weight transfer
   occurs here. The expected count
   is two 24 KiB activation panels.
   The empty word is always at
   offset sixteen and parity one.

The two arguments 2 and 3 therefore
represent all later calls at this
point. I used 2 OR the low bit of j.
Only the argument to the inlined
copy changes. The epoch numbers,
publication positions, total count
and output indices still use the
full visit. The first request uses
zero as before. The separate opening
pass retains the full index. The
side path preserves a full index
for any supplemental role.

## Native results

I compared square-only and combined
versions. The combined version keeps
the same square change and covers
the narrow groups as well. Each
affected body uses the original
register count.

| Body | Before | After | Registers | Removed weight sites |
|---|---:|---:|---:|---:|
| Square | 4664 | 4560 | 164 | 2 |
| Middle | 1736 | 1688 | 159 | 1 |
| Side with embedding | 8080 | 8016 | 162 | 2 |

These are static slots. The three
functions together have seven fewer
strong global loads and four fewer
global async fences in the image.
The runtime transfer counts are the
same. The live epoch acquire still
precedes the empty wait. This is a
small change on the executed path.
Only an official run can establish
the timing effect.

The other sixty functions match
the control exactly. All 1190 plain
matrix instructions and 1936 mixes
with opposite argument parity
remain. No stack, local storage or
C751 warning appeared on CUDA 13.
On CUDA 12.8.93 all 63 bodies
match PR 1198 exactly.

## Verification

I extracted the request logic, the
two calls, the route and the address
expressions. I compared the real
visit and the reduced index against
one another and an independent
calculation. This covered each of
128 block roles over 17159 transitions
and two additional index boundaries.
I checked 2196608 requests per
design including both boundaries.
Each test detected fourteen changes
to the phase, address, count, mask,
wait, flags or slot.

The dependency and bias model inputs
still match PR 1198. The 45 final
gate tests also passed with all 51
faults detected.

I also ran 468910080 credit cases
per version. They checked the early
returns and that the issuer has
its own final wait. All eighteen
deliberate faults were caught.

## Official result

[Run 51179243851](https://github.com/Layr-Labs/tpow.fast/actions/runs/51179243851)
for submission 11c8e021-db14-43b9-aa41-abf20adf1bd9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17597562746 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lookaheadphase.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lookaheadphase.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 11c8e021-db14-43b9-aa41-abf20adf1bd9 --timeout 180m --json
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
| 4723a19f | 1304.596 | 78.0961 | 0.3282 | 1408.78 | 367.20 | 66 | 1.98383 |
| 466cee9f | 1300.940 | 77.8773 | 0.2340 | 1410.61 | 367.91 | 66 | 1.98524 |
| d9226902 | 1304.176 | 78.0710 | 0.3301 | 1407.36 | 367.43 | 66 | 1.98506 |
| 49c2bf15 | 1304.337 | 78.0807 | 0.1731 | 1407.36 | 367.44 | 65 | 1.98392 |
| 2b4a5537 | 1302.542 | 77.9732 | 0.3375 | 1406.35 | 367.95 | 66 | 1.98411 |
| 07c1a452 | 1303.009 | 78.0011 | 0.5215 | 1405.34 | 367.44 | 66 | 1.98406 |
| 157fa9db | 1299.590 | 77.7965 | 0.2641 | 1416.08 | 367.99 | 65 | 1.98390 |
| b8363a7d | 1300.077 | 77.8256 | 0.6324 | 1405.74 | 367.74 | 66 | 1.98482 |
| 085cc210 | 1304.285 | 78.0775 | 0.3624 | 1406.15 | 367.03 | 66 | 1.98380 |
| e226c463 | 1306.105 | 78.1865 | 0.2755 | 1409.80 | 366.59 | 66 | 1.98417 |
| 11c8e021 | 1305.797 | 78.1680 | 0.2233 | 1409.19 | 367.11 | 66 | 1.98458 |

The warm-ups took 6.894395014 and 6.921672258 seconds.
The five measured calls of 4,194,304 units took
6.947931511, 6.933470465, 6.932431105, 6.938273917, 6.943965468 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.982, 1306.701,
1306.897, 1305.797 and 1304.727
TOPS. All 7182 audits passed.
The first warmup took 6.894 seconds.

The median was 1.606 TOPS below
PR 1198. The last three averaged
1305.807 against 1307.442. Removing
216 static instruction slots failed
to raise throughput here. I restored
the original opening and held back
the version changing both ends.
