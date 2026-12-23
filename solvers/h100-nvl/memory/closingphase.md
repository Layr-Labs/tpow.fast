# Use a high phase bit for full closing weights and keep dense split senders

## Experiment

PR 1357 cut the opening instruction
count and lost 2.572 TOPS on the
official median. I restored the
original opening map. Here I test
the effect on the closing pair
on its own. Its starting point in
PR 1348 is a dense map without the
page placement used by the opening.
There is a real cost in both address
instructions and packing. The hope
is to recover more from keeping
weights close to the readers.

## Evidence

These are H100 NVL results on
driver 595.112.07 and CUDA 13.4.92
with a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [d7cba9d0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51229146638) | 1303.786 | 1401.28 | 367.95 | 0.4156 |

PR 1181 still has my best median.
The last three timed rates of
PR 1348 average 1307.511, so I
used that as a control with the
three upper weight senders of
PR 1209 and cyclic side reads of
PR 1322. The earlier paired
layout in PR 1312 also used the
paired copy for smaller requests.
Here I keep both kinds of storage.

## Positions

The last 32 MiB of the existing
64 MiB weight workspace hold a
second pair. Its phase word lives
in a separate constant. The same
packing code runs for both pairs
with a compile time choice of
layout. With the default swap the
first role is W4 and the second
role is W3. The four column bits
occupy byte bits 12, 13, 15 and
17. The bit at position 19 is the
measured half for this 2 MiB page
XOR the column parity and role.
That controls the parity of the
address under the 0xab000 model.

| Axis | Origin | Length | Byte stride |
|---|---|---:|---:|
| X | 0 | 128 | 1 |
| Y | 32 times the low two column bits | 32 | 128 |
| Z | twice column bit two | 2 | 16384 |
| W | twice column bit three | 2 | 65536 |
| V | four times the panel plus twice the phase | 2 | 262144 |

Thus only the last coordinate
varies between panels. All eight
4 KiB pieces of a request have
the same modeled parity. The two
roles occupy disjoint halves even
when a measured half is wrong.
The dense W4 copy still supplies
the 12, 12 and 8 KiB upper pieces
and both 16 KiB lower pieces.
The cyclic W3 side reads keep
their independent start and the
same dense addresses.

## Register cost

The first builds kept an offset
live through the two split sends
and spilled. Even cutting the
six retained L4 pairs to five
left local traffic. I kept six
pairs and delayed the extraction
of the dense column with an empty
assembly constraint on the input
metadata in the upper request
helper. This also keeps all ten
L3 bias pairs.

Here are CUDA 13.4.92 results
relative to PR 1348.

| Closing worker | Old slots | New slots | Registers | Full 5D sites |
|---|---:|---:|---:|---:|
| Square | 3712 | 3864 | 168 | 17 |
| Middle | 2096 | 2184 | 155 | 11 |
| Side | 5160 | 5424 | 160 | 24 |

The extra packer has 56 slots
and 18 registers. There are 64
bodies, 57 byte identical to the
control. In three others all 25
differences are constant address
relocations. The program still
has 1190 plain matrix instructions
and all 1936 mixes have opposite
source parity. There are no
frames or spills. I checked the
order of both projection gates,
the final acquisition and release,
including six deliberate faults.
CUDA 12.8.93 still matches all
63 bodies of PR 1348.

## Host checks

I extracted the packer and
request expressions and checked
all four call sites. With each
setting of the swap flag I checked
65536 phase words, 32 panels,
16 columns and both roles. All
67108864 origins per setting
agreed with the expected page,
half and destination. I checked
every 16-byte vector in five
complete layouts per setting,
10485760 vectors in each run,
with exact single coverage.
Address and undefined behavior
sanitizers passed and the tests
caught 20 injected faults per run.

I checked the restored opening
path and repeated the side, bias
and split tests. The two schedule
checks covered 45 schedules,
30720 possible conflicts and 45056
ordered returns. They detected
51 and five injected faults.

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
