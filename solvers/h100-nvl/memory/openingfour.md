# Sharing activations in the last four opening blocks, 2026-12-19 UTC

## Hypothesis before editing

The four independent blocks of the [short opening](shortopening.md)
had time to spare at 310 W. The higher-clock [SXM](fastclock.md)
showed a lag of about 54 microseconds on the one-way side path.
[Sharing four ways](fourblocks.md) removed the lag in the projected
pair. Test whether a 1 by 4 cluster can help the opening as well.
A 400-cycle improvement over 256 steps at 1.6 GHz is worth
64 microseconds. The risk is that changing the launch order of
the side stream and the transfer size will expose a slower
cluster elsewhere.

Leave the sixteen other independent readers in 1 by 2 clusters.
Launch a 4-block group on another stream after the cooperative
launch event, joining both streams before replay. Try submitting
the four first and last. Use the same row for all four ranks and
the same previous-row retention on turns as the original worker.
If a block has missed a publication, it sends input from the
immutable dummy row and the post-join suffix covers all ranks
from that iteration onward. The producer never waits for the
independent groups. Force a single-block miss in this new path
to check the suffix. Test on the control and selected fast row
depths, as each can change when the other reaches a wait. Compare
the original column order and a forward walk on the independent
blocks without changing the order of row visits.

## Cases

The original fast rows use 20 rolling slots. The other depths
follow [openingdepth.md](openingdepth.md). First refers to
issuing the four-block grid before the sixteen independent
blocks on the host. Both depend on the cooperative launch
event. A forward walk omits the column reversal on odd rows.

| Build | Fast row case | First | Walk | Force miss | Logical block |
|---|---|---|---|---:|---:|
| af113a | sc94i | yes | alternate | none | – |
| af113b | sc94i | no | alternate | none | – |
| af113c | do112a | yes | alternate | none | – |
| af113d | do112b | yes | alternate | none | – |
| af113e | do112f | yes | alternate | none | – |
| af113f | do112a | no | alternate | none | – |
| af113g | do112b | no | alternate | none | – |
| af113h | do112f | no | alternate | none | – |
| af113i | sc94i | yes | forward | none | – |
| af113j | do112a | yes | forward | none | – |
| af113k | do112b | yes | forward | none | – |
| af113l | do112f | yes | forward | none | – |
| af113x | do112a | yes | alternate | 4 | 19 |
| af113z | do112f | no | alternate | 252 | 16 |

A host test built with `g++ -std=c++17 -O1 -Wall "$f" -o
"$tmp/check113" && "$tmp/check113"` used the actual side
and replay definitions for both kinds of walk. Both passed.
Checked bias banks, input and weight reuse across all turns,
expected byte totals in each transfer, identical input row and
request phase among the four readers, all sixteen different
columns per row, publication keys and every possible suffix
from one to 63 full rows.

## Compiler and resource checks

Compiled with CUDA 12.8.93, CUTLASS v3.9.2, worker and solver include
paths. Command flags were `nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo
--expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared
--cudart shared`. The main paired kernel used 162 to 168 registers.
The builds were free of stack spills and WGMMA serialization.
Scanning disassembly from CUDA 13.4.92 cuobjdump -sass for the
main, side and recovery plus four-block kernels found no
suspect overwrites of live uniform registers on divergent
polling paths.

## Device checks

NVIDIA H100 80GB HBM3 at its stock 700 W, driver 595.112.07, Xeon Platinum
8480+. Development tests only. Initial control from the unmodified solver
on CUDA 13.4.92, using `REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80
python3 -u /workspace/mirror.py orig`. Both calls passed. Median 1,661.094
TOPS or 83.94% of nominal peak, spread 0.114%, 1,620 MHz, 698.52 W, 60 °C
maximum, mask 0x4, maximum 1.7389 CPU cores. The assignment sweep `timeout
-k3 62 /workspace/scope/weights8 10 6 1117537 1 48` picked 4012536 on all
ten rounds.

```
VERIFY=1 DIRECT=1 RAND=1133564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd94 1 1 0 fepr0_4012536_8_0 sc94i_4012536_8_0 do112a_4012536_8_0 do112b_4012536_8_0 do112f_4012536_8_0 af113a_4012536_8_0 af113b_4012536_8_0 af113c_4012536_8_0 af113d_4012536_8_0 af113e_4012536_8_0 af113f_4012536_8_0 af113g_4012536_8_0 af113h_4012536_8_0 af113i_4012536_8_0 af113j_4012536_8_0 af113k_4012536_8_0 af113l_4012536_8_0 af113x_4012536_8_0 af113z_4012536_8_0
VERIFY=1 RAND=1137392 timeout -k2 95 /workspace/scope/rd94 1 1 0 fepr0_4012536_8_0 sc94i_4012536_8_0 do112a_4012536_8_0 do112b_4012536_8_0 do112f_4012536_8_0 $cases
```

For each of 35 assignments of three reader groups to seven
positions, fill the other four positions in increasing order
with 0123 and the reader positions with 456. Use modules
af113a, af113b, af113c, af113d, af113e, af113f, af113g, af113h, af113i,
af113j, af113k, af113l, af113x, af113z in order. Append an underscore,
the seven digits and `_8_0` to each name and concatenate
the lists for all assignments. The memory checker reported
zero errors and all 495 grid entries passed comparison on
the initial input and a new one, checking
830,472,192 bytes on each.

## Recovery counts

Run a separate counter test on the identical binaries with
sc94k replacing af113 in the names so that the driver prints
both retry counts.

```
VERIFY=1 DIRECT=1 RAND=1134437 timeout -k2 45 /workspace/scope/rd94 1 3 0 fepr0_4012536_8_0 sc94i_4012536_8_0 sc94ka_4012536_8_0 sc94kc_4012536_8_0 sc94kd_4012536_8_0 sc94ke_4012536_8_0 sc94kx_4012536_8_0 sc94kz_4012536_8_0
```

All eight workers agreed on the initial input and three more
complete comparisons. Across the four passes, x always retried
63 rows on the group of four after a forced miss on its second
row. The last-row miss on z always retried one. Neither retried
rows on the group of sixteen. Each ordinary kernel including
the sc94i control reported zero retries on both groups.

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1979 TOPS.

`DIRECT=1 RAND=1138321 timeout -k3 135 /workspace/scope/rd55 18 16 0 sc94i_4012536_8_0 fepr0_4012536_8_0 do112a_4012536_8_0 do112b_4012536_8_0 do112f_4012536_8_0 af113a_4012536_8_0 af113b_4012536_8_0 af113c_4012536_8_0 af113d_4012536_8_0 af113e_4012536_8_0 af113f_4012536_8_0 af113g_4012536_8_0 af113h_4012536_8_0 af113i_4012536_8_0 af113j_4012536_8_0 af113k_4012536_8_0 af113l_4012536_8_0`

243 samples, 1575.0 MHz, 698.66 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_4012536_8_0 | 1610.05 | 81.36 | 3.23 | +1.008 | 0.152 |
| sc94i_4012536_8_0 | 1594.41 | 80.57 | 2.92 | +0.000 | 0.000 |
| do112a_4012536_8_0 | 1585.92 | 80.14 | 3.35 | -0.483 | 0.201 |
| af113b_4012536_8_0 | 1586.32 | 80.16 | 1.34 | -0.524 | 0.211 |
| af113f_4012536_8_0 | 1584.16 | 80.05 | 3.40 | -0.644 | 0.185 |
| do112f_4012536_8_0 | 1581.83 | 79.93 | 1.46 | -0.683 | 0.147 |
| af113a_4012536_8_0 | 1582.83 | 79.98 | 3.95 | -0.688 | 0.151 |
| do112b_4012536_8_0 | 1584.71 | 80.08 | 2.63 | -0.735 | 0.137 |
| af113c_4012536_8_0 | 1581.65 | 79.92 | 1.40 | -0.755 | 0.195 |
| af113d_4012536_8_0 | 1580.50 | 79.86 | 2.57 | -0.823 | 0.243 |
| af113g_4012536_8_0 | 1580.69 | 79.87 | 3.71 | -0.886 | 0.234 |
| af113h_4012536_8_0 | 1576.97 | 79.68 | 2.42 | -0.946 | 0.171 |
| af113i_4012536_8_0 | 1578.70 | 79.77 | 1.57 | -1.106 | 0.128 |
| af113j_4012536_8_0 | 1576.63 | 79.67 | 1.79 | -1.162 | 0.165 |
| af113e_4012536_8_0 | 1575.54 | 79.61 | 3.20 | -1.222 | 0.159 |
| af113k_4012536_8_0 | 1574.19 | 79.54 | 1.52 | -1.298 | 0.076 |
| af113l_4012536_8_0 | 1570.89 | 79.38 | 2.15 | -1.577 | 0.158 |

## Decision

The alternate walk with the four blocks launched last, b,
came closest to sc94i at a loss of 0.524% with a standard error
of 0.211 percentage points. Neither reversing launch order nor
combining a separate launch with a longer buffer matched the
original. Keep the 20-block side launch as the main control.
