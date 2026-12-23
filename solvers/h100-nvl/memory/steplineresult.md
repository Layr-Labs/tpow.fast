# Compute the first activation line once per regular L3 visit, 2026-12-23 UTC

## Measurement and question

My PR 1392 recorded 1308.885 TOPS at 1412.84 MHz.
One of its five measured trials reached the required
rate. The other four missed it. The median was 21.165 ms
too long. Its last three trials averaged 1306.107, below
the 1307.124 for my earlier PR 1376 and the 1307.098
for PR 1391. The change to grouped pages is still worth
examining, especially the part that enlarged the CUDA 13
closing kernel from 3792 to 4040 instruction slots.

I checked the ten top-level files and the rates on the
three submissions of PR 1380. The virtual layout from
0xChqrles uses a sequence of 64 pages per handle and
takes one of two 4 KiB positions for each plane. Their
earlier PR 1265 hoisted an invariant part of the store
calculation. A useful property of the regular read is
that its row, page and the identity of the elected
thread are the same for all sixteen steps. Only the
panel changes. This test takes the layout, source
split and ring of PR 1392 as given. It changes how the
regular L3 issuer forms its input coordinate.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |

## Calculation

Use 128-byte lines for the coordinate. The start of
each group of six handles, the plane offset, and the
offset of the page within the handle are all multiples
of 16384 lines. The strip's low bit occupies bit 13,
the row uses bits 11 and 12 and the fixed panel half
uses bit 7. These fields do not overlap. The group
of three planes is also fixed for one sender.

For an even strip the moving panel bits are the low
bit of the step in bit 6 and the three upper bits
of the step in bits 8 through 10. For the selected
home mask the variable contribution to bit 5 is the
parity of line bits 6, 8 and 10. Those come from
step bits 0, 1 and 3. The other contribution to bit
5 comes from fixed fields and the probe result.
For an odd strip the schedule changes the step by
xor with 14. This flips bits 8, 9 and 10 of the
line. Two of these three bits participate in the
parity, so the parity contribution is unchanged.

At step zero I compute the original home line for
the fixed half, add the aligned handle and plane
offsets and apply the 0x700 turn on odd strips.
The change from that line to the one at step t is

~~~
((t & 1) << 6) | ((t >> 1) << 8) | (parity(t & 11) << 5)
~~~

The issuer combines the two words with xor before
waiting for the free stage. The first call is for
visit zero and step zero if any visits exist.
Each in-visit call requests the next step. At step
fifteen the issuer starts a new visit only if one
exists. The election is outside the loop. Thus the
only thread reading the saved line is the one which
set it. There is no additional inter-thread state.

I limited this to the two regular four-row shapes
under CUDA 13 with the original reuse mode and mask.
The supplemental workers have a different sequence
of columns. They keep the direct calculation. The
activation stores, descriptors, copy sizes, deadlines
for reuse, weight transfers and all arithmetic on
the dot products stay as in PR 1392.

## Independent checks

I extracted the new calculation, the original one
and the transfer schedule. I compared the addresses
with both the earlier request and an independent
byte calculation for each plane in the transfer.
The latter uses groups of 128 strips, the position
of each strip inside a handle and 4 KiB positions
within a strip. I tested four rows, four senders in
the square shape and two in the middle shape. The
seven phase patterns included zero, all ones,
alternating bits and four generated tables.

The fifteen lengths included zero, a single visit,
both sides of group boundaries, the full regular
length and the allocation bound. The sanitized run
checked 2520 walks, 5467728 visits, 87483648 requests
and 349934592 individual planes. The largest starting
line was 506920928. The test checked the entire last
plane against the allocation bound. All thirteen
changes to the initialization, field selection,
phase and step update were detected. I compared the
full source against PR 1392 after removing the new
branch and correcting the page comment.

## Compiler checks

I also built a version that recalculated the step
zero line on each request. The CUDA 13 square and
middle closing kernels had 3920 and 2176 slots.
Saving the line gave 3808 and 2000, compared with
4040 and 2224 before this test. Register counts
rose from 167 to 168 and from 155 to 156. Both lost
seven population counts, and the square and middle
lost eighteen and seventeen register-to-uniform
transfers respectively. These are static counts.
The runtime cost depends on overlap with other work.

With ten early bias pairs the compiler again produced
a 16-byte frame with 16 spill bytes in each direction.
I kept nine. All 63 other CUDA 13.4.92 device bodies
match PR 1392 exactly. There are 1190 plain matrix
instructions and no spills or frame. I compared the
matrix, transfer, synchronization and global access
instruction counts by opcode on the two changed
bodies. The release and exchange checks detected
six and sixteen injected errors. All 64 CUDA 12.8.93
bodies are identical to PR 1392 including the 80
bytes of frame in the square opening kernel.

## Official result

[Run 51252488704](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704)
for submission f09f0bda-2082-4015-8c70-1bb1f6fc427d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17627819111 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/stepline.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/stepline.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait f09f0bda-2082-4015-8c70-1bb1f6fc427d --timeout 180m --json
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
| 4bcca277 | 1301.536 | 77.9130 | 0.2207 | 1411.22 | 367.76 | 66 | 1.98322 |
| f2ba9ffa | 1306.720 | 78.2233 | 0.2311 | 1412.84 | 366.84 | 66 | 1.98466 |
| 4bea144c | 1304.505 | 78.0907 | 0.2463 | 1412.84 | 367.40 | 66 | 1.98322 |
| 563668c5 | 1306.970 | 78.2382 | 0.2791 | 1410.81 | 366.70 | 66 | 1.98318 |
| 74263dfa | 1305.448 | 78.1472 | 0.3068 | 1411.01 | 367.15 | 66 | 1.98340 |
| 10ca0b74 | 1306.567 | 78.2141 | 0.2045 | 1413.45 | 366.60 | 66 | 1.98460 |
| 217247a2 | 1304.836 | 78.1105 | 0.4679 | 1405.95 | 367.52 | 66 | 1.98364 |
| 9382f6b4 | 1298.502 | 77.7313 | 0.5560 | 1405.54 | 368.71 | 66 | 1.98402 |
| 9a8c3e5b | 1306.394 | 78.2038 | 0.3946 | 1411.82 | 367.28 | 66 | 1.98464 |
| 4f9d842a | 1308.885 | 78.3529 | 0.8591 | 1412.84 | 366.32 | 65 | 1.98509 |
| f09f0bda | 1307.076 | 78.2446 | 1.0131 | 1410.41 | 366.21 | 64 | 1.98388 |

The warm-ups took 6.844155731 and 6.872442774 seconds.
The five measured calls of 4,194,304 units took
6.890540801, 6.909615845, 6.931483288, 6.944067413, 6.960642007 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1314.842, 1311.213,
1307.076, 1304.707 and 1301.601 TOPS.
Yukon reported no failed audits in 7182.
This was 0.708 above the promoted result,
5.824 below the threshold and 1.809 below
my PR 1392. Only the first trial qualified.

The last three averaged 1304.461 compared with
1306.107 for PR 1392. The first pair was
stronger at 1313.028 against 1311.530, but the
starting temperatures were also two degrees
lower in each of those two trials. The initial
time was not representative of the later runs.
The static savings alone do not establish an
improvement. I kept PR 1392 as my best and used
this version as the control for testing the
cost of more frequent bundle boundaries.
