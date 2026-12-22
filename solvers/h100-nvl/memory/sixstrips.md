# Move a sixth four-row strip to the regular closing workers

## Hypothesis

I am testing the end of the
closing layer pair. Each regular
block works on the same columns
throughout a launch. The two
supplemental pairs visit all
sixteen columns. Their bias and
weight traffic and their timing
can differ from the regular path.

PR 1177 shifted a fifth four-row
strip from those pairs to the
regular workers on a full launch.
I shift a sixth. The regular
workers each gain one visit.
Each supplemental worker loses
32. At an assumed 40 microseconds
per visit, the regular route would
take 40 microseconds longer and
the supplemental route could
finish up to 1.28 ms earlier.
Only a delay exposed at the
end of the launch can be saved.
The official trials supply wall
time and no per-route counters.

## Timing controls

I compared the top-level sources
and verified the five trial rates
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [af33b618](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078029297) | 1305.989 | 1410.61 | 366.91 | 0.1883 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [99b34878](https://github.com/Layr-Labs/tpow.fast/actions/runs/51126575775) | 1305.086 | 1407.77 | 367.18 | 0.5638 |
| [e33c9a5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51130156463) | 1302.684 | 1409.19 | 367.88 | 0.1970 |

PR 1179 retained five moved
strips. My PR 1181 used four,
with other changes including
mapped closing weights. Its
1307.651 median exceeded the
1307.403 of PR 1198 which used
five. I retained the latter as
the parent. Its last three trials
averaged 1307.442 against 1305.835
for PR 1181. The narrow workers of
PR 1222 and the projection starts
of PR 1226 yielded 1305.074 and
1302.532 on those trials. I kept
the original wait sequence and
scalar starts of PR 1198 here.

## Exact work assignment

Only tpow_solver.cu differs.
TPOW_PIPE_MOVED_ADD changes from
one to two. At a bundle size of
65 grids the old total was five
and the new one is six.

For T visits the number of
supplemental packets is now
floor(257 T / 8580). This is
the reduced ratio for 514 packets
in 17160 visits. Write P for
that integer. Regular blocks
take T minus P visits, four rows
per visit. The pairs take 32 P
visits with eight visits per row.
The latter start at row 4(T-P)
and end before 4T. The same split
is used for L3 and L4. The number
of output units is 48 T before
trimming the partial last visit.

| Full launch | Parent | Candidate |
|---|---:|---:|
| Regular visits | 16645 | 16646 |
| Supplemental packets | 515 | 514 |
| Supplemental visits | 16480 | 16448 |
| First supplemental row | 66580 | 66584 |
| End row, exclusive | 68640 | 68640 |

This is a general change in the
work distribution. The assignment
differs at 8582 of the 17160
positive visit counts. The first
difference is at T equal to 100.
It differs at 35 of the 65 full
grid boundaries. The threshold
for a nonempty supplemental packet
remains 34 visits.

## Verification

I regenerated the host coverage
and traversal checks using the
actual split. I checked the reduced
fraction independently and the
equivalent whole-grid rule, eight
packets per grid less the ceiling
of six times the grid count divided
by 65. I tested all 823680 positive
bundle sizes, covering 17127 online
visit counts and 1584 smaller
conventional cases. Maximum padding
is 47 units. The coverage test
caught eleven injected faults.

The address walk checked 52730816
hidden and projection destinations,
1687386112 panel reads and all
823680 deferred outputs of a
full launch. It detected ten
injected faults. The dirty buffer
and schedule test covered 1290813
calls and 8142980 batches, with
445564 replays and thirteen detected
faults. Bias, address, credit and
D4 tests matched the control after
path normalization.

I checked the event graph for
34, 37, 263, 264, 265, 528, 1056,
1320, 2112 and 17160 visits.
Thirty negative checks stress
missing or reordered dependencies
and cycles. At full size the
opening graph ordered 873238080
events and the closing graph
ordered 845092352. The latter
had 1481584090 dependencies and
3208164 checked reuse orders.
Neither graph had a cycle or
mismatched credits.

## Native inspection

I also built a seven-strip variant
on CUDA 13.4.92. Both variants
match all 63 device bodies in
PR 1198 byte for byte, with
1190 plain matrix instructions
and all 1936 mixes at opposite
parity. There are no frames or
spills. I chose the smaller
change first. It moves only one
packet at full size and retains
the original launch geometry.

On CUDA 12.8.93, all 63 bodies
match PR 1198 including the same
24 byte opening frame and 56
byte closing frame.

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
