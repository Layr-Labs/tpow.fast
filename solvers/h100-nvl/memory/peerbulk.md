# Moving complete intermediate panels in shared memory

## Hypothesis before editing, 2026-12-19 UTC

The [global return](returnlength.md) reduced the wait for readers to
release a buffer, but on a high-clock GPU the subsequent publication still
took more than a thousand cycles and the combined layers lost at least a
percent. The [resident pair](residentpair.md) used register A from
explicit peer loads during both products. The interval per tile in the
main group was over 69000 cycles. The older ds2/3 tests in
[frontier.md](frontier.md) held just one tile per rank, no multicast of
weights and a 16-reader barrier. Try a combination that avoids the remote
register loads and shares the weights across two ranks.

Keep one pair of 192-row tiles per cluster with sixteen ranks. Each rank
computes two 256-column tiles consecutively over each product. Both
products use SS, 32 steps of K128 and 32768 bytes of weights per step,
multicast in halves between the two recipients. Use two stages of 56 KiB.
The first product reads the input from global memory with an 8-way
multicast both times, retaining neither copy. This lets the whole 96 KiB
of output stay in shared memory, already arranged as four SW64 panels. In
the next product rotate the panel requested by each of the eight columns,
so each rank can send just one 24 KiB panel using a bulk shared-to-shared
transfer to one recipient. Use the same initial bank layout as on the
ordinary path. The destination thread block's phase check must count both
the full panel and the two weight halves. Prefer a simple common release
mask for all steps during the first experiment.

In the 112 main blocks there are 64 pairs of rows per cluster, hence 896
tile rows. In the other 20 blocks leave the original two global products
for the final 160 tile rows unchanged. Compare the entire output to
pairfour, without any weight repacking or separate preprocessing. Most of
the intermediate write and read disappears, but compared to the unbuffered
4 by 4 this increases weight traffic and halves the amount of arithmetic
between waits. The design is worth pursuing if it can recover about 1% on
both layers, or about 130 us/pair on the 310 W NVL. First verify the held
data through the turn between layers and test the actual transfer rates
without changing the worker.

The first two-stage build pb66a used 157 registers, no spills or extra
compiler drains. In the first product rotate K panels by XOR with four
times the cluster index. Supply 3072 bytes each, with the original 2 by 8
release mask. In the second product rank (r,n) uses panel t XOR 4n. Sender
(r,n) sends its local panel t mod 4 to (r,n XOR floor(t/4)). Writers and
readers within each column both see the same weights. The original mask
sends nine releases per rank after every transfer, although only three are
needed in the second product. Try a new pair of empty barriers with three
arrivals in this case, retaining a separate pair with nine for the first
product. Every consumer retires to both weight senders and to the one
sender that will overwrite its activation slot at t+2 modulo 32.
Coincident peers still get both arrivals. Each empty barrier set makes 32
complete phase changes per two-pass product.

Try a second traversal sending a different destination on each step by
rotating the low five bits of t by two, and try issuing X before W.
Compare with a longer unroll and with an alternate pipeline for the last
warpgroup. Holding the second product alone near the roughly 50000-cycle
ordinary control would make the shared result competitive on a
power-limited device. Measure the cycles of the four passes independently,
as input distribution and output storage differ.

pb66b changes the traversal to use floor(t/8) as the local panel,
receiving from n XOR (t mod 8). c and d add the three-arrival protocol to
a and b. e through h issue X first in a,c,b,d respectively. i and j unroll
four instead of two in a and c. k and m remove the delayed group 2
retirement of a and c. The px66 builds add pass counters to a,b,c,d,i,k.
The control for the two products is pairfour, with cr62a2 as the
additional comparison from [returntiming.md](returntiming.md).

`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" check66.cpp -o check66 && ./check66` checked 135168 output tiles, 3670016 K steps, 28672 transfers with 14336 peer copies and 917504 nodes and 4455136 edges of the dependency graphs. The test included 2 passes of 32 steps for each product type and release schedule, including a delayed final retirement and the three-arrival variant. It also checked the bias-free output vector layout and agreement with the packed K channel mapping, both half-panel weight allocations and 256-column coverage on the side. The first 18 builds took 157 to 163 registers with no spills, local loads or stores, or C751 diagnostics. Eight static IGMMA and three WARPGROUP.DEPBAR instructions in the normal loop, twice as many for i and j and only two drains for k and m. CUDA 12.8.93, sm_90a, same flags as [nexttile.md](nexttile.md). For the cycle probe driver as in rd46 but limiting the marks to just the main clusters of 256 passes use the following command.

```
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -Xptxas=-v --cudart shared rd66.cu -L "$root/lib" -ldl -o "$tmp/bin128/rd66"
```

## Results

H100 NVL at the provider default of 310 W, driver 595.112.07, EPYC 9374F.
Before the paired launches the fdb2f20 worker built with CUDA 13.4.92,
sm_90a, passed the 512 public checks and gave 997.390 TOPS median over two
full calls, 59.71% of peak, 1.171% spread, 990 MHz, 308.45 W, 48 C
maximum, mask 0x4, maximum 0.0089 cores. Commands below. The first
comparison of pb66a passed on two inputs. The 21 modules each agreed on
the complete 830472192 bytes for five inputs. The memory check on two more
inputs also confirmed all bytes, zero errors.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
VERIFY=1 RAND=669027 timeout -k2 27 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 pb66a_0124563_8_0
VERIFY=1 RAND=668837 timeout -k2 27 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 pb66a_0124563_8_0 pb66b_0124563_8_0 pb66c_0124563_8_0 pb66d_0124563_8_0 pb66e_0124563_8_0 pb66f_0124563_8_0 pb66g_0124563_8_0 pb66h_0124563_8_0 pb66i_0124563_8_0 pb66j_0124563_8_0 pb66k_0124563_8_0 pb66m_0124563_8_0 beclock0_0124563_8_0 px66a_0124563_8_0 px66b_0124563_8_0 px66c_0124563_8_0 px66d_0124563_8_0 px66i_0124563_8_0 px66k_0124563_8_0
VERIFY=1 RAND=661027 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 pb66a_0124563_8_0 pb66b_0124563_8_0 pb66c_0124563_8_0 pb66d_0124563_8_0 pb66e_0124563_8_0 pb66f_0124563_8_0 pb66g_0124563_8_0 pb66h_0124563_8_0 pb66i_0124563_8_0 pb66j_0124563_8_0 pb66k_0124563_8_0 pb66m_0124563_8_0 beclock0_0124563_8_0 px66a_0124563_8_0 px66b_0124563_8_0 px66c_0124563_8_0 px66d_0124563_8_0 px66i_0124563_8_0 px66k_0124563_8_0
STAMPS=1 RAND=668916 timeout -k3 48 /workspace/scope/rd66 12 8 0 beclock0_0124563_8_0 px66a_0124563_8_0 px66b_0124563_8_0 px66c_0124563_8_0 px66d_0124563_8_0 px66i_0124563_8_0 px66k_0124563_8_0 >data
```

Clock markers over the main 112 blocks. The driver delimited rows with a
literal backslash-n, handled when reading the log. Columns give the mean
start and latest finish over clusters in us, average cycles, highest
per-block average, second half average excluding the last eight passes,
and the four phases. These use the median over eight recordings of the
twelve-launch blocks, sampling the last launch. For the control each of
the four phases is just a residue class of the iteration number, as in
[returntiming.md](returntiming.md).

```
beclock0 -0.0 13741.0 49853.4 49888.5 49861.6 49902.1 49826.8 49827.5 49804.8
px66a -0.1 15159.2 61142.5 61594.5 61064.3 54176.2 54634.5 67158.0 68599.8
px66b -0.1 15213.4 61256.1 61806.0 61186.7 53751.4 54284.8 67529.8 69452.5
px66c -0.1 15132.7 60747.3 61129.5 60637.2 54476.2 55043.5 66127.4 67351.6
px66d -0.1 15236.1 61148.6 61624.5 61085.1 54344.2 54893.9 66766.9 68563.0
px66i -0.1 15152.1 60754.9 61353.0 60582.1 53704.3 54319.6 66787.3 68206.8
px66k -0.1 15071.5 60425.4 60750.5 60421.1 53744.6 54344.6 65925.0 67672.9
```

Even the faster k probe spends about 54000 cycles per tile producing the
intermediate, and over 65000 on the peer copy passes. The three-arrival
protocol in c and d reduces only a small fraction of that time. The
maximum clock gain from any reduction in traffic cannot be determined from
those timings alone. The following direct comparison uses CUDA events
around all 132 blocks. Median TOPS, fraction of 1670.5 peak, whole spread
in percent, mean percent change from pairfour on each forward and reverse
pair, and standard error of these changes. CPU cores not sampled in the
kernel test.

`RAND=666597 timeout -k3 82 /workspace/scope/rd46 14 14 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 pb66a_0124563_8_0 pb66b_0124563_8_0 pb66c_0124563_8_0 pb66d_0124563_8_0 pb66e_0124563_8_0 pb66f_0124563_8_0 pb66g_0124563_8_0 pb66h_0124563_8_0 pb66i_0124563_8_0 pb66j_0124563_8_0 pb66k_0124563_8_0 pb66m_0124563_8_0`

239 samples, 1095.0 MHz, 308.02 W, 58 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| cr62a2_0124563_8_0 | 1002.70 | 60.02 | 3.99 | +0.655 | 0.241 |
| pairfour_0124563_8_0 | 995.83 | 59.61 | 3.26 | +0.000 | 0.000 |
| pb66k_0124563_8_0 | 902.22 | 54.01 | 3.22 | -9.465 | 0.371 |
| pb66i_0124563_8_0 | 898.36 | 53.78 | 4.85 | -9.630 | 0.383 |
| pb66a_0124563_8_0 | 896.54 | 53.67 | 4.92 | -9.991 | 0.252 |
| pb66m_0124563_8_0 | 896.60 | 53.67 | 3.24 | -10.065 | 0.268 |
| pb66j_0124563_8_0 | 896.48 | 53.67 | 2.19 | -10.160 | 0.245 |
| pb66b_0124563_8_0 | 898.07 | 53.76 | 3.03 | -10.217 | 0.163 |
| pb66d_0124563_8_0 | 895.74 | 53.62 | 2.55 | -10.241 | 0.247 |
| pb66c_0124563_8_0 | 892.78 | 53.44 | 4.49 | -10.364 | 0.300 |
| pb66f_0124563_8_0 | 893.09 | 53.46 | 3.41 | -10.460 | 0.272 |
| pb66e_0124563_8_0 | 891.66 | 53.38 | 2.97 | -10.799 | 0.192 |
| pb66h_0124563_8_0 | 889.64 | 53.26 | 3.77 | -10.887 | 0.248 |
| pb66g_0124563_8_0 | 888.68 | 53.20 | 4.11 | -11.019 | 0.221 |

Reverted. The least time lost by a peer kernel was 9.465%, SE 0.371, to
the independent products, and the buffered comparison also beat every peer
version. Neither the tensor command ordering nor the smaller receiving
group fixed the cycle costs. The two versions have a different weight
stream and different shared memory layouts from the controls, so the
results do not isolate the cost of the peer copy alone.
