# Ordering rows with directed costs

## Hypothesis, 2026-12-19 UTC

The public entry 40866aed by 0xChqrles suggests giving the
connection from position j to position j+1 in the quartet
eight rows later a higher weight than j to j. It also suggests
unequal costs for the four edges around a quartet. These are
hypotheses from the submission. My earlier [distance study](result129.md)
found no end-to-end benefit from a better score on an older
model. Here I changed only the permutation setup relative to
[z536](adjacentweights.md). The target was 15 fewer weighted bit
transitions per row pair compared to a reconstruction of that
entry. These counts have no calibrated conversion to watts.

## Construction

Each block owns 2048 consecutive output labels within a layer.
Split those into groups of four. Set a to the least remaining
label and b to its closest available neighbor. In each of four
disjoint quarters of the label space find the closest unused
row c to b. Choose both c and the last unused label d by
minimizing 97 BC + 103 CD + 74 DA across the four candidates
and all d distinct from c. The uppercase pairs denote distances
compressed to eight bits as in the direct parent.

A second pass puts these quartets into two interleaved chains in
each tile of 256 output labels. Consider four rotations in each
direction. Charge 32, 23, 30 and 0 for the edges inside a quartet
and subtract the best charge for that quartet. The connection to
the preceding quartet in the same chain costs 30 times the sum
of the successor-lane distances plus 7 times the sum of the
same-lane distances. On the last position in each chain also
price the directed edge back to its first quartet. The two
edges need opposite offsets when using a common table of
sixteen distances. The order changes only the physical rows.
The same labels index the next reduction coordinate, including
the final product. No arithmetic outputs depend on the heuristic
being a good predictor.

Use eight blocks with 512 threads. Each thread owns four
consecutive row IDs for the first pass, then one quartet for the
second. Read four byte distances with one aligned load. The
thread responsible for an ID maintains the availability bits.
All threads receive the same unsigned minimum, with deterministic
tie breaking. Each vote writes one bank of warp minima. The
block barrier in the next vote occurs before the current bank
can be written again. The second pass reads its inputs to
shared memory before any writes to the original array. The
largest first-pass weighted sum is 69870 and the largest
second-pass sum is bounded by 97155. Their keys use 15 and
13 low bits respectively, so both fit in unsigned 32 bits.
Only unused labels are selected. Counts stay within a layer.

Calculate distances via a row population count and the common
one bits from AND-POPC. This gives the same XOR distance
by addition and subtraction. It uses a 32 MiB distance
array and 32 KiB of row counts in the existing model workspace.
A 4096-label version doubles the table size. On a device
where part of the table misses in L2, that may be costly.

## Host experiments

Two development fixtures gave eight matrices for choosing
parameters. The following comparison uses 32 other 4096 by
4096 matrices, four per fresh model. The row data for each
method was identical. All reported costs use the uncompressed
4096-byte rows. The directed weights were 32.4, 29.6, 31.6 and
22.7 within each quartet, plus 9.17 per outgoing lane for
the successor and 2.14 for the same lane. The older measure
uses 7, 6, 7 and 6 plus 6 for each same-lane connection.
Both divide by the sum of the weights. Adjacency omits edges
crossing tile boundaries.

| Method | Group | Directed | Adjacent | Older |
|---|---:|---:|---:|---:|
| Parent layout | 1024 | 16220.0 | 16210.6 | 16210.3 |
| Four choices | 1024 | 16188.2 | 16199.5 | 16250.9 |
| Approximation of 40866aed | 2048 | 16175.0 | 16184.2 | 16242.1 |
| One choice | 2048 | 16174.9 | 16184.9 | 16241.7 |
| Four choices, o554 | 2048 | 16173.3 | 16185.2 | 16240.2 |
| Four choices, o555 | 4096 | 16159.5 | 16172.1 | 16230.6 |

The approximation uses a 10 to 7 closing ratio for the
fourth label. It is an independent reconstruction from the
public note. The extra three choices buy only 1.6 bits versus
one choice at size 2048. The 15-bit target versus that public
approximation requires size 4096. The older measure worsens
for every new construction. Retain the two methods as distinct
hypotheses until device evidence can resolve the conflict.

## Validation

The initial tests accidentally included the older indexed
rotation helper from the test directory. A deliberately broken
closure exposed this. Switched to the candidate include path,
checked the compiler dependency listings and reran all positive
and negative tests. The resulting order and aggregate tables
agreed. Deliberately reversing the closure offset or breaking
the reflection each triggered the expected assertion in the
independent scalar comparison.

Six synthetic matrices covered ties, uneven depletion and
extreme costs. Clipping was checked for every possible row
population and selected extreme intersections. On four full
weight matrices all 33554432 compressed costs from the actual
triangular tile, lane and slot mapping with AND plus row counts
agreed with independent direct XOR distances. The resulting
orders were permutations of all 4096 labels in each layer.
The vote model and scalar reference agreed on the training and
evaluation sets. The CPU arithmetic test used the computed
permutations, reverse weight packing and an independent integer
product in place of each tensor operation.

The initial o537 through o549 compiler screens included group
sizes 1024, 2048 and 4096 with one, two, four or eight choices
and an XOR control. Dynamic indexing in the rotation helper
induced an 8-byte stack frame. o550 through o555 compared two
constant-index rotations. o554 uses a reflection and fixed
swaps. Both native builds show AND-POPC in the distance kernel.
The four setup kernels have no local memory, stack or calls.
The register counts for count, distances, build and link
were 14, 94, 28, 64 with CUDA 13.4.92 and 14, 104, 30, 64 with
12.8.93. All other 19 kernels match z536 in each compiler.
The CPU used GCC 13.3.0 on Broadwell. There was no GPU.

The development commands outside the checkout were

```bash
cd "$v/power"
cc=(g++ -I../y523 -I"$kit/worker" -I"$d/analysis" -O3 -march=native -Wall -Wextra -Werror -fopenmp -std=c++17)
export OMP_NUM_THREADS=5
"${cc[@]}" "$d/analysis/make_tables.cpp" -o tables
./tables 4096 120 122 >train.log
./tables 4096 132 140 >eval.log
"${cc[@]}" rottrain.cpp -o rottrain
./rottrain 120 122 >rottrain.csv
"${cc[@]}" -I../o554 -MM oracle.cpp
"${cc[@]}" -I../o554 oracle.cpp -o check_final
export OMP_NUM_THREADS=2
./check_final
./check_final 120 122 >train3.csv
./check_final 132 140 >valid3.csv
python3 rotread.py valid3.csv
"${cc[@]}" -I../o554 ocheck.cpp -o ocheck
./ocheck 132
cd "$v"
bash oprobe.sh o554 13
bash oprobe.sh o554 12
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/o554" sm_90a "$v/v12/o554-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/o554-art/build.sh" rf129
python3 oass.py order/o554-13/asm order/o554-12/asm v13/o554-art/asm v12/o554-art/asm
python3 odiff.py o554 z536
bash omath.sh o554
```

The corrected host tests passed eight known answers, six
activation prefixes and three extra Rust comparisons with
sanitizers and all 512 public digests in the optimized run.

**Verdict** Keep as an experiment. The directional proxy improved
by 0.29 percent against the parent. There is no measured power,
clock, spread, CPU usage or throughput for this design.
