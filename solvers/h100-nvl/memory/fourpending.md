# Carry four projection pairs per lane into the next regular L4 step

## Evidence

My control is the eight aligned
pages of PR 1502 with the host
scheduling from PR 1483. PR 1510
and PR 1511 used identical solver
files and the two medians averaged
1310.327 TOPS.

In PR 1517 I sent the next step
one before adding the projection.
That lost 8.628 TOPS against the
same control. In PR 1523 I split
the returns and moved the sender.
The gain of 0.162 was smaller
than the difference between the
two controls.

I am testing a different way to
empty the end of the visit.
In PR 1583 toufic0710 moved
all eight paired projections of
the third group after step zero
of the next visit. That option
packs sixteen words into twelve,
restores signs and writes all
eight immediately on the final
visit. Its submission also had a
split input mode. The median of
1309.347 does not identify which
mode ran on the ranked worker.

This version fixes the choice
and gives each of the three
groups four pairs to move. The
trade is fewer reductions before
the next step against extra bias
reads during the final product.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [65b80525](https://github.com/Layr-Labs/tpow.fast/actions/runs/51378168763) | 1301.699 | 1418.51 | 368.01 | 0.2451 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [268ff860](https://github.com/Layr-Labs/tpow.fast/actions/runs/51395593646) | 1309.376 | 1411.82 | 366.70 | 0.2077 |
| [488979a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51426104132) | 1309.347 | 1414.05 | 366.48 | 0.3732 |
| [ffce813b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429039359) | 1310.405 | 1412.84 | 366.91 | 0.2471 |
| [60efeeb9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429723048) | 1305.435 | 1402.09 | 367.63 | 0.6037 |
| [97d1f8b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51430521800) | 1310.024 | 1416.37 | 365.46 | 0.3117 |
| [4d5c2fdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431189260) | 1309.167 | 1416.49 | 365.98 | 0.2313 |

## Schedule

Only tpow_solver.cu differs.
The change applies to the square
online groups with direct partial
sums and CUDA 13. The activation
and weight transfers keep their
senders. After the head product
and the original release, lanes
add the first four pairs as before
and copy the last four intact into
eight registers. This applies to
all three groups of 128 threads.

Once step zero of a later visit
has committed the eight matrix
instructions, issue the four
stored additions for the previous
visit before waiting for that
step. The first visit has no
such additions. Drain the final
four after the loop if the visit
count was positive. The digest
waits for the entire close.

The row in words starts at
6144 times the sum of four times
the old visit and the cluster
row. The warp adds 512 per warp,
the lane adds twice its index,
and pair j adds 64 times j.
There is no circular addressing.
A complete run issues the same
eight additions per lane per
visit. The output is a sum across
16 columns. Even terms lie in
[212992, 8568832] so their sum
is at most 137101312. It cannot
carry into the next word. Each
64 bit addition therefore gives
the same two 32 bit sums in any
order.

## Register use

Keeping six bias pairs between
visits as well as four projection
pairs spilled. I dropped this
variant. Here the six bias pairs
are read in each visit during
the last hidden product. There
are 32 bias loads of 64 bits,
six before its wait and 26 later.

I compiled the following versions
with a separate drain on exit.
Slots are for the square closing
kernel. Each row uses 168 registers
without spills.

| Pairs held | Bias pairs kept across visits | Slots |
|---:|---:|---:|
| 0 | 6 | 3952 |
| 2 | 4 | 3992 |
| 3 | 3 | 4000 |
| 4 | 2 | 4000 |
| 4 | 0 | 3984 |

The last row has the smallest
increase. Slots alone do not tell
us which order wins.

## Verification

I extracted the row, capture,
address, flush and exit logic
into a host model with address
and undefined behavior sanitizers.
Short tests use all 384 threads,
four rows and sixteen columns.
They include zero, one and two
visits and the boundaries at
eight and 32. The 9988 visit
test checks both ends of all
twelve warps on one column.
I also ran an ordinary group
with no carry.

There were 3760512 thread visits,
15435264 immediate additions,
14648832 delayed additions and
1400832 complete two-word sums
checked against separate high
and low word sums. Each tested
variant detected all 16 injected
errors, including skipping the
final drain.

I traced the compiled bias reads,
128 multiplies, 96 permutations,
16 starting values and eight
matrix instructions. A separate
test covers movement to the eight
saved registers, skip conditions,
addresses, the branch to the next
pair of steps, all twelve static
paired reductions
and the exit. The two checks
detected 282 and 144 instruction
removals respectively.

On CUDA 13.4.92, 63 of 64 kernel
bodies match PR 1510. The image
has 1158 plain matrix instructions
and opposite input parity on all
1936 conversion multiplies. CUDA
12.8.93 matches in all 64 bodies.
I repeated the opening reader,
writer and credit checks and the
test of 9216 first input transfers.

## Decision

Compare the five rates with both
controls. The extra reads and
the carried words could erase the
time saved on the output path.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
