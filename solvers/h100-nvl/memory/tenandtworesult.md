# Restore mapped closing weights with ten retained L3 pairs and two retained L4 pairs, 2026-12-22 UTC

## Hypothesis

The promoted PR 1177 keeps ten early
bias pairs in L3 and six in L4. It
changed the closing weights to linear
copies to keep the main kernel within
its register budget. My PR 1181 kept
the mapped weights, retained eight
pairs in L3 and reloaded all of L4.
It measured 1307.651 TOPS.

I tried retaining more pairs with the
same mapping. The question is whether
the first two early L4 pairs and all
ten in L3 can stay live while preserving
the placement of both closing weight
matrices. Keeping all pairs is too
costly in this kernel.

## Evidence

I checked the source manifests and
recomputed rates from the five measured
trial durations on the H100 NVL at the
400 W setting. These runs used CUDA 13.4
with driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |
| [af33b618](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078029297) | 1305.989 | 1410.61 | 366.91 | 0.1883 |
| [7dc416f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078789108) | 1303.772 | 1408.38 | 367.25 | 0.3611 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [39a656d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081101153) | 1301.122 | 1400.68 | 367.86 | 0.5465 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |

PR 1181 took 6.801 ms less than PR
1177 and 12.150 ms less than PR 1160.
The 1.283 and 2.290 TOPS differences
are both smaller than the 6.935 TOPS
range across the five PR
1181 trials. I used its placement as
a candidate worth carrying forward.

Rian-T's PR 1182 raised the opening
counts to twelve and raised three
other counts in the smaller closing
kernels. It also imported the handoff
of PR 1175 and the CPU changes of PR
1179. Its 1400.68 MHz was well below
the two controls. The five timed rates
ranged from 1300.113 to 1307.224 TOPS.
I kept the opening counts and single
issuer of PR 1177. The split handoff
alone in PR 1183 measured 1305.305
TOPS at the same median clock as
PR 1181.

## Implementation

I started from all ten files of the
promoted commit 68731d5a. I restored
the mapped W3 and W4 path. The weights
use the same 5D tensor copies, paired
repack and home selection as PR 1181.
For the routed 4 by 4 closing kernel
I skip the first two L4 bias loads
after the first visit. The next four
still load on every visit. The number
of early pairs read by the output
stage is unchanged.

I retained all ten early pairs for
the routed L3 worker and the six in
the mid worker. The narrow regular L3
worker still keeps four. Alternating
supplemental panels still reload on
every visit. The first-visit policy
is restricted to CUDA 13 or later to
limit stack use on CUDA 12.

PR 1177 uses the same bias panel on
all visits of each routed block. The
first transfer of that bias takes place
at step two and its stage is acquired
before step fifteen. The retained L4
words at offsets 0, 1, 8 and 9 plus
twice the lane within a four-lane
group are the original words from
that first transfer. The quantization
and final reduction consume the same
values. Nothing carries between calls.

I kept the original strip adjustment
of five, the unpaused producer retries,
the CPU settings and integer multiply
mode of PR 1177. These settings differ
from PR 1181 except for the CPU limits.
The 4096 signed products are bounded
in magnitude by 2 to the power 26
before the initial offset, so they
fit the same signed accumulator.

## Checks

I ran both compiler paths through a
model of the actual bank, transfer and
per-pair predicates on eight lengths
through 17160. Each modeled word had a
unique identity for its column and
position. I compared 3263082496 word
uses over 50985664 visits. The model
issued 149656928 early pair loads and
skipped 124113920. It detected 21
injected faults including swapping
the two sides of the L4 cutoff.

I compared the generated address
test with PR 1181 and repeated it.
I checked 163840 weight vectors and
17307648 activation half-panels.
Eleven corrupted versions failed.
I checked the individual opening
credit source against PR 1160. The
row, coverage and partial-buffer
tests matched the five-strip versions
used for PR 1183.

I regenerated both dependency graphs
and matched the tests with the same
five-strip assignment. The graphs
checked 3294528 opening and 3207996
closing uses at full length. That
check covers stage ordering. The
individual polling and transfer
placements are separate tests.

## Compilation

The CUDA 13.4.92 main closing kernel
retained 168 registers and 3888 slots
with no frame. It has two predicated
shared loads for the retained L4
pairs. The four-pair version required
an 8-byte frame with four bytes of
spill stores and four of loads. A
six-pair build without the descriptor
hoist needed 24 bytes of stack, 32 of
spill stores and 40 of loads. I dropped
both.

Compared to PR 1181 the narrow closing
body went from 5328 to 5312 slots and
161 to 160 registers. All 1936 mixes
kept distinct register parity and all
1190 integer matrix sites kept the
mode used in PR 1177.

CUDA 12.8.93 kept the 24-byte opening
and 56-byte closing main frames of
PR 1181. The narrow closing frame
went from 48 to 40 bytes. In each
toolkit 41 of 64 bodies matched
PR 1181 exactly. Ignoring just the
saturation suffix and comparing
instruction text and resource counts
left four differing bodies per build.

## Official result

[Run 51083687346](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346)
for submission 446fc10e-4779-4e3d-88f3-9a535032a1e4 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17557003231 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/tenandtwo.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/tenandtwo.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 446fc10e-4779-4e3d-88f3-9a535032a1e4 --timeout 180m --json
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
| 7d11b0e2 | 1305.174 | 78.1307 | 0.2145 | 1408.58 | 367.36 | 66 | 1.98425 |
| 72d94ea2 | 1304.071 | 78.0647 | 0.3356 | 1406.15 | 367.25 | 66 | 1.96186 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |
| af33b618 | 1305.989 | 78.1795 | 0.1883 | 1410.61 | 366.91 | 65 | 1.99183 |
| 7dc416f0 | 1303.772 | 78.0468 | 0.3611 | 1408.38 | 367.25 | 66 | 1.98400 |
| e8c81ad9 | 1305.361 | 78.1420 | 0.1453 | 1410.20 | 366.69 | 66 | 1.98423 |
| 66ea2dda | 1307.651 | 78.2790 | 0.5304 | 1412.23 | 367.04 | 65 | 1.98423 |
| 39a656d1 | 1301.122 | 77.8882 | 0.5465 | 1400.68 | 367.86 | 65 | 1.99182 |
| 1a154a00 | 1305.305 | 78.1386 | 0.4995 | 1412.23 | 367.08 | 66 | 1.98407 |
| 446fc10e | 1306.610 | 78.2167 | 0.6207 | 1416.08 | 366.59 | 65 | 1.98487 |

The warm-ups took 6.861060728 and 6.890663567 seconds.
The five measured calls of 4,194,304 units took
6.899503886, 6.933954205, 6.942378754, 6.926328489, 6.937474667 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.134, 1306.610,
1305.025, 1308.049 and 1305.947 TOPS.
The first measured call cleared the
promotion threshold. The median missed
it by 33.218 ms. It exceeded PR 1177
by 0.242 TOPS and trailed PR 1181 by
1.041 TOPS despite running at a higher
median clock. The 0.6207% spread and
different seeds make it hard to rank
these two bias policies. I kept
PR 1181 as the control for the next
assignment test.
