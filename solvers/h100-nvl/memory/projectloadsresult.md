# Reset the last 32 accumulators during the projection, 2026-12-22 UTC

## Hypothesis

The source in PR 1198 sets 32 words
of the next accumulator set between
the projection commit and the drain.
On CUDA 13 the compiler emits no reset
moves in that interval. Many scalar
resets end up after the reductions.
I use the otherwise empty interval to
fetch these 32 words. The shared loads
may also compete with the projection
for bandwidth.

## Measured controls

I compared the top-level sources and
checked the five rates for each run
on the H100 NVL at the 400 W setting.
The driver was 595.112.07 and CUDA
was 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [07542bf2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50937735746) | 1300.129 | 1409.59 | 367.79 | 0.2094 |
| [28468304](https://github.com/Layr-Labs/tpow.fast/actions/runs/51028564932) | 1294.196 | 1412.23 | 369.57 | 0.1319 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |

PR 987 had vector resets in both the
projection interval and between the
reductions. PR 1110 used volatile
shared loads throughout the first
three conversions. My PR 1202 tested
a quarter of their resets as vector
loads. Its median was 0.781 TOPS
below PR 1198. Using the last three
rates as in PR 1191 by 0xChqrles,
the means were 1305.864 and 1307.442.
PR 1200 and PR 1201 also trailed
PR 1198 by both measures. I used PR
1198 as my direct parent.

## Change since PR 1198

Only tpow_solver.cu differs. I
isolated the eight vector loads to
the square L4 worker on CUDA 13 or
later. The first three conversions,
all gates and the request for the
next step one are unchanged. The
other workers keep their scalar
projection resets.

After committing the projection,
each lane initializes next words
96 through 127 with eight aligned
shared loads of four words. The
source is the same read-only reset
vector as in the other layers. One
thread initializes it before the
cluster join. The vector at byte
offset 0x38850 follows the two head
barriers. Its last byte is within
the shared allocation.

The projection has its original
eight matrix operations and the same
drain before any reader returns
stage one. I retained the delayed
reset from PR 1132. The reduction
loop sets five words per iteration,
starting at 16 and ending at 95.
Words zero through fifteen wait
until the loop finishes. The low
and high halves of the output pair
retain their original order and
offsets. The same sixteen partials
contribute to every result.

## Native inspection

I compiled the original code and two
alternatives on CUDA 13.4.92. For
each I checked the last two stages,
gates nine and ten, copy, acquisition,
projection commit, drain, return,
eight paired reductions and the next
2D input multicast. Positions are
zero-based instruction slots.

| Worker | Commit | Vector loads | Drain | Return join | Next copy | Slots |
|---|---:|---|---:|---:|---:|---:|
| PR 1198 | 3316 | none | 3318 | 3323 | 3528 | 3776 |
| Four loads | 3316 | 3318 to 3321 | 3322 | 3327 | 3516 | 3768 |
| Eight loads | 3316 | 3318 to 3325 | 3326 | 3331 | 3504 | 3752 |

I selected eight because they cover
all 32 target registers, R120 to
R151, before the drain. The compiler
advances the next input copy by 24
slots. The schedule still needs real
timing to assess any bandwidth cost.

Both options retain 168 registers
and match PR 1198 in the remaining
62 bodies. Neither has a frame or
spill. All 1190 plain matrix sites
and all 1936 mixes at opposite parity
remain. On CUDA 12.8.93 the submitted
worker matches all 63 bodies and
retains the 24 and 56 byte frames.

## Host verification

I checked the exact source before
and after the small reset block
against PR 1198. I extracted the
actual split, reset loops, output
addressing and packing. I replaced
each vector load by four tracked
assignments after checking the PTX
operands and address. I required
the right initial value exactly once
at every slot and checked the number
of resets before each output pair.
I also checked that no low slot is
reset before all output pairs issue.

For both builds I exercised routed
and fallback paths, both compiler
guards, 384 threads and two rows
over 32 random patterns. Each test
made 98304 calls, checked 786432
paired adds and 12582912 reset words
and caught nine injected faults.
The two tests saw 98304 and 196608
vector broadcasts respectively.

The generated full coverage, walk,
host schedule, dirty buffer, row
graph and bias checks matched PR
1183. The credit check matched PR
1160 and the address and D4 tests
matched PR 1181 after normalizing
the source paths.

## Official result

[Run 51105117131](https://github.com/Layr-Labs/tpow.fast/actions/runs/51105117131)
for submission 403a09fa-251a-4186-b434-97ea12b84015 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17566731861 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/projectloads.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/projectloads.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 403a09fa-251a-4186-b434-97ea12b84015 --timeout 180m --json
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
| 01b5e641 | 1290.755 | 77.2676 | 0.5830 | 1405.54 | 369.75 | 66 | 1.98447 |
| 3b5e231e | 1305.386 | 78.1434 | 0.3536 | 1408.18 | 366.63 | 66 | 1.98402 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |
| d53f79ba | 1306.079 | 78.1849 | 0.2199 | 1407.16 | 366.96 | 66 | 1.98461 |
| 2ac2e707 | 1307.003 | 78.2402 | 0.2192 | 1410.20 | 366.96 | 66 | 1.98460 |
| 06b89e20 | 1306.873 | 78.2324 | 0.5507 | 1410.20 | 366.10 | 66 | 1.98434 |
| 28468304 | 1294.196 | 77.4736 | 0.1319 | 1412.23 | 369.57 | 66 | 1.98388 |
| 07542bf2 | 1300.129 | 77.8288 | 0.2094 | 1409.59 | 367.79 | 66 | 1.96742 |
| 9bf79d9e | 1306.622 | 78.2174 | 0.6050 | 1411.62 | 366.75 | 65 | 1.98427 |
| 403a09fa | 1306.262 | 78.1958 | 0.6270 | 1413.04 | 366.55 | 65 | 1.98409 |

The warm-ups took 6.867354083 and 6.893711103 seconds.
The five measured calls of 4,194,304 units took
6.909956969, 6.935805324, 6.953393854, 6.928446306, 6.941224166 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1311.148, 1306.262,
1302.957, 1307.649 and 1305.242 TOPS.
The first warmup took 6.867 seconds.
The last three averaged 1305.283
TOPS. All 7182 audits passed.

The later average trailed PR 1198
by 2.159 TOPS and the median by
1.141 despite the 3.45 MHz clock
advantage. Advancing the next request
in the listing has no demonstrated
benefit here. I retained PR 1198 for
an independent transfer test.
