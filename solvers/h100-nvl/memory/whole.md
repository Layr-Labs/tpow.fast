# Assigning whole panels to alternating senders

## Rationale, 2026-12-18

The measurement in tailgroups.md identified 49,669
cycles on the main group, close to the ideal 49,152.
With four rows and four columns in the cluster
each block sends half of one 24 KiB activation panel
and half of one 32 KiB weight panel at a full step.
It receives 112 KiB. Try sending a whole panel of
one operand and none of the other. The total bytes
must be the same. In a full step 16 multicast requests
replace 32 and 64 remote or local release arrivals
replace 112. Aim to raise clocks enough for 0.4%
higher sustained throughput while preserving the
observed cycles per output tile. Test the ordinary
products and final projection first. Keep the
first, middle and side code as in mixed.md.

### Credits tied to the lifetime of a panel

An earlier experiment with fewer weight senders in
2 by 8 had one intermittent incorrect output. It
issued read credits for a resident weight panel at
the end of the tile and again at the start of the
following tile. That design combined arrivals
from readers of the two operands. Do not copy it.
The new design associates each counter with one
operand only. A producer always supplies the same
four readers for a given physical slot. Every reader
signals exactly once at the end of the lifetime of
the piece it received. Data for the next lifetime
cannot be written until all four releases. No reader
can release that next lifetime before observing the
new data from the same producer. This last property
matters when arrivals from different ranks are
combined in one counter. It prevents a second release
from a fast reader satisfying an outstanding first
release of a slow reader.

For a new activation panel, every rank in its row
releases each slot eight times per iteration. For a
weight reused across the tile boundary, the last read
of steps 14 and 15 is in steps 0 and 1 of the following
iteration. Skip both the release at 14 and 15 and the
corresponding wait at steps 0 and 1. Each weight
slot has seven releases per iteration, toggling
the expected empty parity at each turn. In the
last iteration the last two weight panels are never
overwritten. The ready counts still cover exactly
the newly transferred bytes and the local bias. The
readiness phase is still checked once per step.
Only the lifetime of the remote empty phase changes.
A launch and drain barrier brackets all uses of
cluster shared memory, including the final release.

### Host checks and compilation

```sh
g++ -std=c++17 -Wall -Wextra -O3 -Itg12 -I"$n" panels14.cpp -o check14"$n"
./check14"$n"
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
cuobjdump -sass "$f.so" > "$f.sass"
```

Indices on au0 to au15 encode the chosen assignment.
Select bit 0 or 1 of the row and column coordinates
using the first and second bit of the index. The
activation senders are where these two bits match.
Invert that rule with bit 2 of the index and invert
it again for slot 1 with bit 3. The other column
bit selects the activation panel and the other row
bit selects the weight panel. Each rank receives
two panels of each kind. Separate ac builds use
the same cycle recording as tailgroups.md.

The host checks use the same assignment functions
as the kernels and the original transfer helpers.
For each of 16 builds verify two orders covering all
seven groups with both projection settings and both
slots. Verified 3,670,016 reads, 860,608 fills,
859,712 empty waits and 3,440,640 release arrivals
per build. All agreed on offsets, lifetime, direction,
bytes, initial state and parity. With CUDA 13.4.92
there were no spills or C751 diagnostics on any
of the 20 device builds. The static assignments
used 154 registers and the alternating versions
158 to 160.

### Device tests, 2026-12-18

NVIDIA H100 NVL at 310 W, Xeon Platinum 8452Y,
driver 595.112.07, CUTLASS v3.9.2. The initial
worker orig uses automatic AMX selection and only
skips the initial 175 seconds for development. It
runs an untimed 512-unit test before the comparison.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 72 python3 -u /workspace/mirror.py orig
export LD_LIBRARY_PATH=/workspace/scope:/usr/local/cuda/lib64 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
export LD_LIBRARY_PATH=/workspace/scope:/usr/local/cuda/lib64 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
VERIFY=1 RAND=9405 timeout -k2 42 /workspace/scope/rd9 1 9 0 sx0_0124563_8_0 sx6_0124563_8_0 au0_0124563_8_0 au1_0124563_8_0 au2_0124563_8_0 au3_0124563_8_0 au4_0124563_8_0 au5_0124563_8_0 au6_0124563_8_0 au7_0124563_8_0 au8_0124563_8_0 au9_0124563_8_0 au10_0124563_8_0 au11_0124563_8_0 au12_0124563_8_0 au13_0124563_8_0 au14_0124563_8_0 au15_0124563_8_0 sc0_0124563_8_0 ac0_0124563_8_0 ac3_0124563_8_0 ac8_0124563_8_0 ac11_0124563_8_0
export LD_LIBRARY_PATH=/workspace/scope:/usr/local/cuda/lib64 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
VERIFY=1 RAND=6578 timeout -k2 42 /workspace/scope/rd9 1 9 1 sx0_0124563_8_0 sx6_0124563_8_0 au0_0124563_8_0 au1_0124563_8_0 au2_0124563_8_0 au3_0124563_8_0 au4_0124563_8_0 au5_0124563_8_0 au6_0124563_8_0 au7_0124563_8_0 au8_0124563_8_0 au9_0124563_8_0 au10_0124563_8_0 au11_0124563_8_0 au12_0124563_8_0 au13_0124563_8_0 au14_0124563_8_0 au15_0124563_8_0 sc0_0124563_8_0 ac0_0124563_8_0 ac3_0124563_8_0 ac8_0124563_8_0 ac11_0124563_8_0
export LD_LIBRARY_PATH=/workspace/scope:/usr/local/cuda/lib64 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
for head in 0 1;do
RAND=9925 timeout -k2 30 /workspace/scope/clk13 8 10 "$head" sc0_0124563_8_0 ac0_0124563_8_0 ac3_0124563_8_0 ac8_0124563_8_0 ac11_0124563_8_0 | awk -v head=$head '{print head,$0}' >> data
done
```

| Job | Worker | Inputs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Change % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q14ctl | orig | 2 | 1005.473 | 60.19 | 0.28 | 990.0 | 308.56 | 48 | 0x4 | 1.7426 | +0.000 | 0.000 |

All 22 candidates matched sx0 on nine fresh inputs for
each product, 830,472,192 or 25,952,256 bytes each.
The selector chose 0124563 in nine of ten passes.
The median was 109.8 microseconds. The runner-up was
4501236 with a 13.65% longer median time. Median of
ten observations of mean / maximum cycles per tile
in each group of warpgroups, as in tailgroups.md.

| Projection | Test | Main 0 | Middle 112 | Side 120 | Tail 128 |
|---|---|---:|---:|---:|---:|
| 0 | ac0_0124563_8_0 | 49922 / 50043 | 49742 / 49745 | 49760 / 49767 | 49866 / 49874 |
| 0 | ac11_0124563_8_0 | 49976 / 50074 | 49738 / 49741 | 49760 / 49769 | 49899 / 49922 |
| 0 | ac3_0124563_8_0 | 49887 / 49958 | 49744 / 49747 | 49758 / 49761 | 49876 / 49880 |
| 0 | ac8_0124563_8_0 | 50005 / 50112 | 49740 / 49744 | 49764 / 49766 | 49884 / 49888 |
| 0 | sc0_0124563_8_0 | 49706 / 49780 | 49717 / 49719 | 49761 / 49764 | 49812 / 49816 |
| 1 | ac0_0124563_8_0 | 50905 / 51013 | 50865 / 50868 | 50910 / 50930 | 50970 / 51003 |
| 1 | ac11_0124563_8_0 | 50929 / 51037 | 50855 / 50858 | 50909 / 50927 | 50972 / 51030 |
| 1 | ac3_0124563_8_0 | 50937 / 51036 | 50880 / 50883 | 50910 / 50930 | 50987 / 51006 |
| 1 | ac8_0124563_8_0 | 50917 / 51037 | 50889 / 50891 | 50911 / 50931 | 50975 / 51022 |
| 1 | sc0_0124563_8_0 | 50872 / 50965 | 50899 / 50902 | 50910 / 50928 | 50950 / 50952 |

### Isolated product timing

Use the paired rates and sensor convention from
tailgroups.md. sx6 repeats that experiment's best
ordinary product alongside control sx0. The main
cluster clock counts increased with the new
assignments. The first screen was followed with
a new input and longer timings of the best ordinary
and projection variants.

`RAND=7939 timeout -k3 56 /workspace/scope/rd9 26 10 0 sx0_0124563_8_0 sx6_0124563_8_0 au0_0124563_8_0 au1_0124563_8_0 au2_0124563_8_0 au3_0124563_8_0 au4_0124563_8_0 au5_0124563_8_0 au6_0124563_8_0 au7_0124563_8_0 au8_0124563_8_0 au9_0124563_8_0 au10_0124563_8_0 au11_0124563_8_0 au12_0124563_8_0 au13_0124563_8_0 au14_0124563_8_0 au15_0124563_8_0`

385 sensor samples for the job, median 990.0 MHz, median 308.46 W, maximum 58.0 °C, mask 0x5. Checksum `ea56a746363908d3`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 998.90 | 59.80 | 2.77 | +0.000 | 0.000 |
| 1 | sx6_0124563_8_0 | 997.46 | 59.71 | 2.14 | +0.129 | 0.060 |
| 1 | au0_0124563_8_0 | 985.89 | 59.02 | 3.21 | -0.838 | 0.345 |
| 1 | au1_0124563_8_0 | 995.41 | 59.59 | 3.15 | -0.268 | 0.281 |
| 1 | au2_0124563_8_0 | 995.20 | 59.57 | 3.20 | -0.700 | 0.406 |
| 1 | au3_0124563_8_0 | 984.98 | 58.96 | 3.22 | -0.985 | 0.230 |
| 1 | au4_0124563_8_0 | 983.42 | 58.87 | 2.88 | -0.742 | 0.364 |
| 1 | au5_0124563_8_0 | 983.21 | 58.86 | 3.22 | -1.091 | 0.273 |
| 1 | au6_0124563_8_0 | 992.64 | 59.42 | 3.19 | -0.774 | 0.453 |
| 1 | au7_0124563_8_0 | 989.81 | 59.25 | 3.20 | -0.407 | 0.276 |
| 1 | au8_0124563_8_0 | 988.76 | 59.19 | 3.00 | -0.765 | 0.255 |
| 1 | au9_0124563_8_0 | 984.07 | 58.91 | 3.20 | -1.204 | 0.172 |
| 1 | au10_0124563_8_0 | 986.33 | 59.04 | 3.11 | -0.996 | 0.360 |
| 1 | au11_0124563_8_0 | 985.66 | 59.00 | 3.15 | -0.922 | 0.330 |
| 1 | au12_0124563_8_0 | 987.82 | 59.13 | 3.65 | -0.751 | 0.440 |
| 1 | au13_0124563_8_0 | 981.10 | 58.73 | 2.97 | -1.284 | 0.270 |
| 1 | au14_0124563_8_0 | 991.61 | 59.36 | 2.54 | -0.457 | 0.296 |
| 1 | au15_0124563_8_0 | 982.14 | 58.79 | 3.23 | -1.041 | 0.457 |

`RAND=7939 timeout -k3 56 /workspace/scope/rd9 26 10 1 sx0_0124563_8_0 sx6_0124563_8_0 au0_0124563_8_0 au1_0124563_8_0 au2_0124563_8_0 au3_0124563_8_0 au4_0124563_8_0 au5_0124563_8_0 au6_0124563_8_0 au7_0124563_8_0 au8_0124563_8_0 au9_0124563_8_0 au10_0124563_8_0 au11_0124563_8_0 au12_0124563_8_0 au13_0124563_8_0 au14_0124563_8_0 au15_0124563_8_0`

385 sensor samples for the job, median 990.0 MHz, median 308.46 W, maximum 58.0 °C, mask 0x5. Checksum `f0992b70b0becf94`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1042.65 | 62.42 | 1.84 | +0.000 | 0.000 |
| 1 | sx6_0124563_8_0 | 1040.97 | 62.31 | 2.15 | -0.245 | 0.092 |
| 1 | au0_0124563_8_0 | 1040.16 | 62.27 | 1.49 | -0.592 | 0.230 |
| 1 | au1_0124563_8_0 | 1035.17 | 61.97 | 1.51 | -0.924 | 0.248 |
| 1 | au2_0124563_8_0 | 1033.35 | 61.86 | 1.52 | -1.114 | 0.211 |
| 1 | au3_0124563_8_0 | 1038.53 | 62.17 | 1.75 | -0.578 | 0.136 |
| 1 | au4_0124563_8_0 | 1032.20 | 61.79 | 1.47 | -1.020 | 0.179 |
| 1 | au5_0124563_8_0 | 1039.80 | 62.24 | 1.42 | -0.619 | 0.213 |
| 1 | au6_0124563_8_0 | 1027.33 | 61.50 | 1.54 | -1.285 | 0.311 |
| 1 | au7_0124563_8_0 | 1029.28 | 61.62 | 2.04 | -1.133 | 0.155 |
| 1 | au8_0124563_8_0 | 1039.95 | 62.25 | 1.52 | -0.674 | 0.253 |
| 1 | au9_0124563_8_0 | 1041.28 | 62.33 | 3.16 | +0.000 | 0.160 |
| 1 | au10_0124563_8_0 | 1039.37 | 62.22 | 0.93 | -0.536 | 0.178 |
| 1 | au11_0124563_8_0 | 1038.86 | 62.19 | 1.17 | -0.788 | 0.251 |
| 1 | au12_0124563_8_0 | 1040.19 | 62.27 | 1.40 | -0.326 | 0.097 |
| 1 | au13_0124563_8_0 | 1036.66 | 62.06 | 1.52 | -0.849 | 0.195 |
| 1 | au14_0124563_8_0 | 1039.25 | 62.21 | 0.53 | -0.546 | 0.187 |
| 1 | au15_0124563_8_0 | 1039.93 | 62.25 | 0.51 | -0.464 | 0.184 |

`RAND=8732 timeout -k3 31 /workspace/scope/rd9 42 12 0 sx0_0124563_8_0 sx6_0124563_8_0 au1_0124563_8_0 au9_0124563_8_0`

163 sensor samples for the job, median 1005.0 MHz, median 308.38 W, maximum 58.0 °C, mask 0x5. Checksum `2e666bfdc6f0ac29`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1010.39 | 60.48 | 5.88 | +0.000 | 0.000 |
| 1 | sx6_0124563_8_0 | 1006.67 | 60.26 | 6.11 | -0.786 | 0.318 |
| 1 | au1_0124563_8_0 | 1005.25 | 60.18 | 6.27 | -0.448 | 0.499 |
| 1 | au9_0124563_8_0 | 1001.19 | 59.93 | 5.93 | -0.989 | 0.403 |

`RAND=8732 timeout -k3 31 /workspace/scope/rd9 42 12 1 sx0_0124563_8_0 sx6_0124563_8_0 au1_0124563_8_0 au9_0124563_8_0`

163 sensor samples for the job, median 1005.0 MHz, median 308.38 W, maximum 58.0 °C, mask 0x5. Checksum `35f52dbdf5309d3d`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1043.25 | 62.45 | 8.84 | +0.000 | 0.000 |
| 1 | sx6_0124563_8_0 | 1041.03 | 62.32 | 5.30 | -1.062 | 0.721 |
| 1 | au1_0124563_8_0 | 1034.37 | 61.92 | 3.14 | -1.601 | 0.539 |
| 1 | au9_0124563_8_0 | 1041.28 | 62.33 | 6.29 | -0.833 | 0.264 |


Revert all single-panel assignments. There was no
ordinary product speedup against sx0 and au9 was
even on the initial projection test before losing
0.833% on the repeat. The sx6 configuration from
tailgroups.md also lost on both repeat tests.
Do not change the side kernel or the worker. Since
none of the new versions qualified for full-worker
testing, the failing one-sender input from frontier.md
should be replayed against the retained tg12 on both
CUDA versions.

