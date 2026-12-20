# Three transfer slots with half of each row in shared memory

## Hypothesis before editing, 2026-12-19 UTC

The [complete peer exchange](peerbulk.md) lost about 10% with K128. Both
products had longer intervals than the separate products, but the second
took over 11000 cycles per tile longer than the first. During these
multiplications each block keeps 96 KiB of output and only two transfer
slots. Try adding a third slot of 56 KiB, issuing two steps ahead and
keeping 48 KiB of the output. The other half can go to a small global
scratch area just for the duration of one pair of products. Reuse those
rows across all 64 iterations, after a cluster barrier. A more than
10000-cycle saving on the 60000-cycle average could offset the drop in
clock with a busier tensor pipe and improve on pairfour. Otherwise use
this as a test of how much of the loss in the earlier experiment is caused
by two K128 slots.

On the first pass of the first product, produce the even columns into the
SW64 shared panels in each CTA. For the odd columns write into a 14-row
scratch area, with the original addressing, leaving every even column
unused. Use a cluster barrier between the two complete products and
between row pairs. Every writer fences both address spaces for the
asynchronous proxy before the barrier. Readers of the global half all
request the same K panel in a row of eight blocks. Each reader of the
shared half takes a different K panel as in pb66a. Combine the two
traversal orders by partitioning on bit 1 of the K panel. Keep the two 16
KiB weight senders and all nine arrivals as in the earlier experiment.

As controls, use two slots with and without the mixed storage and three
slots with everything in the same scratch area. Compare draining each
group immediately and letting the third group defer each even release as
before. Use the same complete byte checks and the same pass markers as the
preceding test. Recheck all slot consumers and producers on the host.

## Cases

ph67a/b use the new three-slot schedule including the previous group 2
delayed retirement or draining each step. c/d use two slots. e/f use three
slots and global scratch for both columns, g/h use two slots and global
scratch for both. Take a as a base for all remaining tests. i issues one
step ahead with three slots. j and k unroll by three and six. m reorders
the K panels to handle all shared panels ahead of the other half. n issues
X before the weights. p puts the odd columns in shared memory and q uses
the original 896 rows of global scratch for the odd columns. The global
control pb66a is the earlier full peer copy with a global final result and
no intermediate global reads. pb66k also drains every step. Prefix py67
indicates the clock probe in the same position as px66. All
implementations in the 112 main blocks use fixed rank positions.

Using the 12.8.93 build commands in [peerbulk.md](peerbulk.md), ph67j
produced C7518 on the inner loop. Exclude it. The other fourteen builds
used 157 through 167 registers, no spills or C751x diagnostics. Host
command `g++ -std=c++17 -O3 -Wall -Wextra -I "$src" check67.cpp -o check67
&& ./check67` checked 430080 tiles, 13762560 K steps and 2523136 peer
copies. It checked the combined flags for each of the 15 builds including
the one excluded on static grounds. In the first two full cycles on each
of seven clusters this also examined the incoming bytes, progress and
phase retirement of all three warpgroups, with total 3441165 nodes and
20588288 edges. The wait graphs were acyclic.

## Results

Development GPU, H100 NVL at the default 310 W, driver 595.112.07, Xeon
Platinum 8452Y. All 30 builds agreed on the complete 830472192 bytes for
four inputs, then two more under compute-sanitizer memcheck, zero errors.
The unmodified fdb2f20 worker (CUDA 13.4.92, sm_90a) passed all 512 public
digests and ran after the kernel tests. Limited to 2097152 units per call
this time. The median of two was 995.217 TOPS, 59.58% of rated peak,
spread 0.679%, 952.50 MHz, 308.87 W, 51 C maximum, mask 0x4, maximum
1.7216 cores. All numbers unofficial. Commands in run order including the
kernel comparison below after verification and before the probes.

```
VERIFY=1 RAND=678837 timeout -k2 27 /workspace/scope/rd46 1 3 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 pb66a_0124563_8_0 pb66k_0124563_8_0 ph67a_0124563_8_0 ph67b_0124563_8_0 ph67c_0124563_8_0 ph67d_0124563_8_0 ph67e_0124563_8_0 ph67f_0124563_8_0 ph67g_0124563_8_0 ph67h_0124563_8_0 ph67i_0124563_8_0 ph67k_0124563_8_0 ph67m_0124563_8_0 ph67n_0124563_8_0 ph67p_0124563_8_0 ph67q_0124563_8_0 beclock0_0124563_8_0 px66a_0124563_8_0 py67a_0124563_8_0 py67b_0124563_8_0 py67c_0124563_8_0 py67e_0124563_8_0 py67f_0124563_8_0 py67g_0124563_8_0 py67i_0124563_8_0 py67k_0124563_8_0 py67m_0124563_8_0 py67p_0124563_8_0
STAMPS=1 RAND=678916 timeout -k3 48 /workspace/scope/rd66 6 8 0 beclock0_0124563_8_0 px66a_0124563_8_0 py67a_0124563_8_0 py67b_0124563_8_0 py67c_0124563_8_0 py67e_0124563_8_0 py67f_0124563_8_0 py67g_0124563_8_0 py67i_0124563_8_0 py67k_0124563_8_0 py67m_0124563_8_0 py67p_0124563_8_0 >data
VERIFY=1 RAND=671027 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 pb66a_0124563_8_0 pb66k_0124563_8_0 ph67a_0124563_8_0 ph67b_0124563_8_0 ph67c_0124563_8_0 ph67d_0124563_8_0 ph67e_0124563_8_0 ph67f_0124563_8_0 ph67g_0124563_8_0 ph67h_0124563_8_0 ph67i_0124563_8_0 ph67k_0124563_8_0 ph67m_0124563_8_0 ph67n_0124563_8_0 ph67p_0124563_8_0 ph67q_0124563_8_0 beclock0_0124563_8_0 px66a_0124563_8_0 py67a_0124563_8_0 py67b_0124563_8_0 py67c_0124563_8_0 py67e_0124563_8_0 py67f_0124563_8_0 py67g_0124563_8_0 py67i_0124563_8_0 py67k_0124563_8_0 py67m_0124563_8_0 py67p_0124563_8_0
REPS=1 UNITS=2097152 WARM=0 GATE=55 timeout -k2 35 python3 -u /workspace/mirror.py orig
```

Per-pass probe results in the same format as [peerbulk.md](peerbulk.md)
using the median of eight runs sampling the last of six launches.

```
beclock0 -0.0 13527.7 49847.7 49908.0 49858.6 49889.5 49814.0 49817.6 49809.3
px66a -0.0 14351.9 61169.4 61317.0 61201.5 54231.0 54698.1 67157.5 68562.6
py67a -0.0 14685.8 59266.0 59408.5 59272.4 55981.6 56884.9 61482.6 62667.4
py67b -0.0 15046.8 59002.9 59136.5 59014.9 55636.2 56472.4 61359.4 62523.3
py67c -0.0 15084.6 57370.4 57667.5 57403.7 53481.6 54634.6 59905.0 61450.3
py67e -0.0 15861.8 56560.4 56838.0 56562.6 56206.9 57248.7 55797.5 57020.9
py67f -0.0 15722.5 55901.1 56042.0 55885.0 55448.9 56506.1 55288.3 56336.6
py67g -0.0 15570.8 53789.7 54410.0 53857.2 53190.0 54773.1 52591.8 54660.1
py67i -0.1 15191.4 58291.7 58421.0 58302.2 55118.2 56341.7 60121.3 61572.2
py67k -0.0 14998.9 59055.3 59207.5 59043.1 55554.7 56721.5 61375.4 62533.6
py67m -0.0 15173.0 58572.0 58753.5 58582.0 55719.0 56774.5 60380.0 61412.4
py67p -0.0 15011.1 59665.9 59792.5 59693.2 56181.5 56849.4 62082.4 63549.0
```

The two-slot variant with a global buffer (g) took 53790 cycles per tile,
against 56560 with the extra slot (e). The corresponding hybrid schedules
took 57370 and 59266 cycles. The two-slot global version was still slower
than the independent pair by about 3942 cycles. Moving only half the data
across the cluster reduces the second pass time but leaves both higher
than the control.

The table reports median TOPS, percentage of 1670.5 peak and full spread
for nine samples. Paired mean changes and standard errors use four
complete forward and reverse pairs relative to pairfour. The measurements
cover all 132 blocks. CPU cores unsampled during this kernel test.

`RAND=676597 timeout -k3 44 /workspace/scope/rd46 7 9 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 pb66a_0124563_8_0 pb66k_0124563_8_0 ph67a_0124563_8_0 ph67b_0124563_8_0 ph67c_0124563_8_0 ph67d_0124563_8_0 ph67e_0124563_8_0 ph67f_0124563_8_0 ph67g_0124563_8_0 ph67h_0124563_8_0 ph67i_0124563_8_0 ph67k_0124563_8_0 ph67m_0124563_8_0 ph67n_0124563_8_0 ph67p_0124563_8_0 ph67q_0124563_8_0`

108 samples, 1020.0 MHz, 308.60 W, 46 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0124563_8_0 | 1005.49 | 60.19 | 5.16 | +0.000 | 0.000 |
| cr62a2_0124563_8_0 | 1002.66 | 60.02 | 5.90 | -1.706 | 1.138 |
| ph67g_0124563_8_0 | 904.92 | 54.17 | 6.54 | -10.124 | 0.627 |
| ph67h_0124563_8_0 | 902.27 | 54.01 | 1.86 | -10.686 | 0.689 |
| ph67d_0124563_8_0 | 898.79 | 53.80 | 4.20 | -10.741 | 0.999 |
| ph67c_0124563_8_0 | 905.02 | 54.18 | 6.00 | -10.991 | 0.395 |
| ph67e_0124563_8_0 | 893.52 | 53.49 | 4.48 | -11.359 | 0.629 |
| pb66a_0124563_8_0 | 891.62 | 53.37 | 4.74 | -11.429 | 0.998 |
| ph67a_0124563_8_0 | 886.40 | 53.06 | 7.24 | -11.489 | 0.978 |
| pb66k_0124563_8_0 | 897.23 | 53.71 | 6.33 | -11.665 | 1.320 |
| ph67m_0124563_8_0 | 893.71 | 53.50 | 4.17 | -11.668 | 1.187 |
| ph67i_0124563_8_0 | 884.14 | 52.93 | 6.77 | -11.817 | 0.335 |
| ph67b_0124563_8_0 | 891.94 | 53.39 | 6.67 | -12.008 | 1.467 |
| ph67f_0124563_8_0 | 890.32 | 53.30 | 3.56 | -12.081 | 0.684 |
| ph67q_0124563_8_0 | 877.94 | 52.56 | 5.75 | -12.171 | 1.363 |
| ph67k_0124563_8_0 | 883.23 | 52.87 | 7.45 | -12.404 | 0.217 |
| ph67p_0124563_8_0 | 884.22 | 52.93 | 4.56 | -12.650 | 0.689 |
| ph67n_0124563_8_0 | 880.08 | 52.68 | 4.29 | -12.765 | 0.867 |

Reverted. The least loss of the new variants was 10.124%, SE 0.627. The
short comparison starts on a cold GPU, and only the large effect is clear.
No inference about the relative speed of pairfour and cr62a2 from this
test.
