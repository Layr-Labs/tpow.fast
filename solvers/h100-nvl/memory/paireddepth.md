# Combining extra capacity with wider sharing, 2026-12-19 UTC

## Hypothesis before editing

The [cycle samples](depthcycles.md) resolve two different costs
in the projected pair. For the main computation q saved 660 to
730 cycles per iteration but the four extra blocks took longer
to finish relative to it. Independently t finished those four
blocks about 139 microseconds earlier relative to the writers.
Try the changes together. If the time savings survive, removing
the tail and 500 cycles per step could save 120 microseconds at
1.6 GHz, about 1.5% for this pair and 0.75% across the worker.
Increased intermediate storage and a possible disadvantage at
lower clocks are risks.

Keep the same split of work and independent recovery as sc95a.
Take the cooperative storage and return depth from
[deeperrows.md](deeperrows.md) and use only the auxiliary shape
changes from [fourblocks.md](fourblocks.md). They have disjoint
addresses. Run all layouts, compare both independent controls
and test complete projection buffers with a memory checker before
timing.

## Combined cases

Each main loop has the same addresses and wait graph as the
listed capacity build. It uses storage starting with row tile 318.
The independent pair always uses rows 287 through 317. The
calculation and shape of those two kernels are unchanged from
the listed auxiliary build. In particular both sets of host
iteration checks apply to disjoint arrays.

| Case | Main loop | Columns | Independent pair |
|---|---|---:|---|
| mp111a | dr108a | 22 | ax109c |
| mp111b | dr108b | 24 | ax109c |
| mp111c | dr108c | 28 | ax109c |
| mp111d | dr108d | 30 | ax109c |
| mp111e | dr108e | 32 | ax109c |
| mp111f | dr108f | 36 | ax109c |
| mp111g | dr108a | 22 | ax109f |
| mp111h | dr108b | 24 | ax109f |
| mp111i | dr108e | 32 | ax109f |
| mp111j | dr108a | 22 | ax109g |
| mp111k | dr108b | 24 | ax109g |
| mp111l | dr108e | 32 | ax109g |
| mp111m | dr108a | 22 | ax109j |
| mp111n | dr108b | 24 | ax109j |
| mp111o | dr108e | 32 | ax109j |

The isolated 700 W screen found 22 followed by 14, ax109i,
ahead by 0.627% on average. Add it with capacities 22, 24 and 32
as mp111p, q and r using the same hypothesis.

## Compiler and resource checks

Compiled with CUDA 12.8.93, CUTLASS v3.9.2, worker and solver include
paths. Command flags were `nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo
--expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared
--cudart shared`. The main paired kernel used 158 registers.
The builds were free of stack spills and WGMMA serialization.
Scanning disassembly from CUDA 13.4.92 cuobjdump -sass for the
main, side, recovery and both four-block kernels found no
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
VERIFY=1 DIRECT=1 RAND=1113564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd95 1 1 1 prhead0_0124563_8_0 sc95a_0124563_8_0 dr108a_0124563_8_0 ax109i_0124563_8_0 mp111a_0124563_8_0 mp111b_0124563_8_0 mp111c_0124563_8_0 mp111d_0124563_8_0 mp111e_0124563_8_0 mp111f_0124563_8_0 mp111g_0124563_8_0 mp111h_0124563_8_0 mp111i_0124563_8_0 mp111j_0124563_8_0 mp111k_0124563_8_0 mp111l_0124563_8_0 mp111m_0124563_8_0 mp111n_0124563_8_0 mp111o_0124563_8_0 mp111p_0124563_8_0 mp111q_0124563_8_0 mp111r_0124563_8_0
VERIFY=1 RAND=1117392 timeout -k2 111 /workspace/scope/rd95 1 1 1 prhead0_4012536_8_0 sc95a_4012536_8_0 dr108a_4012536_8_0 ax109i_4012536_8_0 $cases
```

For each of 35 assignments of three reader groups to seven
positions, fill the other four positions in increasing order
with 0123 and the reader positions with 456. Use modules
mp111a, mp111b, mp111c, mp111d, mp111e, mp111f, mp111g, mp111h, mp111i,
mp111j, mp111k, mp111l, mp111m, mp111n, mp111o, mp111p, mp111q, mp111r in
order. Append an underscore,
the seven digits and `_8_0` to each name and concatenate
the lists for all assignments. The memory checker reported
zero errors and all 634 grid entries passed comparison on
the initial input and a new one, checking
25,952,256 bytes on each.

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1118321 timeout -k3 170 /workspace/scope/rd54 18 16 1 sc95a_4012536_8_0 prhead0_4012536_8_0 dr108a_4012536_8_0 ax109i_4012536_8_0 mp111a_4012536_8_0 mp111b_4012536_8_0 mp111c_4012536_8_0 mp111d_4012536_8_0 mp111e_4012536_8_0 mp111f_4012536_8_0 mp111g_4012536_8_0 mp111h_4012536_8_0 mp111i_4012536_8_0 mp111j_4012536_8_0 mp111k_4012536_8_0 mp111l_4012536_8_0 mp111m_4012536_8_0 mp111n_4012536_8_0 mp111o_4012536_8_0 mp111p_4012536_8_0 mp111q_4012536_8_0 mp111r_4012536_8_0`

298 samples, 1590.0 MHz, 698.96 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_4012536_8_0 | 1662.10 | 83.99 | 2.18 | +2.013 | 0.133 |
| mp111p_4012536_8_0 | 1654.67 | 83.61 | 2.23 | +1.386 | 0.153 |
| mp111j_4012536_8_0 | 1654.65 | 83.61 | 2.21 | +1.360 | 0.133 |
| mp111k_4012536_8_0 | 1654.77 | 83.62 | 1.22 | +1.264 | 0.183 |
| mp111a_4012536_8_0 | 1654.05 | 83.58 | 1.44 | +1.237 | 0.135 |
| mp111g_4012536_8_0 | 1654.37 | 83.60 | 2.34 | +1.229 | 0.295 |
| mp111q_4012536_8_0 | 1655.76 | 83.67 | 1.56 | +1.185 | 0.255 |
| mp111r_4012536_8_0 | 1654.34 | 83.59 | 1.48 | +1.177 | 0.139 |
| mp111b_4012536_8_0 | 1654.75 | 83.62 | 2.17 | +1.166 | 0.276 |
| mp111c_4012536_8_0 | 1653.40 | 83.55 | 1.14 | +1.147 | 0.201 |
| mp111h_4012536_8_0 | 1653.63 | 83.56 | 2.34 | +1.068 | 0.306 |
| mp111d_4012536_8_0 | 1651.88 | 83.47 | 1.50 | +1.053 | 0.149 |
| mp111m_4012536_8_0 | 1651.77 | 83.47 | 1.32 | +1.048 | 0.235 |
| mp111i_4012536_8_0 | 1652.28 | 83.49 | 1.52 | +1.037 | 0.242 |
| mp111n_4012536_8_0 | 1652.07 | 83.48 | 1.73 | +1.029 | 0.253 |
| mp111l_4012536_8_0 | 1647.86 | 83.27 | 1.89 | +0.951 | 0.122 |
| mp111f_4012536_8_0 | 1646.81 | 83.21 | 1.32 | +0.754 | 0.213 |
| mp111e_4012536_8_0 | 1646.80 | 83.21 | 1.41 | +0.735 | 0.244 |
| mp111o_4012536_8_0 | 1645.78 | 83.16 | 1.65 | +0.659 | 0.208 |
| ax109i_4012536_8_0 | 1641.20 | 82.93 | 0.86 | +0.514 | 0.176 |
| dr108a_4012536_8_0 | 1635.49 | 82.64 | 1.67 | +0.165 | 0.127 |
| sc95a_4012536_8_0 | 1634.39 | 82.59 | 1.82 | +0.000 | 0.000 |

## Repeat

`RAND=1114363 timeout -k3 118 /workspace/scope/rd54 26 24 1 sc95a_4012536_8_0 prhead0_4012536_8_0 mp111p_4012536_8_0 mp111a_4012536_8_0 mp111q_4012536_8_0 mp111j_4012536_8_0 mp111g_4012536_8_0`

198 samples, 1590.0 MHz, 698.79 W, 72 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_4012536_8_0 | 1661.00 | 83.93 | 3.34 | +1.772 | 0.094 |
| mp111q_4012536_8_0 | 1654.18 | 83.59 | 4.10 | +1.492 | 0.278 |
| mp111j_4012536_8_0 | 1653.94 | 83.57 | 7.04 | +1.315 | 0.057 |
| mp111p_4012536_8_0 | 1650.67 | 83.41 | 4.98 | +1.296 | 0.247 |
| mp111g_4012536_8_0 | 1654.62 | 83.61 | 5.40 | +1.281 | 0.091 |
| mp111a_4012536_8_0 | 1650.83 | 83.42 | 5.26 | +1.203 | 0.248 |
| sc95a_4012536_8_0 | 1632.75 | 82.50 | 3.85 | +0.000 | 0.000 |

## Decision

The combination helps at high clock speed. With 22 columns
and a 2 by 2 cluster on both short runs, forward walk j gained
1.360% and 1.315% on successive measurements. The mixed shape
p gained 1.386% and 1.296%. Even the simpler 1 by 4 on both,
a, gained 1.237% and 1.203%. In isolation the independent
projection still won both comparisons. Recheck j, p, q and a
in the complete worker and include a lower-clock comparison
before deciding how much code is justified.
