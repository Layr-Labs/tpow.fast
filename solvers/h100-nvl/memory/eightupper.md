# Send just the last 8 KiB of input with the early L4 weights

## Hypothesis

WG2 reads exactly the final 8 KiB of
the upper activation panel before it
needs the rest of the last L4 stage.
The first packet fetches 4 KiB more
than that. Moving those bytes to the
later packet could let WG2 submit
its first four matrix instructions
sooner. The later transfer becomes
longer, so its completion may offset
that gain.

## Evidence

I read the top-level sources and
checked the five measured rates for
each control on the 400 W H100 NVL.
The driver was 595.112.07 and CUDA
was 13.4. Spread is a percentage.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [d2d9eb6c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108821907) | 1305.447 | 1405.74 | 367.11 | 0.2740 |

PR 1205 reported an improvement of
1.11 TOPS for the release in my PR
1198 over PR 1177 in eight rounds
on a separate card. Its five changes
together reached 1305.089 on the
ranked runner. Using the last three
rates as in PR 1191 by 0xChqrles
gives 1305.519 for that combination
and 1307.442 for PR 1198.
PR 1204 and PR 1206 reached 1305.053
and 1305.895 on that measure. I
retained both original map shapes
from PR 1198 as the direct control.

## Change since PR 1198

Only tpow_solver.cu differs. I took
the 8 KiB slice from dadon in PR
1156, which used 5D tensor copies
for both halves and both panels.
I restricted it to one panel of
step fifteen on the square L4 worker
with CUDA 13 or later. I kept the
dense ring, the original 2D copies
for the first panel and all transfers
on other steps.

| Destination | PR 1198 | New |
|---|---:|---:|
| Upper X early | 12288 | 8192 |
| Upper W early | 32768 | 32768 |
| Upper X later | 12288 | 16384 |
| Lower X later | 24576 | 24576 |
| Lower W later | 32768 | 32768 |

The early activation still comes
from the block whose row XOR column
is two. The later one still comes
from column two. I used the same
source on the dense ring with
offset 16384 for the early transfer
and zero for the later one. Both use
linear multicast with evict first.
The respective completion counts
are 40960 and 73728 per receiver.

The early writer waits for the
existing four returns before it
writes a subset of the prior range.
The later writer waits for the full
stage credit. Both groups that need
the first 16 KiB wait for both
receipts. WG2 can read the last
8 KiB after the first receipt and
waits for the second before the
other matrix group. The W5 overwrite
still follows retirement of the
first group. The next step one still
reloads both full X panels.

## Checks

I extracted the step fifteen body,
replaced its PTX copies and barriers
with checked calls and ran 16645
visits of all four clusters. For
each receiver I compared the input
origin to the row, bank, panel
parity and slice. I matched the
weight address to the corresponding
column and panel. I checked every
4 KiB interval for unique coverage
and the right completion account.

I checked the four recipients of each
packet against the row and column
masks, the high return lanes against
the issuing ranks, and both empty
wait phases. Each run checked
1065280 receiver visits, 2130560
requests and 8522240 destinations.
I caught twelve injected faults per
configuration. I ran both compiler
paths and a variant with linear
copies in both panels on this step.

The coverage, host schedule, dirty
buffer, walk, bias and row graph
checks matched PR 1183. The credit
check matched PR 1160. The ordinary
address and D4 checks matched PR
1181 with paths normalized.

## Native inspection

I kept the tensor copies in the first
panel to limit the scope of the test.
Both variants used 3792 slots and
168 registers in the square closing
worker, up from 3776 slots at the
same register count on CUDA 13.4.92.
I verified the two barrier amounts
and the order of the last two matrix
stages, gates, projection and return.

| Worker | Gate 9 release | Gate 10 release | W5 request | Return join |
|---|---:|---:|---:|---:|
| PR 1198 | 2956 | 2983 | 3000 | 3323 |
| Both linear | 2969 | 2996 | 3013 | 3336 |
| Upper linear | 2968 | 2995 | 3012 | 3335 |

Positions are zero-based slots.
Both builds retain all 1190 plain
matrix instructions and all 1936
mixes at opposite register parity.
The remaining 62 bodies match the
parent. There are no spills or
frames. On CUDA 12.8.93 all 63
bodies match PR 1198 including
the original 24 and 56 byte frames.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
