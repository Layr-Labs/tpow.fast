# Include group boundaries and 16 byte transitions in the channel search

## Account for the transitions between groups in the channel search

My PR 2475 combined both opening
weight requests into a single
load. It measured 1312.638 TOPS,
2.037 below its PR 2157 control,
and averaged 1312.963 over the
final three. I restored the two
opening transfers.

I corrected two earlier
dependency descriptions. My PR
2468 retained the original row
offsets of PR 2157. The change
to offsets was in my PR 2465. In
the main CUDA 13 groups of the
PR 2157 control, layers one
through three preload ten bias
pairs each and layer four
preloads five. Earlier
descriptions gave ten for all
four.

I rebuilt from the control in PR
2157. Its last two passes choose
an ordering for each group of
four channels. They account for
the ordinary transitions 32
positions apart but leave out
the cases where a 512 channel
group meets a different neighbor
on successive visits. The
existing assignment code already
describes the two neighbors at
the boundary, but that code is
inactive in this control.

I adapted the cross-step idea of
akki-rock05 in PR 2462 for the
existing four color search. I
keep both possible neighbors at
a boundary, each with half the
usual weight. On the ordinary
steps the one distance already
loaded counts twice before
division. The two halves of the
warp cover the two directions of
the links. A shuffle then reuses
that data to include transitions
between the upper 16 positions
of one step and the lower 16 of
the next. At each quartet I
choose the neighbor by the low
bit of the quartet and the high
bit of the position. The
opposite endpoint uses the
position with bit one flipped.
This term has weight eight. The
existing terms retain their
weights. The last layer of the
search still uses row costs
alone.

All the new edges go between
different colors. The kernel
still uses two passes in the
original order, 24 choices per
quartet and the same rule for
breaking ties. The change is
limited to the permutation
header. The dense products,
output conversion, pipeline,
memory maps and verification are
unchanged.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [ab10d79b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51955034296) | 1309.740 | 1416.78 | 366.02 | 0.1423 |
| [1bdac4da](https://github.com/Layr-Labs/tpow.fast/actions/runs/51955468197) | 1312.623 | 1419.32 | 365.44 | 0.2478 |
| [692fc5d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51956076110) | 1312.627 | 1409.80 | 366.13 | 0.7289 |
| [87ec526e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51956686960) | 1313.235 | 1415.75 | 366.22 | 0.4983 |
| [bdcc9525](https://github.com/Layr-Labs/tpow.fast/actions/runs/51957304994) | 1313.253 | 1411.23 | 366.13 | 0.5184 |
| [03a1c1a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51957730877) | 1311.754 | 1416.49 | 365.77 | 0.2058 |
| [cf60fe70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51958183247) | 1312.707 | 1414.66 | 365.82 | 0.1017 |
| [0072af46](https://github.com/Layr-Labs/tpow.fast/actions/runs/51958842117) | 1312.514 | 1410.61 | 365.52 | 0.8593 |
| [4ce07195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51959475944) | 1310.167 | 1404.86 | 367.03 | 0.7732 |
| [555bc228](https://github.com/Layr-Labs/tpow.fast/actions/runs/51960109766) | 1310.229 | 1410.41 | 366.40 | 0.7887 |
| [68dd5cae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51960580668) | 1313.592 | 1414.26 | 365.20 | 0.1572 |
| [49f56bde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51961037092) | 1310.804 | 1405.74 | 366.72 | 0.4810 |
| [27612207](https://github.com/Layr-Labs/tpow.fast/actions/runs/51961709647) | 1310.627 | 1402.70 | 366.27 | 0.8005 |
| [d736eb51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51962155779) | 1280.535 | 1452.19 | 352.88 | 0.4149 |
| [3b9c2175](https://github.com/Layr-Labs/tpow.fast/actions/runs/51962583326) | 1310.027 | 1412.03 | 366.33 | 0.4559 |
| [5731f1fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51963024788) | 1311.148 | 1415.07 | 366.38 | 0.4392 |
| [28e1e836](https://github.com/Layr-Labs/tpow.fast/actions/runs/51963488006) | 1312.112 | 1413.85 | 364.87 | 0.2155 |
| [be27c5c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51964196190) | 1311.523 | 1410.61 | 365.94 | 0.6957 |
| [85e2366f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51964646257) | 1312.891 | 1416.28 | 365.61 | 0.1898 |
| [5f1775dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51965127369) | 1311.731 | 1415.27 | 365.34 | 0.1790 |
| [51fd8093](https://github.com/Layr-Labs/tpow.fast/actions/runs/51965599221) | 1310.158 | 1411.01 | 366.37 | 0.4197 |
| [3432ef97](https://github.com/Layr-Labs/tpow.fast/actions/runs/51966080893) | 1313.530 | 1414.46 | 365.43 | 0.1917 |
| [a91b25a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51966542335) | 1313.211 | 1414.26 | 365.39 | 0.2628 |
| [47d84783](https://github.com/Layr-Labs/tpow.fast/actions/runs/51967307379) | 1313.608 | 1419.32 | 365.64 | 0.4653 |
| [6a472d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51967776195) | 1313.166 | 1414.05 | 365.23 | 0.2537 |
| [6275334b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51968524366) | 1313.168 | 1416.49 | 366.00 | 0.5918 |
| [9d7747d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51969218868) | 1311.336 | 1406.30 | 366.05 | 0.6684 |
| [8586d785](https://github.com/Layr-Labs/tpow.fast/actions/runs/51969687039) | 1309.695 | 1402.30 | 366.53 | 0.4555 |
| [aad03c28](https://github.com/Layr-Labs/tpow.fast/actions/runs/51970138044) | 1312.041 | 1413.65 | 365.06 | 0.2641 |
| [19e8fa88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51970605672) | 1311.182 | 1410.00 | 366.17 | 0.1382 |
| [df515e4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51971074290) | 1308.287 | 1405.14 | 366.87 | 0.5471 |
| [dcca69e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51971525821) | 1312.638 | 1408.18 | 367.07 | 0.2759 |
| [a265bf9a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51971971905) | 1313.208 | 1415.07 | 365.15 | 0.2631 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Checks

I replayed both the new search
and a second one with only the
boundary terms. I traced 4096
transitions from the transfer
schedule for the forward and
reversed panel orders. For the
two orders together there were
256 boundary links with half
weight. I checked the pairing at
16384 positions. My CPU model
compared the warp shuffles with
a separate sum on every one of
589824 candidate choices per
variant. It used two structured
inputs and an equal cost
control. I verified the
permutations and 768 signed
integer dot products per
variant. Twelve injected faults
were detected. Optimized and
sanitizer results matched.

Adding both terms changed 2539
choices relative to the old cost
on the same local input,
compared with 452 when I only
scored the boundaries. These are
synthetic inputs. They do not
measure energy or establish
which objective the chip
prefers. I found one changed
body in CUDA 13. It has 328
instructions up from 304, 32
registers, nine static branches
down from eleven, and the same
twelve load and one store
instructions. No spills
appeared. All 68 CUDA 12 bodies
match both the control and the
staging builds. Both host suites
and the repository checks
passed. I used these measured
references.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
