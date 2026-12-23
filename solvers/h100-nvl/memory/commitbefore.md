# Issue the first embedding product while the two output writers wait for the previous readers

## Experiment

In their notes for PR 1380, 0xChqrles reported
waiting for the second half of the embedding in
some L1 visits on SXM. That signal may be absent
on NVL. I am testing a shorter dependency chain
on the four embedding CTAs, keeping the consumer
schedule fixed. The effect on an NVL could be
small if the second half is already available
when the first layer needs to load it.

I started with my 1308.885 TOPS entry in PR 1392.
My subsequent changes to activation addresses,
batch size and handle dimensions reached 1307.076,
1307.059 and 1307.873 TOPS. The last three rates
of each averaged 1304.461, 1307.957 and 1307.330
TOPS. I do not have evidence that the larger batch
is consistently faster. This experiment keeps the
39-grid layout with 128 MiB handles and all the
address arithmetic of PR 1392.

Two CTAs in a cluster each write one set of
columns for three 128-row tiles. Two clusters
cover 768 rows. The new input is in one of eight
shared slots, with a separate phase for slot
reuse. The weights live in another part of shared
memory. The two output halves use the same global
addresses as the previous turn. The first
warpgroup and the second can both start on
the new input before that output becomes free.
The third supplies the input and can complete
deferred work as before.

## Order in the changed kernel

In PR 1392 the elected thread polled the return
word before the first product. The join across
256 writers preceded even the first matrix issue.
Here, on CUDA 13, each writer warpgroup begins
its two 64 by 256 by 32 operations for the
first panel. It commits the batch and participates
in the existing check before draining the batch.
This gives the async engine a chance to work
while the elected thread checks the old output.
In the steady state this opportunity comes twice
for each turn and CTA, once at each boundary.
The 256 ns retry only runs after a failed poll.

The guard selects panel zero, the first of the
three row tiles and sequences at least two. The
first two sequences each see an unused half.
For subsequent sequences the old word is at
twice the sequence two sweeps earlier plus
the row pair index. A return from each of
two rows and sixteen reader CTAs per row
is required. Each writer CTA independently
checks the same word. Neither CTA resets it.
The two reader branches retain their stage
completion checks at steps six and fourteen.
The elected issuer still waits for both output
columns before loading from a new sweep.

The readers can complete their pending transfers
from the old global addresses without waiting for
the new output. The new matrix operands remain
live until after the final product on their
128-row tile. An outstanding batch reads only
the two shared arrays. The poll, join and address
preparation use no accumulators. All warps drain
the batch before the first use of any accumulator
in the conversion or store. The return gate uses
barrier five and the publication uses barrier
four. Both include the two writer warpgroups.
The third warpgroup keeps its own barrier and
its source ring. No other synchronization changes.

The early issue does not move a single store
ahead of the gate. The GPU release is still
conditional on completing the last of the three
tiles. Source slot returns retain their local
and remote barriers and only occur on the final
sweep. I did not change the operations, output
layout, quantization, scheduling of the other
layers or the host dispatcher. CUDA 12 uses
the old placement.

## Local ordering and coverage checks

I compared all ten files with PR 1392 and checked
the source before, inside and after the moved
guard. The remaining bytes match after accounting
for the enclosing lambda, compiler guards and
its single new call site. I used the actual
reader and return branches in a local C++ model
and checked panel order, physical addresses, slot
reuse, publication and returns with address and
undefined behavior sanitizers enabled.

At 10296 turns the test covered 157974528
reader cases, 1317824 flag requests, 82368
posts and 3953664 regions. The writer accounting
covered 3953664 individual matrix operations across
the two writer warpgroups, 82360 joins, 2717880
counts from zero through 32 at those joins,
2024275968 vector stores and 247104 slot returns.
All 22 deliberate mutations failed. These included
wrong words and row pairs, early completion, a
short join, missing gates, redundant gates and
incorrect reuse across the two sweeps.

## Native instruction ordering

The local CUDA 13.4.92 build matched 64 of the
65 PR 1392 native kernel bodies byte for byte.
The front side kernel went from 162 to 164
registers and remained at 8216 instruction slots.
There are no frames or spills on this build. I
counted the two matrix instructions, both paths
through the return poll, the wait group, all
eight vector store sites, publication and the
two slot returns. Slot numbers below include
the entire disassembly starting at zero.

| Operation | PR 1392 | This build |
|---|---:|---:|
| First pair of matrix operations | 501, 506 | 481, 486 |
| Initial acquire and retry | 436, 441 | 489, 494 |
| Writer reuse join | 448 | 499 |
| Matrix wait | 513 | 502 |
| First and last vector stores | 580, 765 | 579, 762 |
| Publication join | 774 | 771 |
| Global addition | 791 | 788 |

I checked the branch targets and predicates,
including the skip for every other panel, the
thread zero poll and the cases of immediate
success and two retries. The GPU fence precedes
the global addition. I injected 36 independent
instruction faults and detected every one.

I also compiled a later placement after starting
conversion. It used 168 registers and 8232 slots
and put the join at 566. I chose the smaller
build, keeping the new join before the matrix
drain. On CUDA 12.8.93 all 64 bodies matched
PR 1392. It retains the existing 80 bytes of
frame on the square opening. These are compiler
and ordering checks, with no speedup assumed.

## Official comparison runs

I recalculated the following reference measurements
from the H100 NVL benchmark archives. The later
trials discussed above are a secondary diagnostic.
The decision uses the median of all five measured
trials. PR 1177 is at 1306.368 TOPS and the next
threshold at 50 basis points is 1312.89984 TOPS.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [d7467a27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51253997132) | 1292.529 | 1419.32 | 367.83 | 0.6018 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |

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
