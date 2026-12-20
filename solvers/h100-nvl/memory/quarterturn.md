# Four rows in a cluster and split barriers across turns

## Before changes, 2026-12-19 UTC

The two-row cache experiment in [frontier.md](frontier.md) took 51164
cycles against an ordinary 49748. The K128 two-row control in
[peerhalf.md](peerhalf.md) averaged 53790, without reusing any panels. The
[four-row test](batchpair.md) coordinated the clusters over two layers
using global gates. Test a four-row kernel which can finish both products
on its own sixteen blocks. Use K256 stages and the same three warpgroups,
transfer split and multicast masks as the ordinary 4 by 4. Each block
keeps the same 192 rows across four consecutive iterations and multiplies
them by four successive groups of 256 columns. Retain the last two stages
of input between these visits. Then read that same group's four rows of
output from a small global intermediate and repeat on the next product.
Each of the seven clusters takes 32 such turns, producing 896 tile rows
altogether, with the remaining 160 covered as in the two-row tests. The 21
MiB intermediate fits better if the live weights are limited to one 4 MiB
group of channels per product at a time. Test different orders of the K
panels and cache hints. Look for up to 1% on the pair if this can keep the
cycle count near 50000. The risk is that changing weights every step
causes more HBM traffic than reusing the 21 MiB can save.

Use an early release after the first two quarters, and a second after the
last two. The last two columns of tiles can still be in progress when the
second product starts on the first two quarters. Execute a wait on the
early release during the third quarter, and on the second during the first
quarter of the second product. Use async proxy fences on both sides. A
further split barrier after the last reader protects against reuse on the
next turn. No participant can leave the cluster until its peers have sent
their final shared notifications. Use matching release and acquire
semantics from the [PTX cluster barrier
definition](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-barrier-cluster).
Compare the split barriers to full barriers and model the transfer and
reuse edges explicitly before hardware work.

Four initial builds used 156 to 159 registers in exchange with zero spills
and no C751x. The split barrier schedule arrives after visits 1, 3 and 7
(starting at 0), omitting the arrival after 255. It waits during step 6 of
the next visit after requesting up to step 6. The corresponding machine
code still contains GPU memory barriers. Compare an earlier wait at step
2. Try a fourfold loop unroll to reduce control overhead, and phase
rotations for both products. To test the influence of cache capacity,
compare using all 896 scratch rows, dropping the input reuse, and moving
preferential retention to the intermediate and input sides instead of
weights. The default streams both stores, abbreviated wb for the build
that uses normal write-back for both. The early-final policy drops the X
hint to evict first during the fourth visit. All main timings include the
side stream, as before.

The host check compiled the coordinate functions taken directly from the
16 timing files. `g++ -std=c++17 -O3 -Wall -Wextra -I "$src" check68.cpp
-o check68 && ./check68` passed 458752 tiles, 7340032 steps, 645120
retained positions and 3347456 actual secondary input reads. The graph of
the first 16 iterations of every cluster had 3090304 sender edges, 3671808
nodes and 18464544 edges, including any arrived warpgroup that delayed a
release. All sorts finished. For the split schedules the first consumer
visit only reads columns of the first two producer visits before its
barrier wait. The final output of the secondary multiplication goes to a
different allocation. Previous readers finish their asynchronous transfers
before arrival, and the next producer waits in its main loop before
writing. Both input slots are retained only within a product. The
alternating bias slot is not overwritten before all readers issue later
iterations.

| qt68 suffix | K order, reuse or barrier | X eviction | W eviction | Store |
|---|---|---|---|---|
| a | 0/0/0 | first | last | cs |
| b | blocking | first | last | cs |
| c | 0/0/0 | last, then first | first | wb |
| d | 1/0/3 | normal | normal | cs |
| e | 0/0/3 | first | last | cs |
| f | 1/4/1 | first | last | cs |
| g | reload X | first | last | cs |
| h | 896 rows | first | last | cs |
| i | wait 2 | first | last | cs |
| j | unroll 4 | first | last | cs |
| k | 0/0/0 | last, then first | first | cs |
| m | 0/0/0 | normal | first | wb |
| n | 0/0/0 | last | normal | wb |
| p | 0/0/0 | last, then first | last | wb |
| q | 1/0/3 | last, then first | first | wb |
| r | 0/0/0 | first | normal | wb |

The three values are skew, start and step. For cluster g, XOR each quarter
index with (skew times g) mod 4, using the same index to realign input K
on the second product. Use (start times g) mod 16 on the first. Both use
an extra XOR of (g times step) mod 8. Use XOR 14 on odd visits as in the
other tests. The default unroll is two and the default wait is at step 6.
qv68 has the corresponding eight-visit instrumentation.

Full builds with the same 12.8.93 sm_90a command as
[peerbulk.md](peerbulk.md). All 25 new builds had 156 to 160 registers per
thread, no spill or C751x diagnostics. Static exchange code had sixteen
IGMMA and three WARPGROUP.DEPBAR instructions, doubled for j, and five GPU
memory barrier instructions including setup, cleanup and out-of-line
paths.

## Development results

RunPod H100 NVL at the provider default of 310 W, driver 595.112.13, EPYC
9654. Unmodified fdb2f20 worker at 13.4.92, sm_90a, passed all 512 public
checks with median 974.227 TOPS over two full calls, 58.32% of rated peak
and spread 0.867%. Median 982.5 MHz, 308.06 W, maximum 49 C, mask 0x4,
maximum 0.0097 cores. All 28 modules agreed on the complete 830472192
bytes for five inputs. All agreed again on another two inputs under
compute-sanitizer memcheck, zero errors.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
VERIFY=1 RAND=688837 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 qt68a_0124563_8_0 qt68b_0124563_8_0 qt68c_0124563_8_0 qt68d_0124563_8_0 qt68e_0124563_8_0 qt68f_0124563_8_0 qt68g_0124563_8_0 qt68h_0124563_8_0 qt68i_0124563_8_0 qt68j_0124563_8_0 qt68k_0124563_8_0 qt68m_0124563_8_0 qt68n_0124563_8_0 qt68p_0124563_8_0 qt68q_0124563_8_0 qt68r_0124563_8_0 beclock0_0124563_8_0 qv68a_0124563_8_0 qv68b_0124563_8_0 qv68c_0124563_8_0 qv68d_0124563_8_0 qv68e_0124563_8_0 qv68g_0124563_8_0 qv68h_0124563_8_0 qv68k_0124563_8_0 qv68q_0124563_8_0
VERIFY=1 RAND=681027 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 qt68a_0124563_8_0 qt68b_0124563_8_0 qt68c_0124563_8_0 qt68d_0124563_8_0 qt68e_0124563_8_0 qt68f_0124563_8_0 qt68g_0124563_8_0 qt68h_0124563_8_0 qt68i_0124563_8_0 qt68j_0124563_8_0 qt68k_0124563_8_0 qt68m_0124563_8_0 qt68n_0124563_8_0 qt68p_0124563_8_0 qt68q_0124563_8_0 qt68r_0124563_8_0 beclock0_0124563_8_0 qv68a_0124563_8_0 qv68b_0124563_8_0 qv68c_0124563_8_0 qv68d_0124563_8_0 qv68e_0124563_8_0 qv68g_0124563_8_0 qv68h_0124563_8_0 qv68k_0124563_8_0 qv68q_0124563_8_0
STAMPS=1 RAND=688916 timeout -k3 48 /workspace/scope/rd66 9 8 0 beclock0_0124563_8_0 qv68a_0124563_8_0 qv68b_0124563_8_0 qv68c_0124563_8_0 qv68d_0124563_8_0 qv68e_0124563_8_0 qv68g_0124563_8_0 qv68h_0124563_8_0 qv68k_0124563_8_0 qv68q_0124563_8_0 >data
```

The first few paired results put the new kernels well behind the control
despite the reduction in cycles relative to the 2-row K128 test. Collect
separate memory busy samples during blocks of launches, including both
independent and buffered controls. Use the same input so these agree by
checksum, with forward and reversed ordering. A change of ten percentage
points would suggest increased memory activity despite the compact
intermediate. These development samples measure busy time reported by the
device, without a direct count of bytes.

Probe output. First and last timestamps in us relative to the start of
block zero. Mean and maximum of block means in SM cycles, second half mean
excluding the last eight tiles, then the eight visits in order. Values
aggregated over seven main clusters as in [peerbulk.md](peerbulk.md),
using the 9th launch and medians over eight samples. The control has two
sequential launches and its columns are simply the eight residue classes.

```
beclock0 -0.0 13800.6 49842.4 49908.0 49848.9 49958.7 49814.9 49820.6 49817.6 49818.1 49819.0 49820.8 49784.3
qv68a -0.0 15404.7 50713.1 50886.0 50717.4 51208.5 50610.8 51195.2 50743.5 50979.8 50251.4 50245.1 50481.5
qv68b -0.1 15051.9 51056.4 51153.0 51050.1 53359.1 50110.7 50073.2 51059.8 53098.8 49959.4 50018.1 50803.6
qv68c -0.1 15448.1 50557.9 50691.5 50550.6 51201.4 50281.4 50951.0 50458.6 50903.6 50124.4 50114.6 50418.1
qv68d -0.0 16001.6 50471.2 50621.5 50469.4 50922.3 50303.9 50857.4 50349.5 50878.6 50015.0 50051.2 50345.1
qv68e -0.0 15008.7 50710.2 50873.0 50703.8 51148.4 50641.9 51143.9 50717.8 50931.0 50226.4 50234.9 50551.9
qv68g -0.0 15968.2 50528.1 50742.0 50523.4 51038.6 50362.0 50999.5 50499.7 50809.5 50082.8 50111.2 50295.6
qv68h -0.1 14979.1 50700.6 50870.5 50691.7 51024.4 50746.8 51044.0 50893.4 50828.6 50198.5 50240.1 50600.0
qv68k -0.1 14924.3 50571.0 50721.5 50554.5 51228.8 50290.6 50951.6 50470.1 50961.8 50114.2 50098.6 50423.9
qv68q -0.1 15981.6 50429.4 50561.5 50431.7 51009.1 50248.4 50763.7 50317.4 50795.3 49998.4 49975.7 50300.4
```

The timing builds had no marks. Column order below gives the median TOPS,
percent of 1670.5 peak, whole spread in percent, mean change in percent
over complete forward and reverse pairs relative to pairfour, and standard
error of the change, over all 132 blocks. No CPU sampling for kernel
tests.

`RAND=686597 timeout -k3 80 /workspace/scope/rd46 12 12 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 qt68a_0124563_8_0 qt68b_0124563_8_0 qt68c_0124563_8_0 qt68d_0124563_8_0 qt68e_0124563_8_0 qt68f_0124563_8_0 qt68g_0124563_8_0 qt68h_0124563_8_0 qt68i_0124563_8_0 qt68j_0124563_8_0 qt68k_0124563_8_0 qt68m_0124563_8_0 qt68n_0124563_8_0 qt68p_0124563_8_0 qt68q_0124563_8_0 qt68r_0124563_8_0`

238 samples, 900.0 MHz, 308.38 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cr62a2_0124563_8_0 | 983.66 | 58.88 | 5.13 | +1.403 | 0.350 |
| pairfour_0124563_8_0 | 970.67 | 58.11 | 3.39 | +0.000 | 0.000 |
| qt68k_0124563_8_0 | 897.48 | 53.73 | 5.12 | -7.546 | 0.199 |
| qt68p_0124563_8_0 | 896.74 | 53.68 | 4.06 | -7.842 | 0.337 |
| qt68b_0124563_8_0 | 889.08 | 53.22 | 4.38 | -8.338 | 0.289 |
| qt68h_0124563_8_0 | 886.44 | 53.06 | 3.47 | -8.385 | 0.330 |
| qt68j_0124563_8_0 | 886.20 | 53.05 | 2.57 | -8.404 | 0.155 |
| qt68c_0124563_8_0 | 888.33 | 53.18 | 2.24 | -8.548 | 0.285 |
| qt68i_0124563_8_0 | 885.07 | 52.98 | 2.73 | -8.604 | 0.380 |
| qt68e_0124563_8_0 | 883.68 | 52.90 | 5.46 | -8.770 | 0.232 |
| qt68r_0124563_8_0 | 882.34 | 52.82 | 3.68 | -8.932 | 0.169 |
| qt68a_0124563_8_0 | 882.76 | 52.84 | 1.78 | -8.991 | 0.235 |
| qt68n_0124563_8_0 | 882.01 | 52.80 | 3.72 | -9.267 | 0.232 |
| qt68m_0124563_8_0 | 868.55 | 51.99 | 13.22 | -9.490 | 1.066 |
| qt68g_0124563_8_0 | 877.01 | 52.50 | 3.51 | -9.689 | 0.297 |
| qt68f_0124563_8_0 | 861.34 | 51.56 | 3.59 | -11.113 | 0.237 |
| qt68d_0124563_8_0 | 857.05 | 51.31 | 2.90 | -11.790 | 0.243 |
| qt68q_0124563_8_0 | 846.59 | 50.68 | 3.13 | -12.564 | 0.244 |

### Additional memory activity recording

```sh
nvidia-smi --query-gpu=timestamp,clocks.sm,power.draw,temperature.gpu,clocks_event_reasons.active,utilization.memory,utilization.gpu --format=csv,nounits -lms 200 > sensors.csv &
probe=$!
trap 'kill "$probe" || true' EXIT
for n in pairfour cr62a2 qt68k qt68a qt68a qt68k cr62a2 pairfour; do
  echo "BEGIN $n $(date -u +%s.%N)" >>data
  RAND=685018 timeout -k2 25 /workspace/scope/rd46 38 6 0 ${n}_0124563_8_0 >>data
  echo "END $n $(date -u +%s.%N)" >>data
done
date -u
```

All eight hashes agreed. Take the median of each six measurements of 38
launches and telemetry between 1.5 s from start and 0.15 s before the end
of each run, omitting startup and transitions. Memory and GPU columns are
median utilization in percent. These samples do not distinguish individual
loads or L2 hit rates.

| Test | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Samples | Memory | GPU |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| pairfour | 972.21 | 58.20 | 5.62 | 952.5 | 308.31 | 59 | 0x4 | 16 | 9.0 | 100.0 |
| cr62a2 | 982.59 | 58.82 | 4.61 | 1005.0 | 308.07 | 59 | 0x4 | 15 | 7.0 | 100.0 |
| qt68k | 898.38 | 53.78 | 7.09 | 900.0 | 308.45 | 59 | 0x4 | 17 | 14.0 | 100.0 |
| qt68a | 886.56 | 53.07 | 6.54 | 900.0 | 308.44 | 59 | 0x4 | 18 | 16.0 | 100.0 |
| qt68a | 886.57 | 53.07 | 6.25 | 855.0 | 308.68 | 59 | 0x4 | 19 | 16.0 | 100.0 |
| qt68k | 888.52 | 53.19 | 6.29 | 870.0 | 308.52 | 59 | 0x4 | 18 | 14.0 | 100.0 |
| cr62a2 | 969.50 | 58.04 | 6.34 | 975.0 | 308.30 | 60 | 0x4 | 15 | 7.0 | 100.0 |
| pairfour | 952.82 | 57.04 | 6.29 | 945.0 | 308.10 | 60 | 0x4 | 16 | 9.0 | 100.0 |

Reverted. The least loss of a new kernel was 7.546%, SE 0.199, against
pairfour. k's probe took 50571 cycles against the control's 49842. The
steady telemetry shows a larger difference in wall time, with memory busy
14% for k against 9% for pairfour and 7% for cr62a2 in both orders. The
corresponding SM clock medians fell from 952.5 and 945 MHz for pairfour to
900 and 870 MHz for k. The default a reached 16% memory busy and lost
about 9%. Compact intermediate storage did not give low overall memory
activity when changing products every four visits. Neither the early
arrival nor the extra shared input reuse was enough.
