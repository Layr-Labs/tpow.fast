# A separate embedding with four-row readers

## Hypothesis before changes, 2026-12-18

The first product comparison in [frontier.md](frontier.md)
used two-row clusters and the first product in
[mixed.md](mixed.md) uses at most four of the seven
main clusters as four-row readers. The separate
embedding in the portable fallback allows all seven
on a board with sixteen-block clusters.

With a separate kernel, returning from 138 to 128
iterations on the large groups removes about 500,000
cycles at a cost of the separate embedding and
increased traffic on the input. The relative value
of avoiding 792 MiB of intermediate storage depends
on clock frequency. In the first official result for
the cooperative product the gain over the original
worker disappeared. The differences among the
[burst and steady rates](frequency.md) warrant
measuring both on the new first layer as well.

Use a separate kernel on all 132 SMs for the
embedding and vary the reader geometry and phase.
Compare the original and new cooperative kernels
and time both operations together, checking all
bytes of the two operations' combined output
before measuring. Record the sustained rates,
and sample the time near the start of execution.
Aim for 1.5% in this layer or about 0.4% overall.
Do not change any power or clock settings.
Use disposable random matrices, one public input
descriptor for the test and the same arithmetic
as in the worker. All instrumentation stays outside
the solver.

### Smaller groups of inputs

A complete intermediate need not be resident for
the entire launch. Try restarting after 16, 8 and
4 iterations. Four iterations need 33 tiles, 6,336
rows, so they write 24.75 MiB. The embedding uses a
whole number of 128-row chunks. Round its local row
count up and ignore any surplus before the next
iteration. At 4 steps the last 64 rows in each
embedding are discarded. Keep all output row indices
absolute and leave even and odd tile addressing intact
when the starting row is an odd multiple of 192.
At 8 steps 99 input pairs' worth of tasks do not
divide 66 exactly. Reduce the number of active pairs
as one control. Test a high retention hint on the
temporary stores. The diagnostic with repeated
addresses gained 5.73% in [frontier.md](frontier.md).
Look for about one third of that after launch and
startup costs.

### Exact-size embedding

Four steps contain 33 groups of 192 rows. Give
each group four blocks, one quarter of W0 per block,
and all 132 SMs get one block. Let each thread
generate one SHA block locally and use the same
weights for three sets of 64 rows. This duplicates
the expansion four times but needs no cluster
handoff. It replaces 50 pairs, the padded rows and
the partial wave. Compare 4 and 8 steps, and 128
as a control, looking for a reduction of 0.3 to
0.5% in this layer. Also test a CTA without paired
launch constraints on the 4-step case.
Map contiguous blocks to either the same 192 rows
or the same output columns. Before testing check
all input and output indices and the swizzled shared
addresses for the 192-row kernel.

### Embedding within each cluster

The 192-row grouping suggests another schedule.
In each normal sixteen-block cluster, generate four
sets of 192 rows across four blocks per set.
Have the same sixteen blocks perform four 4 by 4
products on just those rows. This needs 3 MiB between
the operations per cluster, with 21 MiB in total.
There is no inter-cluster dependency. Each cluster
owns four tile rows for each of 32 steps, and the
twenty-block side stream of the cooperative worker
still covers 160 independent tiles. Try moving the
column groups in unison and out of phase. Use the
ordinary 16-block launch, without cooperative launch
or global atomics. Vary activation retention and
the roles used to generate the rows.

This removes the dedicated input blocks, reduces
138 to 128 iterations in the large groups, and
has startup cost within each group. At 50,000 cycles
per iteration the saving allows about 15,625 cycles
for one embedding and restart every four iterations.
The load of 64 KiB of embedding weights on each block
and additional 12.5% of hidden weight panels could
negate this. Compare against the original and the
separate embedding for all 202,752 rows. Use the
asynchronous proxy fence at both ownership changes,
a cluster barrier before consuming the inputs,
and invalidate finished barriers before recycling
shared storage. Check coverage on the host first.

The first in-cluster builds zk0 and zk1 showed
24-byte spills. zk2 had 60 bytes of spill stores.
In the first build three 64-bit addresses went to
local memory together. Prevent the compiler carrying
these between iterations by reading thread and
block indices at the phase boundary. Compare a
loop over the embedding bias with unrolling.
Preload fewer hidden bias pairs to stay within
the 168-register limit per thread.

### Two rows per cluster

Eight initial variants now compile without spills.
Repeat the same protocol with two by eight clusters.
Each participant generates 512 channels, sharing
each set of 192 rows across eight participants.
The input storage requirement halves and each
cluster now hands off its rows after two iterations.
That doubles the cost of generating X0 and setting
up barriers. Look for an improvement by reducing
the 21 MiB input working set to 10.5 MiB. Verify
that the K rotation reuses exactly the two resident
activation panels at each turn.

### Host and build checks

```sh
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check33.cpp -o check33 && ./check33
g++ -std=c++17 -Wall -Wextra -O2 -I "$src" checkcluster33.cpp -o checkcluster33 && ./checkcluster33
```

The first check used the scheduling fragment of zi2
and the address functions in wire_layout.h. It checked
all 768 shared vectors in a block and all generated
16-byte vectors for both assignments of 4, 8, 16 and
128 steps, including the correspondence to the input
of the next product. Each of the eight cases covered
the entire 16,896-tile output exactly once. The second
check extracted the block, tile and iteration functions
from twenty cluster-local builds, including the one
later excluded for spills. All 14,336 main output tiles
were visited once in each case. Each group in the
four-row case generated every input counter four times,
each in the two-row case eight times. The checks include
partner rows and columns, bias parity, and a match of
the resident panel indices at all 672 and 224 skipped
transfers, respectively, in a pass over the seven groups.

The unroll-four version zm5 still incurred 80 bytes
of stores and 160 of reloads. Exclude zm5. All 40
tested shared objects reported zero spills with no
C751 warnings in the 13.4.92 build. The surviving
cluster-local builds used 160 to 167 registers per
thread in the main kernel. The zi files were first
built with reused temporary build names, then moved
to a distinct name and the earlier study's objects
restored and checked against the saved manifest.
The test wrapper selected the sources and objects
by the distinct names below. Source assets and binaries
remain outside the solver.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -Xptxas=-v --cudart shared rv33.cu -L "$root/lib" -ldl -o "$tmp/bin134/rv33"
```

### Hardware and fresh control

H100 NVL at the provider default of 310 W, Intel Xeon
Platinum 8452Y, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. The standard AMX path was active.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q33ctl | orig | 2 | 1057.258 | 63.29 | 1.97 | 1042.5 | 308.36 | 41 | 0x4 | 1.7406 | +0.000 | 0.000 |


The device checks use the same event graph diagnostic
as in firststrips.md. The new rv33 version also changes
the input descriptor on the eight additional comparisons
in VERIFY mode. The first is the final 12,672 units
of the valid domain and the second begins at zero.
Each test uses random new weight and bias words.
The initial comparisons used the original fixed PRG
descriptor. Scope is limited to the first two matrix
products and their conversions. There is no host
suffix or waiting worker in the device experiments.

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=9175 timeout -k2 58 /workspace/scope/rv33 1 8 0 ua0_0124563_8_0 rb0_0124563_8_0 zi0_0124563_8_0 zi1_0124563_8_0 zi2_0124563_8_0 zi3_0124563_8_0 zi4_0124563_8_0 zi5_0124563_8_0 zi6_0124563_8_0 zi7_0124563_8_0 zi8_0124563_8_0 zi9_0124563_8_0 zj0_0124563_8_0 zj1_0124563_8_0 zj2_0124563_8_0 zj3_0124563_8_0 zj4_0124563_8_0 zj5_0124563_8_0 zj6_0124563_8_0 zj7_0124563_8_0 zj8_0124563_8_0 zl0_0124563_8_0 zl1_0124563_8_0 zl2_0124563_8_0 zl3_0124563_8_0 zl4_0124563_8_0 zl5_0124563_8_0 zl6_0124563_8_0 zl7_0124563_8_0 zm0_0124563_8_0 zm1_0124563_8_0 zm2_0124563_8_0 zm3_0124563_8_0 zm4_0124563_8_0 zm6_0124563_8_0 zm7_0124563_8_0 zm8_0124563_8_0 zm9_0124563_8_0 zm10_0124563_8_0 zm11_0124563_8_0
VERIFY=1 RAND=1287 timeout -k2 74 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rv33 1 1 0 ua0_0124563_8_0 rb0_0124563_8_0 zi0_0124563_8_0 zi2_0124563_8_0 zi3_0124563_8_0 zi5_0124563_8_0 zi7_0124563_8_0 zj1_0124563_8_0 zj4_0124563_8_0 zj5_0124563_8_0 zl0_0124563_8_0 zl3_0124563_8_0 zm3_0124563_8_0 zm7_0124563_8_0 zm8_0124563_8_0
```

The layout scan chose 0124563. All 40 checksums were
`8700b9b0ca96b354`. All 39 candidates also matched
the 830,472,192 output bytes of the control on each
of the eight new inputs. The fifteen checksums in
the final command were `4fbd24c4b6a4f5fd`. All bytes
on the additional input agreed and the memory checker
reported zero errors.

### Variants

* ua0 is the cooperative product from mixed.md.
  rb0 is the preceding two-row cooperative control
  used in firststrips.md. All launch the same
  twenty-block side work when using the cooperative
  product or the in-cluster product.
* zi0 and zi1 use the separate embedding followed
  by the two-row product with K increments of 8
  and 12 panels. zi2 uses the separate embedding
  and a four-row reader. zi3 through zi9 shorten
  its iterations per launch to 16, 8, 8, 4, 4, 4,
  and 8. zi5 uses 50 pairs. zi7 and zi9 use
  evict-last for intermediate stores and zi8 uses
  normal priority.
* zj0 through zj4 use 192 rows per embedding block
  with four steps. zj0 launches blocks in pairs,
  the remainder as separate blocks. zj3 and zj4
  cover all 33 groups with one column quarter
  first. zj2 and zj4 use evict-last intermediate
  stores. zj5 through zj7 extend zj1 to 8, 16 and
  128 steps. zj8 changes the embedding weight hint
  from 0x14f to 0x12f in the upper 12 bits.
* zl0 through zl7 are in-cluster variants. Each
  pays for only one kernel launch of 112 main
  blocks. Additional group flags appear below.
  The four rows per group cover all columns in
  four visits. In zm7 through zm11 two rows cover
  all columns in two visits. Input stores and reads
  use S for streaming or early eviction, N for
  normal and L for late eviction. Rotation adds
  the cluster number to each iteration's output
  column group. Phase is in K panels per cluster.
  RC exchanges the two indices within each
  embedding group. Pre is the count of hidden
  bias pairs prefetched. In the last column E
  recomputes block and thread indices in embedding,
  H in the hidden layer, B materializes its embedding
  bias pointer locally. zl6 alone allows unrolling
  across bias rows.

| Version | Rows | In store / read | Rotation | Phase | RC | Pre | Recomputed |
|---|---:|---|---|---:|---|---:|---|
| zl0 | 4 | S / S | no | 0 | no | 2 | EH |
| zl1 | 4 | S / S | no | 0 | no | 0 | EH |
| zl2 | 4 | S / S | yes | 4 | no | 2 | EH |
| zl3 | 4 | S / S | yes | 8 | yes | 2 | EH |
| zl4 | 4 | S / S | no | 0 | no | 2 | E |
| zl5 | 4 | S / S | no | 0 | no | 0 | EB |
| zl6 | 4 | S / S | yes | 0 | no | 0 | EHB |
| zl7 | 4 | S / S | no | 0 | no | 0 | B |
| zm0 | 4 | S / L | no | 0 | no | 2 | EH |
| zm1 | 4 | L / L | no | 0 | no | 2 | EH |
| zm2 | 4 | L / S | no | 0 | no | 2 | EH |
| zm3 | 4 | L / L | yes | 8 | no | 2 | EH |
| zm4 | 4 | L / L | yes | 12 | yes | 2 | EH |
| zm6 | 4 | S / N | yes | 0 | no | 2 | EH |
| zm7 | 2 | S / S | yes | 8 | yes | 2 | EH |
| zm8 | 2 | L / L | yes | 8 | yes | 2 | EH |
| zm9 | 2 | L / L | yes | 12 | no | 2 | EH |
| zm10 | 2 | S / S | yes | 0 | no | 2 | EH |
| zm11 | 2 | S / S | no | 0 | no | 2 | EH |

### Combined embedding and first product

Each rate counts 202,752 rows times 4,096 columns
times 4,160 terms times two. These are diagnostic
kernel rates and percentages of the 1,670.5 TOPS
reference, with the full spread relative to the
median. Change compares the sums of rates for
successive paired rounds against ua0, then takes
the mean. SE is the population standard deviation
across pairs divided by the square root of the
pair count. A shuffled sequence and its reverse
use the same inputs. Discard two conditioning
rounds. Sensor totals include device setup and
conditioning. No CPU usage measurement applies
to these individual kernel rates.

`RAND=8366 timeout -k3 94 /workspace/scope/rd11 15 16 0 ua0_0124563_8_0 rb0_0124563_8_0 zi0_0124563_8_0 zi1_0124563_8_0 zi2_0124563_8_0 zi3_0124563_8_0 zi4_0124563_8_0 zi5_0124563_8_0 zi6_0124563_8_0 zi7_0124563_8_0 zi8_0124563_8_0 zi9_0124563_8_0 zj0_0124563_8_0 zj1_0124563_8_0 zj2_0124563_8_0 zj3_0124563_8_0 zj4_0124563_8_0 zj5_0124563_8_0 zj6_0124563_8_0 zj7_0124563_8_0 zj8_0124563_8_0 zl0_0124563_8_0 zl1_0124563_8_0 zl2_0124563_8_0 zl3_0124563_8_0 zl4_0124563_8_0 zl5_0124563_8_0 zl6_0124563_8_0 zl7_0124563_8_0 zm0_0124563_8_0 zm1_0124563_8_0 zm2_0124563_8_0 zm3_0124563_8_0 zm4_0124563_8_0 zm6_0124563_8_0 zm7_0124563_8_0 zm8_0124563_8_0 zm9_0124563_8_0 zm10_0124563_8_0 zm11_0124563_8_0`

386 sensor samples for the job, median 1065.0 MHz, median 308.19 W, maximum 51.0 °C, mask 0x5. Checksum `c981d9faa6ad3d69`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 1014.41 | 60.72 | 7.94 | +0.000 | 0.000 |
| 1 | rb0_0124563_8_0 | 1012.62 | 60.62 | 6.83 | -0.456 | 0.460 |
| 1 | zi0_0124563_8_0 | 1010.56 | 60.49 | 7.39 | -0.742 | 0.695 |
| 1 | zi1_0124563_8_0 | 1008.31 | 60.36 | 3.88 | -0.627 | 0.506 |
| 1 | zi2_0124563_8_0 | 1017.36 | 60.90 | 4.49 | -0.039 | 0.526 |
| 1 | zi3_0124563_8_0 | 1009.41 | 60.43 | 6.22 | -0.424 | 0.523 |
| 1 | zi4_0124563_8_0 | 998.75 | 59.79 | 7.09 | -1.806 | 0.207 |
| 1 | zi5_0124563_8_0 | 1000.00 | 59.86 | 4.34 | -1.689 | 0.443 |
| 1 | zi6_0124563_8_0 | 974.20 | 58.32 | 4.98 | -3.868 | 0.434 |
| 1 | zi7_0124563_8_0 | 979.13 | 58.61 | 3.99 | -3.636 | 0.309 |
| 1 | zi8_0124563_8_0 | 982.86 | 58.84 | 5.13 | -3.533 | 0.460 |
| 1 | zi9_0124563_8_0 | 987.05 | 59.09 | 6.18 | -2.619 | 0.488 |
| 1 | zj0_0124563_8_0 | 984.22 | 58.92 | 6.07 | -2.975 | 0.422 |
| 1 | zj1_0124563_8_0 | 984.55 | 58.94 | 5.79 | -2.979 | 0.481 |
| 1 | zj2_0124563_8_0 | 972.14 | 58.19 | 5.11 | -4.272 | 0.522 |
| 1 | zj3_0124563_8_0 | 978.07 | 58.55 | 5.88 | -3.366 | 0.323 |
| 1 | zj4_0124563_8_0 | 984.62 | 58.94 | 4.87 | -3.229 | 0.485 |
| 1 | zj5_0124563_8_0 | 1005.65 | 60.20 | 5.53 | -1.523 | 0.550 |
| 1 | zj6_0124563_8_0 | 999.65 | 59.84 | 5.75 | -1.472 | 0.445 |
| 1 | zj7_0124563_8_0 | 999.36 | 59.82 | 4.35 | -1.637 | 0.344 |
| 1 | zj8_0124563_8_0 | 969.45 | 58.03 | 6.20 | -3.870 | 0.533 |
| 1 | zl0_0124563_8_0 | 969.87 | 58.06 | 6.08 | -4.474 | 0.527 |
| 1 | zl1_0124563_8_0 | 976.90 | 58.48 | 5.56 | -3.579 | 0.319 |
| 1 | zl2_0124563_8_0 | 950.71 | 56.91 | 6.03 | -6.185 | 0.496 |
| 1 | zl3_0124563_8_0 | 946.75 | 56.67 | 7.80 | -6.381 | 0.392 |
| 1 | zl4_0124563_8_0 | 969.33 | 58.03 | 5.85 | -4.593 | 0.416 |
| 1 | zl5_0124563_8_0 | 968.76 | 57.99 | 5.23 | -4.078 | 0.406 |
| 1 | zl6_0124563_8_0 | 959.39 | 57.43 | 5.72 | -5.430 | 0.159 |
| 1 | zl7_0124563_8_0 | 968.73 | 57.99 | 4.90 | -4.488 | 0.496 |
| 1 | zm0_0124563_8_0 | 971.44 | 58.15 | 4.69 | -4.444 | 0.400 |
| 1 | zm1_0124563_8_0 | 969.43 | 58.03 | 6.37 | -4.196 | 0.400 |
| 1 | zm2_0124563_8_0 | 968.30 | 57.96 | 6.37 | -4.836 | 0.327 |
| 1 | zm3_0124563_8_0 | 949.27 | 56.83 | 5.82 | -6.439 | 0.373 |
| 1 | zm4_0124563_8_0 | 943.55 | 56.48 | 6.26 | -7.021 | 0.351 |
| 1 | zm6_0124563_8_0 | 945.24 | 56.58 | 5.61 | -6.475 | 0.419 |
| 1 | zm7_0124563_8_0 | 959.49 | 57.44 | 6.00 | -5.471 | 0.347 |
| 1 | zm8_0124563_8_0 | 955.49 | 57.20 | 6.01 | -5.794 | 0.548 |
| 1 | zm9_0124563_8_0 | 969.75 | 58.05 | 5.74 | -5.053 | 0.291 |
| 1 | zm10_0124563_8_0 | 966.41 | 57.85 | 5.70 | -5.098 | 0.250 |
| 1 | zm11_0124563_8_0 | 958.32 | 57.37 | 4.34 | -5.880 | 0.369 |


The closest result from the local generation and
consumption scheme was zl1, 3.579% behind, SE
0.319. The 192-row variants with independent
embedding also trailed the reference. The separate
full embedding zi2 had a slightly higher median
but a difference of −0.039% in paired rates.
Select ua0, rb0, zi0 and zi2 to compare the way
the launches interact.

### Burst and sustained comparisons

In rv33 the first timed round in every set of six
follows 575 ms of idle. Use 24 sets, rotating
the order by one each set and shuffling after
four sets. Reverse the order in round one, then
return to the same order used in round zero
for rounds two through five. All four entries
visit the first position after idle six times.
Sampling includes the intervals of idle here.
In this test the paired statistic covers adjacent
rounds, which do not all have reversed order.

`PAUSE=575 SPAN=6 RAND=3579 timeout -k3 43 /workspace/scope/rv33 2 144 0 ua0_0124563_8_0 rb0_0124563_8_0 zi0_0124563_8_0 zi2_0124563_8_0`

108 sensor samples for the job, median 1770.0 MHz, median 170.935 W, maximum 51.0 °C, mask 0x4. Checksum `614bd3558adcc228`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 1067.78 | 63.92 | 23.81 | +0.000 | 0.000 |
| 1 | rb0_0124563_8_0 | 1064.05 | 63.70 | 27.44 | -0.252 | 0.194 |
| 1 | zi0_0124563_8_0 | 1106.00 | 66.21 | 19.15 | +3.214 | 0.207 |
| 1 | zi2_0124563_8_0 | 1104.48 | 66.12 | 20.06 | +3.005 | 0.192 |


Median milliseconds per graph, with the change in
rate relative to the median for ua0 in parentheses.
The second column of times covers positions two to
four of the first round in a set. The third and
fourth include all four positions. Each timing
covers two consecutive launches.

| Code | First | Rest of round 0 | Round 1 | Rounds 2–5 |
|---|---:|---:|---:|---:|
| rb0 | 5.3937 (-0.27%) | 5.4132 (-0.04%) | 6.4897 (-0.03%) | 6.5006 (-0.43%) |
| ua0 | 5.3793 (+0.00%) | 5.4112 (+0.00%) | 6.4879 (+0.00%) | 6.4728 (+0.00%) |
| zi0 | 5.3876 (-0.15%) | 5.4152 (-0.08%) | 6.2764 (+3.37%) | 6.2521 (+3.53%) |
| zi2 | 5.4361 (-1.05%) | 5.4711 (-1.10%) | 6.2799 (+3.31%) | 6.2597 (+3.41%) |


The gain appeared after the initial round, casting
doubt on attributing it to the frequency near the
start. Repeat without any pause and vary the number
of consecutive graph executions. This tests how much
of the difference between the two layouts arises
when switching between them. The 1-, 5- and 9-call
tests use a common sensor log.

`RAND=927501 timeout -k3 65 /workspace/scope/rd11 39 42 0 ua0_0124563_8_0 rb0_0124563_8_0 zi0_0124563_8_0 zi2_0124563_8_0`

239 sensor samples for the job, median 1035.0 MHz, median 308.51 W, maximum 52.0 °C, mask 0x4. Checksum `519990d3f49f01b5`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 1010.73 | 60.50 | 5.09 | +0.000 | 0.000 |
| 1 | rb0_0124563_8_0 | 1004.81 | 60.15 | 6.12 | -0.589 | 0.137 |
| 1 | zi0_0124563_8_0 | 991.03 | 59.33 | 7.92 | -1.798 | 0.232 |
| 1 | zi2_0124563_8_0 | 1000.45 | 59.89 | 6.47 | -0.748 | 0.252 |

`RAND=43472 timeout -k3 27 /workspace/scope/rd11 2 228 0 ua0_0124563_8_0 rb0_0124563_8_0 zi0_0124563_8_0 zi2_0124563_8_0`

67 sensor samples for the job, median 1035.0 MHz, median 308.38 W, maximum 52.0 °C, mask 0x4. Checksum `e233f89bd56ef1c2`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 980.59 | 58.70 | 20.97 | +0.000 | 0.000 |
| 1 | rb0_0124563_8_0 | 977.84 | 58.54 | 19.47 | -0.150 | 0.129 |
| 1 | zi0_0124563_8_0 | 1017.46 | 60.91 | 16.34 | +4.665 | 0.124 |
| 1 | zi2_0124563_8_0 | 1016.14 | 60.83 | 16.84 | +4.399 | 0.142 |

`RAND=927613 timeout -k3 78 /workspace/scope/rd11 166 24 0 ua0_0124563_8_0 zi2_0124563_8_0`

300 sensor samples for the job, median 1027.5 MHz, median 308.38 W, maximum 53.0 °C, mask 0x4. Checksum `9b06e158050ffded`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 1008.59 | 60.38 | 0.67 | +0.000 | 0.000 |
| 1 | zi2_0124563_8_0 | 996.91 | 59.68 | 0.87 | -1.196 | 0.038 |

`RAND=60861 timeout -k3 18 /workspace/scope/rd11 1 266 0 ua0_0124563_8_0 zi2_0124563_8_0`

105 sensor samples for the job, median 1065.0 MHz, median 307.88 W, maximum 53.0 °C, mask 0x4. Checksum `fbdce103fc8ea290`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 1009.50 | 60.43 | 24.22 | +0.000 | 0.000 |
| 1 | zi2_0124563_8_0 | 1044.40 | 62.52 | 26.19 | +3.535 | 0.048 |

`RAND=60861 timeout -k3 22 /workspace/scope/rd11 5 106 0 ua0_0124563_8_0 zi2_0124563_8_0`

105 sensor samples for the job, median 1065.0 MHz, median 307.88 W, maximum 53.0 °C, mask 0x4. Checksum `fbdce103fc8ea290`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 981.02 | 58.73 | 19.60 | +0.000 | 0.000 |
| 1 | zi2_0124563_8_0 | 1017.35 | 60.90 | 18.74 | +4.205 | 0.139 |

`RAND=60861 timeout -k3 22 /workspace/scope/rd11 9 62 0 ua0_0124563_8_0 zi2_0124563_8_0`

105 sensor samples for the job, median 1065.0 MHz, median 307.88 W, maximum 53.0 °C, mask 0x4. Checksum `fbdce103fc8ea290`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 991.58 | 59.36 | 16.47 | +0.000 | 0.000 |
| 1 | zi2_0124563_8_0 | 1016.66 | 60.86 | 18.30 | +1.821 | 0.252 |


Comparing the two four-row designs directly, the
separate version zi2 led by 3.535% for single
launches and 4.205% for five, then by 1.821% for
nine. At 166 its rate was 1.196% lower with SE
0.038. At 39 with two additional variants also
timed, it lost 0.748% with SE 0.252. This is a
substantial order effect, with no change to the
arithmetic. The comparison for 166 has less than
one percent spread for both entries. Keep ua0
pending full-worker comparisons, where each first
product precedes three other operations. Reject
the reduced working sets.

The [full worker comparison](wholefirst.md)
found a 0.4460% loss in eight complete calls with the
separate embedding. Keep the cooperative design.

