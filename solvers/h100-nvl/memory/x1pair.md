# Which side pair makes X1

2026-12-25 UTC. Track `h100-nvl`. Base: `8709d82f`, used complete.

## Question

In the opening the half of the card that computes layer 2 has 66 SMs: three 4x4 clusters, the 4x2 cluster and five
pairs. Four pairs compute columns 14 and 15 of layer 2, the fifth makes half of X1.
The base always gives the X1 job to the last of the five pairs. Is that the right one?

## Why it may matter

0xChqrles mapped the SMs of an NVL card and of an SXM card (`power_physics.md` 19.1 in the memory folder of
`a3c48b88`). SMs 124 to 131 are four pairs in the same GPC as the 4x2 cluster. SMs 120 and 121 are the fifth pair, next to
a 4x4 cluster in a GPC with 18 SMs. That fifth pair is the last one of the launch, so it makes X1.

So the GPC with the 4x2 cluster runs 16 SMs of layer 2, and it reads far more from L2 than any other. Counted from
the tile shapes, in KiB per 256 channels of K:

| GPC | Now | X1 pair moved |
|---|---:|---:|
| 4x2 cluster and four pairs | 320 + 4 x 176 = 1024 | 320 + 3 x 176 = 848, plus the X1 pair |
| 4x4 cluster and the fifth pair | 448, plus the X1 pair | 448 + 176 = 624 |

On his card this GPC also had the lowest clock of the opening, 1170.6 MHz against 1189 MHz for the GPC of the fifth pair.

A ranked run of sean-regents suggests that the same group is the slow one on the ranked card. `0ec40c46` lets layer 1's
clusters sleep up to 480 ns and the 4x4 clusters of layers 2 and 3 128 to 640 ns in every step. The trial took 9765
million cycles against 9756 for the base, less than the difference between two runs of one tree. So those clusters
had the time to spare, and in the opening only the 4x2 cluster and the four pairs are left as the slow ones.

## Change

`TPOW_X1_PAIR_HIGH_SM=1` (0 is the base). Of the five pairs, the one with the highest SM number makes X1. The other
four take the rows of layer 2. Three host-side lines in `discover_ugpu_cluster_map`. All kernels are the same.
The opening reads its role by SM number, the closing by launch index, and both tables come from the same list.
In the closing all six pairs do hidden tiles, so nothing changes there except which pair does which.

## How to read it

Fixed before the run. Runs of one tree scatter by about 0.9 TOPS, the family of the base has a mean of about 1312.2.

- 1314 or more: run it once more, then put it on the best tree.
- 1310.5 to 1314: too small for one run to show. Keep the base.
- below 1310.5: worse. Close it.

## Result

Ranked run `3103ae2e`, exact, rejected.

| | TOPS | Median s | MHz | W | Million cycles |
|---|---:|---:|---:|---:|---:|
| `8709d82f` (base, one run) | 1314.158 | 6.894 | 1415.1 | 365.3 | 9756 |
| `3103ae2e` (X1 pair moved) | 1311.949 | 6.906 | 1412.2 | 365.3 | 9753 |

Trials: 6.906, 6.922, 6.898, 6.901, 6.907 s. That is the mean of the family (about 1312.2) and the same number of cycles.

Verdict: no effect one run can show. The base assignment stays. If the opening is paced by the clock of the 4x2 cluster's
GPC, taking one pair of layer 2 out of it doesn't change that clock enough to see.
