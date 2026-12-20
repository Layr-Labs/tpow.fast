# Equal work in the two middle layers

## Prediction before changes, 2026-12-18

The [earlier paired layers](hybridpair.md) passed only
586 of 1056 rows of tiles through a small buffer. Four
clusters working on one product and three on the next
needed 32 ordinary iterations at the start and 26 at
the end. Test a new arrangement with 56 blocks on
each product. A single physical 16-block cluster
will have two independent groups of eight. Each half
must direct all multicasts, acknowledgments and remote
barrier accesses to its own ranks. Reserve one
cluster rendezvous at setup and one at final drain.
Launch all 112 interdependent blocks cooperatively.
Keep the remaining 20 blocks independent, with two
ordinary passes executed in order in the side stream.

The new design should move 896 rows through the ring
and use 256 iterations per block. The independent
side carries 160 rows in 128 iterations per layer.
Compared with two large ordinary products this replaces
a complete intermediate region of 792 MiB with a
120 MiB side region plus 12 MiB at a depth of four
bands. The short-address comparison in [overlap.md](overlap.md)
suggests as much as 2.75% at low handoff cost.
Two extra iterations for fill and drain would cost
0.78%. The two 16 MiB matrices can still compete
for cache, especially with the side work. Target at
least 1% on the pair, or roughly 0.5% for all four
hidden products.

## How to divide 56 blocks across 16 columns

Consider a cycle of eight iterations. Each product
has three clusters of four rows by four columns,
and half a cluster of two rows by four columns.
They deliver seven complete four-row bands per
cycle. Assign the large clusters the first three
quarters of the output channels and the small group
the fourth quarter. For quarter g in 0 through 2,
set j to 2g+2. Before iteration j of each cycle
take band i. Starting at j take band i-1. Exactly
at j switch to quarter 3. This returns to the same
four rows the cluster visited a step earlier, so
the first two activation stages can survive the
turn. Also suppress weight reuse at j and j+1.
Only two bias banks per block are needed.

The two-row group takes band i rounded down to
even, its lower half on even i and its upper half
on odd i. It always reads quarter 3. All four
quarters of any row are ready in two adjacent steps.
Check each slot once per row with 16 read credits
and 16 block or 48 warp group publications. Before
any overwrite the writer waits for the credits
from the row that used this slot one buffer length
earlier. Check the dependency graph before any GPU
trial. In particular a reader asking for the next
iteration before releasing its last stage can wait
for the very writer that needs the credit. Compare
early and late credit checks, other ring sizes and
vary the order of the last release if needed.

### Model check

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 links36.cpp -o links36 && ./links36`

Replay all 35 cluster layouts and slot counts of 8,
12, 16, 20, 24, 32 and 896 rows. Check every
multicast recipient, bank, phase, weight reuse and
activation reuse, including the eight high destinations
of the mixed group. For each of 896 rows verify
sixteen distinct writers and readers. Verify that
the independent side visits only rows 896 and above
and that every column has exactly one owner in
both products. Total 245 cases, 8,279,040 tiles,
132,464,640 transfer stages and 49,674,240 checks
of pairs of communicating blocks.

The dependency model treats all blocks of each
subgroup as advancing together. A publisher in
iteration i depends on its predecessor and all
releases for the old slot. A release in iteration i
depends on its predecessor and all publications for
its row. If a reader asks for iteration i+1 before
it returns the slot for i, also add the dependencies
from the next publications. Test an early request
and one delayed until after the credit. Round each
product step to 16 equal K stages for a lower bound
on the makespan within this model, and model a
read release after 15 of those. No estimates of
actual device time from these weights.

With 8 rows and the early request the graph has
a cycle in all 35 layouts. There are no cycles on
the 210 remaining cases or the 245 with the late
request. The weighted paths for 12 rows and a
stage 12 overwrite check were 274.0625 iterations
with the early request and 266.8125 with the late
request. For 16 to 896 rows, changing the overwrite
check between stages 2, 12 and 14 gave the same
258.0625 iterations with the early request and
258 with the late one. Exclude the cyclic designs.
Start with 16 rows, stage 12, 48 releases, early
request, no early bias loads and a two-step unroll.
Also check the 16-release version, the late request,
unrolls of one and four and a version with early
bias loads and accumulator reset as in the full
worker. Check the cooperative occupancy at runtime.

### Follow-up controls

CUDA 13.4.92, SM90a, same shared object command as
in [hybridpair.md](hybridpair.md). All six initial
builds used 160 to 166 registers without spills.
With a one-step unroll be5, PTXAS inserted an
additional wait in a divergent path, warning C7518.
Exclude it. In addition to the changes above, test
14 rows in the ring as an intermediate point near
the 16-row boundary. Compare 20, 24 and 32 rows
as well as one slot for each main row, without
overwriting any slot. Compare returning to stage 2
or advancing to stage 14. Try 12 rows only with the
later request. Keep the 16-row version and vary the
order of activation loads, store policy, the starting
K panels, reuse of inputs and the pause in the
acquire loop. Try to avoid adding to the critical
path from the even division of work. A gain of
1% with the main workers running at saturation would
warrant a longer comparison.

### Profiling hypothesis

Check the cost of the longest group separately.
The even division alone cannot guarantee an even
runtime. Add diagnostic writes by thread zero
just before stage zero of the first iteration and
after each epilogue for the ordinary pair, be0
and be2. Record differences in SM clocks only on
the same block. Also record the low global timer
to correlate the beginning and end of the secondary
launches with the main one. A side grid that cannot
start for the duration of a cooperative launch
would invalidate the intended overlap. Compare all
output bytes and exclude the instrumented variants
from timing rankings.

### Second address and dependency check

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 links36b.cpp -o links36b && ./links36b`

The 11 distinct schedules in this group passed
385 cases with 13,009,920 tiles, 208,158,720 stages
and 78,059,520 peer checks. No cycles in either
request order. At 14 rows and a stage 14 overwrite
check, the early and late requests gave 258.1875
and 258.0625 iterations in the model. The same
check at stage 2 was much worse, at 282.1875 and
278.1875 respectively.

### Exact differences from the initial split

| Name | Single change or specified combination |
|---|---|
| pairfour | Two full ordinary grids with the worker's 4 by 4 groups |
| vj4 | Earlier hybrid pair, see [hybridpair.md](hybridpair.md) |
| be0 | Even split, 16 rows, wait at stage 12, 48 publications, two-step unroll |
| be1 | One publication per block |
| be2 | Request the next row after returning the last credit |
| be3 | Four-step unroll |
| be4 | Prefetch two bias pairs and reset offsets as they become free |
| be5 | One-step unroll, discarded during build |
| be6, be7, be8 | Respectively 20, 24 and 32 rows in the ring |
| be9 | 896 rows, no slot overwritten |
| be10, be11 | Wait at stage 2 or 14 respectively |
| be12 | 14 rows, stage 14, late request |
| be13 | 14 rows |
| be14 | 12 rows, stage 14, late request |
| be15, be16 | Normal or high priority on the second product's input reads |
| be17 | Write-back stores in the main kernel |
| be18 | Disable activation retention on quarter changes |
| be19 | K starts at panel zero on both products |
| be20 | Offset the mixed group by 16 K panels |
| be21 | Skew K by four panels per cluster |
| be22 | Pause 32 ns on an incomplete acquire |
| beclock0, beclock1, beclock2 | Clock instrumentation on pairfour, be0 and be2 respectively |

The two split designs handle all 896 main rows, each
with 16 output tiles. Per request the timings compare
two 4096 by 4096 products on 202,752 rows. The
instrumented versions record per-block timings into
a disjoint part of a diagnostic allocation. These
are independent kernel tests. No timing information
from these tests enters the worker.

To also allow execution on a development NVL with
a CUDA 12.8 driver, repeat the build using CUDA
12.8.93. Run exactly one toolchain's versions of
the control and the candidates in a comparison.

### H100 NVL comparison, 2026-12-18

One NVIDIA H100 NVL at the default 310 W, driver
595.112.07, Xeon Platinum 8452Y. CUDA 13.4.92,
CUTLASS 3.9.2, SM90a. For the shared objects use

```
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Xptxas=-v --cudart shared rd36.cu -L "$root/lib" -ldl -o "$tmp/bin134/rd36"
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 70 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 35484 1 48 > data
```

All 22 tested main kernels of this design used
160 to 166 registers, and the 17 tested in
[batchpair.md](batchpair.md) used 162 to 167.
Recompiling these same designs with 12.8.93
gave 159 to 164 and 156 to 158 respectively.
Both built without spills or C751 warnings for
these tests. Only the CUDA 13.4.92 binaries were
timed in this job.

The initial orig control was fdb2f20 with just
the wait disabled and AMX active. Two complete
requests in the protocol from [wholefirst.md](wholefirst.md)
gave 1057.321 TOPS median, 63.29% of peak, 0.05%
spread, median 1027.5 MHz, median 308.67 W, maximum
44 °C, 0x4 throttle mask and up to 1.7417 cores.
The layout probe selected 0124563 on all ten rounds,
with a median of 110.0 microseconds. Only the host
transferred additional programs during part of the
control.

```
VERIFY=1 DIRECT=1 RAND=361155 timeout -k2 65 /workspace/scope/rd23 1 5 0 pairfour_0124563_8_0 vj4_0124563_8_0 beclock0_0124563_8_0 beclock1_0124563_8_0 beclock2_0124563_8_0 be0_0124563_8_0 be1_0124563_8_0 be2_0124563_8_0 be3_0124563_8_0 be4_0124563_8_0 be6_0124563_8_0 be7_0124563_8_0 be8_0124563_8_0 be9_0124563_8_0 be10_0124563_8_0 be11_0124563_8_0 be12_0124563_8_0 be13_0124563_8_0 be14_0124563_8_0 be15_0124563_8_0 be16_0124563_8_0 be17_0124563_8_0 be18_0124563_8_0 be19_0124563_8_0 be20_0124563_8_0 be21_0124563_8_0 be22_0124563_8_0 bf0_0124563_8_0 bf1_0124563_8_0 bf2_0124563_8_0 bf3_0124563_8_0 bf4_0124563_8_0 bf5_0124563_8_0 bf6_0124563_8_0 bf7_0124563_8_0 bf8_0124563_8_0 bf9_0124563_8_0 bf10_0124563_8_0 bf11_0124563_8_0 bf12_0124563_8_0 bf13_0124563_8_0 bf14_0124563_8_0 bf15_0124563_8_0 bf16_0124563_8_0
STAMPS=1 DIRECT=1 RAND=36112 timeout -k3 22 /workspace/scope/rd36 3 8 0 beclock0_0124563_8_0 beclock1_0124563_8_0 beclock2_0124563_8_0 >data || { tail -5 data;exit 1; }
VERIFY=1 DIRECT=1 RAND=36553 timeout -k2 65 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd23 1 1 0 pairfour_0124563_8_0 be0_0124563_8_0 be1_0124563_8_0 be2_0124563_8_0 be3_0124563_8_0 be4_0124563_8_0 be7_0124563_8_0 be9_0124563_8_0 be12_0124563_8_0 be13_0124563_8_0 be14_0124563_8_0 be15_0124563_8_0 be17_0124563_8_0 bf0_0124563_8_0 bf1_0124563_8_0 bf2_0124563_8_0 bf3_0124563_8_0 bf4_0124563_8_0 bf5_0124563_8_0 bf9_0124563_8_0 bf13_0124563_8_0 bf15_0124563_8_0
```

All 44 implementations matched every byte of
the 830,472,192-byte output on the initial input
and five new data sets. The comparator changes
the input, both matrices and both bias vectors
together. It initializes scratch and output with
random padding values before each check.
Compute Sanitizer reported zero errors and the
bytes again matched for the smaller set of 22.
The beclock results also agreed on the independent
input used for cycle measurements.

The clock test took eight samples per implementation
after one conditioning round. The table shows the
median of the slowest mean cycles per iteration
across the groups, the largest group-average time
in cycles for the first iteration, and final store
time relative to the first marker of block zero in
ms. The latter is from the global timer. Average
cycles use same-block differences. The side launches
began within 5 microseconds on the median sample.

| Test | Group | Cycles | First | Finish ms |
|---|---|---:|---:|---:|
| pairfour | Main | 50010.5 | 54781.0 | 11.7110 |
| pairfour | Other | 49999.5 | 54204.0 | 11.7112 |
| be0 | Producers | 52222.0 | 54463.5 | 12.0240 |
| be0 | Consumers | 53123.5 | 171998.5 | 12.1928 |
| be0 | Side | 49836.5 | 53979.0 | 11.4719 |
| be2 | Producers | 51829.5 | 54403.0 | 12.1606 |
| be2 | Consumers | 52415.5 | 167431.0 | 12.2561 |
| be2 | Side | 49821.5 | 53967.0 | 11.6609 |

Use CUDA event intervals for complete pairs after
two conditioning rounds. Shuffle the workers on each
even round and reverse on each odd one. Each comparison
is relative to pairfour. For paired errors, sum the
rates in each two-round pair, form candidate over
reference minus one and calculate the mean and
the sample standard deviation over the square root
of the number of pairs. Show both as percentages.
The ordinary throughput is the median and its range
divided by median. Use 1670.5 TOPS for peak. Sensor
samples include setup and conditioning, at 200 ms
intervals. Show median clock, median power, maximum
temperature and union of throttle flags. These
are two-product tests with no full-worker CPU
measurement.

`DIRECT=1 RAND=36719 timeout -k3 87 /workspace/scope/rd23 10 12 0 pairfour_0124563_8_0 vj4_0124563_8_0 be0_0124563_8_0 be1_0124563_8_0 be2_0124563_8_0 be3_0124563_8_0 be4_0124563_8_0 be6_0124563_8_0 be7_0124563_8_0 be8_0124563_8_0 be9_0124563_8_0 be10_0124563_8_0 be11_0124563_8_0 be12_0124563_8_0 be13_0124563_8_0 be14_0124563_8_0 be15_0124563_8_0 be16_0124563_8_0 be17_0124563_8_0 be18_0124563_8_0 be19_0124563_8_0 be20_0124563_8_0 be21_0124563_8_0 be22_0124563_8_0`

245 samples, 960.0 MHz, 308.75 W, 53 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| vj4_0124563_8_0 | 1027.67 | 61.52 | 5.47 | +0.015 | 0.353 |
| pairfour_0124563_8_0 | 1034.13 | 61.91 | 7.07 | +0.000 | 0.000 |
| be22_0124563_8_0 | 952.96 | 57.05 | 2.83 | -7.146 | 0.518 |
| be13_0124563_8_0 | 944.97 | 56.57 | 11.79 | -7.622 | 0.682 |
| be3_0124563_8_0 | 949.31 | 56.83 | 4.44 | -7.655 | 0.393 |
| be11_0124563_8_0 | 948.55 | 56.78 | 7.37 | -7.698 | 0.235 |
| be10_0124563_8_0 | 949.88 | 56.86 | 3.69 | -7.809 | 0.454 |
| be12_0124563_8_0 | 948.30 | 56.77 | 3.77 | -7.866 | 0.393 |
| be2_0124563_8_0 | 944.26 | 56.53 | 4.02 | -7.870 | 0.419 |
| be19_0124563_8_0 | 946.90 | 56.68 | 5.16 | -7.881 | 0.352 |
| be21_0124563_8_0 | 934.79 | 55.96 | 20.98 | -7.911 | 1.181 |
| be4_0124563_8_0 | 951.73 | 56.97 | 5.92 | -8.040 | 0.594 |
| be18_0124563_8_0 | 947.85 | 56.74 | 2.79 | -8.056 | 0.429 |
| be14_0124563_8_0 | 943.85 | 56.50 | 3.23 | -8.149 | 0.372 |
| be1_0124563_8_0 | 945.10 | 56.58 | 3.50 | -8.229 | 0.632 |
| be0_0124563_8_0 | 942.25 | 56.41 | 3.40 | -8.398 | 0.435 |
| be20_0124563_8_0 | 935.62 | 56.01 | 4.97 | -8.735 | 0.606 |
| be6_0124563_8_0 | 940.53 | 56.30 | 4.15 | -8.937 | 0.235 |
| be8_0124563_8_0 | 934.97 | 55.97 | 3.24 | -9.102 | 0.419 |
| be7_0124563_8_0 | 933.25 | 55.87 | 4.69 | -9.159 | 0.323 |
| be15_0124563_8_0 | 929.29 | 55.63 | 3.37 | -9.791 | 0.417 |
| be17_0124563_8_0 | 929.68 | 55.65 | 6.04 | -9.941 | 0.767 |
| be16_0124563_8_0 | 927.08 | 55.50 | 4.07 | -9.980 | 0.695 |
| be9_0124563_8_0 | 924.45 | 55.34 | 3.52 | -10.020 | 0.395 |

`DIRECT=1 RAND=36582 timeout -k3 45 /workspace/scope/rd23 4 8 0 pairfour_0124563_8_0 be0_0123456_8_0 be0_4560123_8_0 be0_4506123_8_0 be0_4056123_8_0 be0_0456123_8_0 be0_4501623_8_0 be0_4051623_8_0 be0_0451623_8_0 be0_4015623_8_0 be0_0415623_8_0 be0_0145623_8_0 be0_4501263_8_0 be0_4051263_8_0 be0_0451263_8_0 be0_4015263_8_0 be0_0415263_8_0 be0_0145263_8_0 be0_4012563_8_0 be0_0412563_8_0 be0_0142563_8_0 be0_0124563_8_0 be0_4501236_8_0 be0_4051236_8_0 be0_0451236_8_0 be0_4015236_8_0 be0_0415236_8_0 be0_0145236_8_0 be0_4012536_8_0 be0_0412536_8_0 be0_0142536_8_0 be0_0124536_8_0 be0_4012356_8_0 be0_0412356_8_0 be0_0142356_8_0 be0_0124356_8_0`

110 samples, 930.0 MHz, 309.30 W, 55 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1000.55 | 59.89 | 3.25 | +0.000 | 0.000 |
| be0_4560123_8_0 | 957.89 | 57.34 | 2.60 | -4.693 | 0.286 |
| be0_4501623_8_0 | 945.76 | 56.62 | 5.36 | -6.018 | 0.428 |
| be0_4501236_8_0 | 943.84 | 56.50 | 2.31 | -6.062 | 0.222 |
| be0_0451236_8_0 | 946.01 | 56.63 | 3.87 | -6.094 | 0.275 |
| be0_4051236_8_0 | 941.65 | 56.37 | 4.24 | -6.105 | 0.516 |
| be0_0456123_8_0 | 942.42 | 56.42 | 2.54 | -6.142 | 0.436 |
| be0_0451623_8_0 | 940.19 | 56.28 | 5.63 | -6.157 | 0.870 |
| be0_0124563_8_0 | 934.72 | 55.95 | 3.44 | -6.534 | 0.473 |
| be0_0451263_8_0 | 938.58 | 56.19 | 2.70 | -6.575 | 0.193 |
| be0_4056123_8_0 | 933.25 | 55.87 | 3.06 | -6.710 | 0.307 |
| be0_0145236_8_0 | 931.23 | 55.75 | 2.82 | -6.765 | 0.225 |
| be0_4051623_8_0 | 936.59 | 56.07 | 5.13 | -6.779 | 0.528 |
| be0_0412356_8_0 | 930.56 | 55.71 | 4.81 | -6.786 | 0.514 |
| be0_4506123_8_0 | 937.85 | 56.14 | 2.61 | -6.804 | 0.228 |
| be0_4012536_8_0 | 931.01 | 55.73 | 4.26 | -6.844 | 0.284 |
| be0_0124356_8_0 | 931.05 | 55.73 | 3.21 | -6.879 | 0.293 |
| be0_0415263_8_0 | 931.62 | 55.77 | 3.00 | -6.966 | 0.294 |
| be0_4051263_8_0 | 933.83 | 55.90 | 2.60 | -7.038 | 0.610 |
| be0_0145623_8_0 | 930.10 | 55.68 | 1.69 | -7.089 | 0.252 |
| be0_0412563_8_0 | 930.64 | 55.71 | 2.08 | -7.117 | 0.498 |
| be0_4015623_8_0 | 927.62 | 55.53 | 2.77 | -7.168 | 0.150 |
| be0_0415236_8_0 | 929.24 | 55.63 | 1.20 | -7.175 | 0.221 |
| be0_4501263_8_0 | 931.40 | 55.76 | 1.94 | -7.206 | 0.596 |
| be0_4015263_8_0 | 927.66 | 55.53 | 2.13 | -7.233 | 0.177 |
| be0_0123456_8_0 | 927.97 | 55.55 | 4.63 | -7.241 | 0.681 |
| be0_0145263_8_0 | 928.79 | 55.60 | 2.91 | -7.247 | 0.177 |
| be0_0124536_8_0 | 931.00 | 55.73 | 7.00 | -7.247 | 0.276 |
| be0_0142536_8_0 | 933.09 | 55.86 | 3.92 | -7.249 | 0.558 |
| be0_4012356_8_0 | 928.83 | 55.60 | 3.13 | -7.408 | 0.182 |
| be0_4015236_8_0 | 928.10 | 55.56 | 5.37 | -7.495 | 0.271 |
| be0_0142356_8_0 | 929.74 | 55.66 | 1.68 | -7.505 | 0.072 |
| be0_4012563_8_0 | 923.68 | 55.29 | 1.72 | -7.578 | 0.200 |
| be0_0415623_8_0 | 926.51 | 55.46 | 2.45 | -7.610 | 0.312 |
| be0_0142563_8_0 | 924.89 | 55.37 | 1.26 | -7.671 | 0.230 |
| be0_0412536_8_0 | 925.25 | 55.39 | 2.28 | -8.028 | 0.271 |

**Revert the even split.** The closest case be22
lost 7.146% in the first test, and 7.513% in
the [longer comparison](batchpair.md) with SE
0.033 percentage points. The 35 orders of be0
all lost. The strongest 4560123 was 4.693% below
the ordinary pair. be9 with no overwrites lost
10.020% in the first comparison, so the slot
credit alone cannot explain the difference. Cycle
measurements show that the small groups on the side
started and finished concurrently with the main
groups. The first handoff cost roughly two extra
iterations, as modeled, but the subsequent consumer
iterations also took longer than in separate grids,
accounting for much more of the loss.

