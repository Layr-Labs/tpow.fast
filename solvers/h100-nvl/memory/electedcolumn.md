# Issue W5 from the existing column after the early upper release

## Motivation

My PR 1348 combined 2 KiB tensor
rows for complete closing weights
with cyclic W3 side reads and
three early upper senders at the
L4 turn. Its final three trials
averaged 1307.511. The median
was 1306.358. I want to reduce
the number of instructions between
the release of the upper slice
and the W5 request without taking
more registers away from the biases.

## Evidence

I rechecked these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [0518d611](https://github.com/Layr-Labs/tpow.fast/actions/runs/51222729223) | 1306.398 | 1410.00 | 366.80 | 0.3382 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |

The change comes from PR 1305
by toufic0710. Its later three
rates averaged 1306.733. PR 1321
uses it with a ring and a clearing
exchange. The median was 1307.833,
with 1306.237 over the final three.
I kept the original projection
storage, arithmetic and protocol
from PR 1348 for a direct test
of the issuer on this schedule.

## Ownership

The square L4 worker runs on
logical clusters zero through
three. The original source column
is four times that cluster plus
the two-bit column of the block.
At entry the exact same column
is placed in bits four through
seven of the block metadata. Use
those bits directly and allow the
compiler to share the existing
evict-last policy. The elected lane
of warp eight posts a single 8 KiB
expectation and copy. Its source
is that column of W5. The other
three warps in the group post none.

The destination is 188416 bytes
from the shared base. The last
byte is 196607. It reuses the
space of the last 64 rows of the
first activation panel in stage
one. Group two waits for those
reads to finish and joins its four
warps before the release. All three
groups still wait for W5 before
their projection. CUDA 12 keeps
the original rank calculation and
fixed lane. The other cluster
shapes use the prior column and
fixed lane on both compilers.

## Tests

I compared the entire source with
PR 1348 outside the request. I
extracted the actual route, block
metadata, both issue conditions,
byte addresses and transaction
lengths for a host test under
address and undefined behavior
sanitizers. It enumerates the
seven physical clusters, each
logical assignment, sixteen ranks,
32 election choices and five
visit numbers on both compiler
paths. It checked 18350080 lane
decisions and 143360 matching
claims and copies. All ten
injected faults were detected.

I checked the phase, map, bias
and upper request test sources
against PR 1348 and reran the
dependency checks. They covered
45056 ordered return events, 45
gate schedules and 30720 checks
for overlapping use. The models
detected five and 51 faults.
The projection instruction check
also detected six assembly changes.

## Compilers

The square kernel goes from 3712
to 3696 slots on CUDA 13.4.92.
The wait at barrier three and
the arrival at ten are at 2918
and 2919 in both. The new claim
and copy are at 2920 and 2921,
compared to 2925 and 2936. I
checked the warp mask and election,
including the save and restore of
the predicate in bit three. The
final drain moves from 2950 to
2931. Earlier instruction positions
alone cannot tell how many cycles
will be saved.

The square kernel stays at 168
registers. All 62 other bodies
are unchanged. There are 1190 plain
matrix instructions and 1936 mixes
with opposite source parity. There
are no frames or local bytes.
CUDA 12.8.93 matches all 63
bodies in PR 1348.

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
