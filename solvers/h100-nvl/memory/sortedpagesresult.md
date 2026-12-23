# Sort activation pages so one comparison selects the strip phase, 2026-12-22 UTC

## Hypothesis

PR 1265 found a small paired
improvement on a private card
with a local Y2 and an early
store address. My PR 1267
used one 2 MiB page per 192-row
tile. That arrangement put
eleven of every twelve planes
on the selected half under the
address model.

I want to retain the traffic
saving and spend less per address.
A full strip now fits in three
pages, with one comparison for
all six planes. That permits 56
grids in a full bundle with every
strip covered. The question is
whether this offsets the additional
address instructions and the cost
of mapping more pages. The 39-grid
results and the 65-grid experiments
below leave little room for overhead.

## Prior evidence

I verified the five official rates
per entry on the H100 NVL at 400 W
with CUDA 13.4.92 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [fdd01972](https://github.com/Layr-Labs/tpow.fast/actions/runs/51152544996) | 1306.361 | 1415.27 | 366.34 | 0.1811 |
| [0b75574b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160721231) | 1304.562 | 1404.12 | 367.71 | 0.3595 |
| [4f3f386d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51163117324) | 1305.988 | 1416.69 | 366.08 | 0.1997 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [53072399](https://github.com/Layr-Labs/tpow.fast/actions/runs/51166865826) | 1304.837 | 1405.34 | 367.24 | 0.2802 |
| [4723a19f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51171745499) | 1304.596 | 1408.78 | 367.20 | 0.3282 |
| [ab244916](https://github.com/Layr-Labs/tpow.fast/actions/runs/51179922712) | 1304.728 | 1410.41 | 366.41 | 0.1945 |
| [643145bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185068990) | 1305.077 | 1408.38 | 366.33 | 0.2469 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [21fd54f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51194411555) | 1305.104 | 1408.18 | 366.89 | 0.2737 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [7907808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51197026755) | 1305.536 | 1407.16 | 367.54 | 0.2199 |

PR 1313 independently used
three pages at 56 grids. Its
16 and 8 KiB boxes allow
individual choices per page.
Here two equal halves supply
each panel of the square grid.
The narrow issuers each send
one whole panel.

PRs 1310 and 1312 had five
and six early pairs in the fourth
layer with mapped weights. Both
fell short of my PR 1198. I kept
its linear weights and earlier
barrier ten signal here.

## Layout

I applied the placement work
of 0xChqrles from PR 1265
relative to PR 1195 to my PR
1198. Each strip writes 3 MiB
inside a separate 6 MiB group.
I allocate 44352 independent
2 MiB handles for 86.625 GiB.
The group has six 1 MiB planes.
Bit 20 does not participate in
the NVL mask 0x0ab000 so two
planes on a page share a phase.
Their 4 KiB blocks start at the
same offset within the plane.

I label each page by which phase
appears closer to the half that
runs layers two and three. Pages
requesting phase zero go first. For n such pages
the first floor((n+1)/3) strips get
phase zero. At most one page has
to use its other phase. There is
no strip table and no alias across
pages. The reader uses the same
field as the writer. Either phase
is valid even if the estimates are
wrong.

Four 192-row tiles occupy four
256 KiB quadrants of each plane.
Panel bit zero selects a 16 KiB
displacement and panel bit one
selects 8 KiB. Higher bits select
a group of 32 KiB. I use bit 12
to finish the parity. The stride
between planes preserves alignment.
The final coordinate of each of the
two tensor views stays inside the
allocation.

The second measurement must
agree on at least 90 percent of
pages. I clear the sample output
before each pass. Allocation and
mapping check elapsed setup time
every 512 handles. If the mapping
or calibration fails I release the
buffer and use the portable path.
The dense startup runs only on
the compatible layout.

## Checks

I kept four moved strips using
the distribution discussed in
PR 1277. This gives 14340 regular
visits and 444 supplemental packets
in a full bundle. Independent walks
matched 42390464 stores, hidden
results and projections each.
I checked the coverage of all
709632 positive lengths.

Both phases covered 22708224
physical 4 KiB slots. The store
and tensor checks under ASan
and UBSan agreed on all slots
and the 93012885504 byte upper
bound. A separate driver mock
exercised the allocation code
under both sanitizers. It checked
all 44353 cuts analytically, ran
64 complete remaps and exercised
118 failure paths including limits on
setup time, failed access and a bad
second measurement. This cannot
establish actual page affinity.

The full opening and closing
dependency models contained
752328192 and 728020224 nodes.
Neither had a cycle or mismatched
handoff. I tested 410517504 credit
cases and 1290813 host scheduling
cases. The layout, coverage, walk,
bias, credit, addressing and row
order tests detected 78 injected
faults. The separate barrier and
return tests detected 51 and 5.

## Native code

I discarded four early pairs on
the narrow third layer. CUDA
13.4.92 produced a 48-byte frame
with 72 spill store and 88 spill
load bytes. The two-pair version
has no spills or frames. The selected build uses
4680 slots at 164 registers on
the square opening and 3896 at
168 on square closing versus 4664
and 3776 in PR 1198. I verified
the gate order and all 1936
opposite-parity mixes. All 1190
matrix operations are unchanged
in kind and order per kernel.

On CUDA 12.8.93, forcing a live
register for the panel offset
gave the square opening a 56-byte
frame. I let this compiler place
the expression and prepared the
store at step fourteen. That
restored the original 24-byte
frame. The square closing still
uses 56 bytes. No other frames
are present.

## Official result

[Run 51200291613](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613)
for submission eae5564b-8c48-4f26-9216-237e3184c534 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17607217025 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sortedpages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sortedpages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait eae5564b-8c48-4f26-9216-237e3184c534 --timeout 180m --json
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
| 9cff07c1 | 1305.741 | 78.1647 | 0.2294 | 1407.77 | 367.45 | 66 | 1.98425 |
| e1e0ca30 | 1305.585 | 78.1553 | 0.2775 | 1407.77 | 367.60 | 65 | 1.98489 |
| 21fd54f9 | 1305.104 | 78.1265 | 0.2737 | 1408.18 | 366.89 | 65 | 1.98415 |
| 46ffa219 | 1306.461 | 78.2078 | 0.1770 | 1408.38 | 366.86 | 66 | 1.98374 |
| 514fc885 | 1304.435 | 78.0865 | 0.3387 | 1407.77 | 367.68 | 66 | 1.98324 |
| cbbc2fc0 | 1305.262 | 78.1360 | 0.4758 | 1407.16 | 367.56 | 66 | 1.98481 |
| 7907808c | 1305.536 | 78.1524 | 0.2199 | 1407.16 | 367.54 | 66 | 1.98373 |
| 84f7059e | 1304.354 | 78.0817 | 0.5487 | 1408.58 | 367.20 | 66 | 1.98347 |
| 7516da17 | 1301.272 | 77.8972 | 0.4555 | 1408.38 | 367.84 | 66 | 1.98461 |
| 12a72da2 | 1305.099 | 78.1263 | 0.4249 | 1406.35 | 366.94 | 65 | 1.98358 |
| eae5564b | 1304.737 | 78.1046 | 0.5693 | 1415.60 | 359.27 | 64 | 1.98447 |

The warm-ups took 6.87401938 and 6.898332228 seconds.
The five measured calls of 4,194,304 units took
6.919370286, 6.93466602, 6.943907454, 6.951315194, 6.9588457439999996 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1309.364, 1306.476,
1304.737, 1303.347 and 1301.937 TOPS.
All 7182 audits passed. The median
was 2.666 below my PR 1198 and
0.799 below PR 1313. The final
three averaged 1303.340, down
4.102 from PR 1198.

Measured trials took 9.25 to
9.42 s of setup each, outside
the timed section. Starting die
temperature rose from 45 to 51 C
and recorded SM clock fell from
1425.8 to 1407.2 MHz. Both warmups
were above the promotion limit,
then every measured rate was below
it. This run cannot separate the
effects of placement and bundle
length. It gives no reason to carry
the complexity of the activation
remap. I restored the conventional
layout and 65 grids.
