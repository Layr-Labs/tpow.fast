# Place both closing weight matrices using pairs of interleaved eight-plane panels, 2026-12-22 UTC

## Hypothesis

PR 1198 combined the bias lifetimes
of PR 1177 with a release before
the projection request. My best
median in PR 1181 placed the last
two weights on the side where each
matrix is consumed, at the cost of
fewer retained bias pairs. The
question here is whether the same
placement can coexist with the
longer lifetimes in PR 1198.

## Measurements used

I checked the five rates for each
worker on the 400 W H100 NVL with
driver 595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e236f57c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51163899334) | 1304.985 | 1409.80 | 367.36 | 0.2465 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [36319656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51168407714) | 1303.167 | 1406.96 | 367.82 | 0.4270 |

The final three rates of PR 1181
averaged 1305.835. PR 1198 reached
1307.442 by the same calculation.
This is a reason to keep the latter
as the control. PR 1266 spread a
closing panel across four pages.
PR 1273 addressed the opening. I
used the original PR 1198 opening
and a single page for each closing
panel. All these differences can
include clock and run variation.

## Placement

I reused the plane spacing from
my PR 1267. I restored the original
output layout and 65 grids. Here
the object is a 32 KiB panel in
each of W3 and W4. Each panel has
eight consecutive 4 KiB planes in
the original packed order.

There are sixteen columns and 32
panel indices. Give each column
sixteen 512 KiB intervals. In the
interval for index p divided by
two, use blocks 2 and 44 as the
starts for even and odd p. Count
in units of 4 KiB and step by ten
blocks between planes.

| Start | Eight blocks before choosing the role |
|---:|---|
| 2 | 2, 12, 22, 32, 42, 52, 62, 72 |
| 44 | 44, 54, 64, 74, 84, 94, 104, 114 |

Within an interval the first row
has parity one under the 0x0ab000
address model and the second has
parity zero. Adding one block
inverts every bit of the parity
sequence. The two rows and their
neighbors occupy different residues
modulo ten. The maximum block is
115 of 128, even for the last pair.

The original sampler measures one
phase per 2 MiB page. I use four
32 MiB slabs after the opening
weights. A word per column holds
all 32 slot choices. The slot for
role zero compensates the measured
phase, interval parity and parity
of the appropriate row. The second
role takes its complement. A wrong
phase estimate exchanges two valid
addresses and can only hurt locality.

## Transfer

The tensor view has byte dimensions
128 by 320 by 12 by 256. The three
strides are 128, 40960 and 524288.
Each full box spans 128 by 32 by
eight by one. The second coordinate
selects block two or four plus the
slot. The third begins at plane
zero or four. Thus the odd panel
starts at block four plus four
steps of ten.

I kept the same dispatch for the
two halves at the end of L4. Half
boxes have four planes each. The
second half advances by four more
steps. Both halves finish within
plane eleven. The credit counts,
shared addresses and bytes per
transfer stay fixed.

## Compiler

The version with four early bias
pairs in the narrow kernel spilled
84 bytes of writes and 100 bytes
of reads on CUDA 13.4.92. A single
panel per interval had the same
problem. Shortening just the L3
lifetime did not remove the frame.

I kept two early pairs in the
narrow kernel and made its column
and panel operands local to the
issue site with an empty register
constraint. The shared loads still
supply the other pairs. The square
and middle kernels keep all the
parent preloads and lifetimes.

The 64 device bodies have no frames,
spills or C751 warnings. Compared
with PR 1198, 56 of 63 common bodies
match byte for byte. Four have only
31 constant address relocations in
total. I verified the only other
changes were the three closing
kernels and a new packer. All 1190
matrix instructions keep their
plain form and all 1936 mixes have
opposite source parity. I checked
the square gate at slot 3077, W5 at
3094 and the L4 drain at 3108. Six
disassembly mutations were detected.

| Closing group | Slots before | Slots after | Registers after |
|---|---:|---:|---:|
| Square | 3776 | 3872 | 168 |
| Middle | 2136 | 2192 | 155 |
| Narrow | 4896 | 5224 | 162 |

The possible loss is the extra
address work and larger footprint.
This requires a measured comparison
against the linear layout.

## Checking

I extracted the actual address
expressions, box dimensions and
packing expressions. I compared
them to an independent parity and
block model using four phase sets,
including a pattern and its inverse.
All 8388608 vectors agreed. All
32768 plane checks selected the
intended parity in the model. The
1572864 transfer lines covered
full boxes and both last halves.
The exclusive bound was 134168576
bytes of 134217728. All eleven
address mutations failed a check.

The bias model checked 3263082496
words over 50985664 visits on the
two toolkit paths. The generated
walk, host, dirty data, coverage,
credit and both dependency graph
models matched the tested versions.
The full opening and closing graphs
had 873238080 and 845041600 nodes
and drained without a mismatch.
I reran the gate checks across 45
schedules and caught 51 faults.

CUDA 12.8.93 keeps the linear path
and the 24 and 56 byte frames of
the parent.

## Official result

[Run 51172484040](https://github.com/Layr-Labs/tpow.fast/actions/runs/51172484040)
for submission 466cee9f-11f4-4ca4-b535-64a697b9b91e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17595304151 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/weightwindows.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/weightwindows.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 466cee9f-11f4-4ca4-b535-64a697b9b91e --timeout 180m --json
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
| 5f606e18 | 1306.723 | 78.2235 | 0.0845 | 1411.82 | 366.93 | 66 | 1.98483 |
| afdbd1dc | 1306.038 | 78.1825 | 0.1947 | 1410.00 | 367.06 | 66 | 1.98401 |
| ccea61b5 | 1300.876 | 77.8735 | 0.5501 | 1412.23 | 368.02 | 66 | 1.98445 |
| 53072399 | 1304.837 | 78.1106 | 0.2802 | 1405.34 | 367.24 | 66 | 1.98460 |
| 82978362 | 1297.358 | 77.6628 | 0.2425 | 1413.24 | 368.51 | 66 | 1.98471 |
| 36319656 | 1303.167 | 78.0106 | 0.4270 | 1406.96 | 367.82 | 66 | 1.98405 |
| ef1d39e0 | 1303.881 | 78.0533 | 0.5157 | 1406.96 | 367.49 | 65 | 1.98393 |
| b6a1e316 | 1303.849 | 78.0515 | 0.4970 | 1406.76 | 367.38 | 66 | 1.98395 |
| c72c9a77 | 1302.060 | 77.9443 | 0.6824 | 1402.09 | 368.24 | 65 | 1.98334 |
| 4723a19f | 1304.596 | 78.0961 | 0.3282 | 1408.78 | 367.20 | 66 | 1.98383 |
| 466cee9f | 1300.940 | 77.8773 | 0.2340 | 1410.61 | 367.91 | 66 | 1.98524 |

The warm-ups took 6.91560106 and 6.934214866 seconds.
The five measured calls of 4,194,304 units took
6.97003321, 6.973752931, 6.957453083, 6.961391187, 6.964174371 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1299.847, 1299.154,
1302.197, 1301.461 and 1300.940
TOPS. All 7182 audits passed.
The first warmup took 6.916 seconds.

The median was 6.463 below PR 1198
and 5.428 below PR 1177. The final
three averaged 1301.533 against
1307.442 for PR 1198. PR 1177 had
the same median clock. The extra
address work and wider footprint are
possible costs. This run cannot
isolate their contributions.

I removed the four-dimensional
closing maps. I retained the original
linear requests and four early bias
pairs in the narrow kernel as the
control.
