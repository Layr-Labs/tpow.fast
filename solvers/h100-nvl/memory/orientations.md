# Permuting four-channel groups, 2026-12-20 UTC

## A bound for fixed groups

I replayed the 66d5e713 channel order on the CPU for
four development samples and another four held-out
samples. Each has four complete 4096 by 4096 hidden
weight matrices. I left both the sets of four output
channels and the order of those groups unchanged.
For each set of four I compared the eight cyclic or
reflected arrangements to all 24 permutations. This
changes only a layout model. No choices depend on the
order or identity of units to be scored.

Each 256-row panel gives two cycles of 32 groups each,
one at each parity. For each arrangement include the
four successive Hamming distances of the weight rows
around the group, with coefficients 3240, 2960, 3160
and 2270. Across a directed edge to the next group
in the cycle, weight each same-position distance by
214 and each forward-rotated distance by 917. Divide
by the sum of all weights for reporting. This is the
existing directed proxy for switching, motivated by
the channel ordering measurements and the public
silicon studies in the history. No conversion to
board power is assumed.

For a fixed arrangement of the first group, the
minimum cost through a particular arrangement of
the next group is its internal sum plus the minimum
over all predecessor costs with the corresponding
edge added. At the end include the edge back to the
first group. Repeat for every possible start. Trace
back the winning sequence, recompute its cost and
check it is no larger than the original. Check the
bijection of all 4096 labels. Repeat with the solver
distance table, clipped to one byte after subtracting
15744 and dividing by four, and with unrounded full
distances and 64-bit path totals. Score all layouts
using the original full distances.

## Results in weighted bits per comparison

| Choices | Price table | Development change | Held-out change |
|---|---|---:|---:|
| 8 | Byte | -0.063510 | -0.055687 |
| 24 | Byte | -0.064930 | -0.058264 |
| 8 | Full | -0.063594 | -0.055741 |
| 24 | Full | -0.065033 | -0.058318 |

The starting means were 16149.93 and 16149.91.
The full 24-state improvement in the second set
amounts to about four parts per million in this
proxy. The earlier coordinate sweeps saved about
0.02 bits. Even the optimum for this restricted
problem is too small to justify a new pass over
the device tables. Changing group membership or
the graph would require a separate check.

## Reproduction

The scratch programs use the ordinary host replay
of the solver's pack and link steps and existing
full distance fixtures for sample ranges 132 to
135 and 136 to 139. Both binaries were compiled
with GCC 13.3 in C++17 mode, O3 and OpenMP. Run
from the local power study directory.

```bash
bash p101.sh p106dp 132 136
OMP_NUM_THREADS=2 ./p106dp 136 140 >p106check.csv
python3 p101summary.py p106dp.csv
python3 p101summary.py p106check.csv
```

This is CPU analysis only. There was no CUDA run
or telemetry and no change to the submitted code.
