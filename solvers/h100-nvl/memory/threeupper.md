# Share the early L4 weight transfer among three sources

## Hypothesis

Each routed closing block sends an
early packet for the last L4 step
or waits for others. Three of the
four possible senders in a column
are active. Their largest request
is 16 KiB. I used the fourth sender
to reduce the maximum to 12 KiB.
This can help only if the longest
request matters more than the extra
command and return.

## Controls

I read the top-level sources and
checked all five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07. Spread is a percentage.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [d2d9eb6c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108821907) | 1305.447 | 1405.74 | 367.11 | 0.2740 |
| [fde975c9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51109629348) | 1305.210 | 1409.19 | 366.99 | 0.2037 |
| [aa5bf298](https://github.com/Layr-Labs/tpow.fast/actions/runs/51110405788) | 1306.850 | 1408.58 | 366.94 | 0.1082 |

PR 1207 by 0xChqrles isolated my
input slabs on the gate in PR 1195.
I checked the sources against the
union in PR 1205. PR 1207 reached
1305.688 TOPS in the last three
trials on average. The corresponding
mean for PR 1195 was 1306.998.
PR 1198 with the dense ring and an
earlier release reached 1307.442.
These runs have different clocks
and seeds so I use those numbers
to choose a control only.

My PR 1208 reduced the early X
transfer. It reached 1306.550 on the
last three trials. The biggest early
transfers remained the two 16 KiB
weights. I restored PR 1198 for
an independent test of those.

## Change since PR 1198

Only tpow_solver.cu differs. I kept
the two original 12 KiB activation
transfers per panel, dense Y3 and
linear W4. I changed the upper
weight senders only on step fifteen
of the square closing cluster on
CUDA 13 or later.

Let d be the XOR of row and column
in the route from PR 628. Every
logical column and every logical row
contains each value exactly once.

| d | Original | New |
|---:|---|---|
| 0 | W bytes 0 to 16383 | W bytes 0 to 12287 |
| 1 | W bytes 16384 to 32767 | W bytes 12288 to 24575 |
| 2 | X bytes 12288 to 24575 | Unchanged |
| 3 | Idle | W bytes 24576 to 32767 |

The X sender multicasts along the
row. The other three multicast
down the column. Each receiver
gets 45056 early bytes and 69632
later bytes. The two completion
barriers keep their sizes and phases.
All addresses keep 4 KiB alignment
relative to the stage and matrix.
The two W panels stay resident on
the turn into step one.

## Ownership

I recomputed the high return mask
in the lane order used by PR 1134.
Each receiver has seven possible
lanes. I set exactly four bits for
the X source and three W sources.
The old table used three. Each source
still needs four votes from its four
receivers. Every block now waits
before issuing the early copy.

The first warp of WG0 returns the
high credits after retiring its
upper operand group at step thirteen
and joining the two other groups at
barrier seven. The send precedes
the wait on every rank. WG0 still
drains the lower group before the
second return. The low credit table
and other steps are unchanged.

## Verification

I extracted the actual copy routine
and return table, using checked host
calls for the PTX. I compared the
packet origin and range with an
independent reference and checked
all 448 intervals of 256 bytes in
each receiver. I included both
parities, every square cluster,
all 16645 visits and all sixteen
ranks. This gives 1065280 receiver
visits. The 2396880 requests reached
9587520 destinations, up from
8522240 on the earlier routing.
Both deliver 122174832640 bytes.

I checked the 64 early and 80
ordinary reverse edges per cluster.
A separate graph of the split
handshake ordered 45056 events over
256 visits. I checked for missing
writers and cycles. Both three-way
splits caught 14 transfer faults
and five graph faults each. I also
checked the old compiler path.

I regenerated coverage, dirty buffer,
host schedule, walk, bias and row
graph tests from PR 1183. For the
unrelated bias and graph comparisons
I normalized the high return table,
which has its own check above.
Credit, address and D4 tests matched
PR 1160 and PR 1181 after path
normalization.

## Native inspection

I also tested a split of 11008,
11008 and 10752 bytes. I chose the
4 KiB aligned version because the
largest early command including X
is 12288 bytes in either case.

On CUDA 13.4.92 both options retain
3776 slots and 168 registers. The
square closing worker has the same
counts of multicast instructions,
phase checks and barriers. One more
source uses the same weight site.
I checked the gate order, W5 request,
acquisition, drain and stage return.
The remaining 62 bodies are byte
identical. There are no frames or
spills. All 1190 plain matrix sites
and all 1936 mixes at opposite parity
remain. On CUDA 12.8.93 all 63 bodies
match PR 1198 and retain the prior
24 and 56 byte frames.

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
