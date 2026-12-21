# Publishing while starting the following product tile

## Hypothesis before editing, 2026-12-19 UTC

The [memory samples](quarterturn.md) put the established middle pair in
the narrowest range of memory activity. Its earlier [return
signal](returntiming.md) hid the cost of the release by putting it between
the matrix commit for step 10 and the drain. The writer still stores the
whole output and sends its 48 per-row notifications, paying a
device-scoped release before starting any computation in the next
iteration. The last steps of the reader do not take part in the return,
leaving several steps of slack for a writer. Try using some of that
interval to hide the publication. At 1,000 cycles per release a saving of
even a third in every interior iteration would be about 0.5% on the pair.
The risk is higher latency from the last publication to a new consumer and
extra pressure on the first shared-memory stage.

Keep the exact addresses, counter depths, request order and step-10 return
of cr62a2. Move the previous writer's release after the two step-zero
matrix commits of the next tile, before any warpgroup can exit that step.
Keep the final release on the very last epilogue for every writer. Apply
the delay separately to the three warpgroups, preserving the 128-thread
barrier on every publishing group. Try also one release per block with a
block-wide synchronization. No producer of an interior row can require a
consumer of that row before the next request 14, while all publications
occur before issuing that request. Check the wait graph with the new edges
and both boundary iterations. Test all layouts, compare every output byte
with pairfour and check the same input paths under Compute Sanitizer
before considering the change.

The first four tests compiled without C751 diagnostics or spills and 160
to 161 registers. Add the remaining mixtures of publishing groups, and
minor variations of the producer signal time and lane to test the extent
of the available slack. Test after commits for steps 1 and 2 as well as
between request and response, and between response and commit, for step
zero. Isolate leaving the barrier on the epilogue and delaying the atomic
only. The reader may also use thread 256 for the known step-10 return.
Keep other conditions unchanged, including the safety condition on the
parity of that step.

`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links69.cpp -o links69 && ./links69` used the [corrected graph](returnlength.md) for all 35 layouts on each of 20 builds. It included four producing and six consuming iterations, both prefill rows of iterations, the shared rows, the direct output row, local retirements, delayed retirements, the designated signaling group or whole CTA and the final undelayed signal. Acyclic in all 700 cases with 127948800 nodes, 204177120 edges and 43456000 peer checks. No change to the coordinate functions or the 20-slot mask from the checks of cr62a2.

| lp69 | Defer groups by mask | After commits in step | Leader | Scope | Change |
|---|---:|---:|---:|---|---|
| a1 | 1 | 0 | 0 | group | after commit |
| a2 | 2 | 0 | 0 | group | after commit |
| a3 | 3 | 0 | 0 | group | after commit |
| a4 | 4 | 0 | 0 | group | after commit |
| a5 | 5 | 0 | 0 | group | after commit |
| a6 | 6 | 0 | 0 | group | after commit |
| a7 | 7 | 0 | 0 | group | after commit |
| b | 7 | 1 | 0 | group | after commit |
| c | 7 | 2 | 0 | group | after commit |
| d | 7 | 0 | 0 | group | barrier at store |
| e | 7 | 0 | 0 | group | before response |
| f | 7 | 0 | 0 | group | before commit |
| g | 7 | 0 | 32 | group | after commit |
| h | 7 | 0 | 0 | CTA | after commit |
| i | 7 | 0 | 128 | CTA | after commit |
| j | 7 | 0 | 256 | CTA | after commit |
| k | 7 | 0 | 128 | CTA | barrier at store |
| m | 1 | 0 | 32 | group | after commit |
| n | 1 | 0 | 0 | group | barrier at store |
| p | 7 | 0 | 0 | group | thread 256 return |

Bit zero means warpgroup zero. The leader index is relative to that
warpgroup or to the whole block for a CTA signal. A CTA signal waits on
384 threads and requires 16 publications. Every other case waits on 128
threads and requires 48 publications. The earlier reader return uses
thread 128 unless marked otherwise.

The twenty new builds used CUDA 12.8.93, sm_90a and the commands from
[nexttile.md](nexttile.md). Their cooperative kernels used 160 to 162
registers with no C751x diagnostics, spills, local loads or stores. All
had 32 static IGMMA, six WARPGROUP.DEPBAR, seven MEMBAR.ALL.GPU and three
strong GPU reductions, including the final signal. No suspect uniform
register reuse appeared in the yield loops. For a1 through a7 the new
publication in the code was 12 or 13 instructions after the last matrix
instruction and eight before the next drain.

## Measurements

H100 NVL at the provider default of 310 W, driver 595.112.07, Xeon
Platinum 8452Y. CUDA 13.4.92 sm_90a baseline fdb2f20 passed the 512
conformance checks, then two full calls gave 1049.517 TOPS median, 62.83%
of rated peak, spread 0.385%, median SM 1020 MHz, 308.71 W, 47 C maximum,
mask 0x4, maximum 1.7412 cores. The assignment 0124356 was first in all
ten weights8 repetitions at mode 48, 109.4 us median and a 15.77% margin.
The first comparison of 23 modules used a fixed 0124563 on three inputs.
All 702 grid cases including the controls agreed on two inputs. The 23
modules at the selected layout passed the complete byte comparison on two
further inputs under memcheck with zero errors. Every buffer comparison
used 830472192 output bytes. Commands in order.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 690568 1 48 > data
VERIFY=1 RAND=696703 timeout -k2 27 /workspace/scope/rd46 1 2 0 pairfour_0124563_8_0 cr62a2_0124563_8_0 cr62a4_0124563_8_0 lp69a1_0124563_8_0 lp69a2_0124563_8_0 lp69a3_0124563_8_0 lp69a4_0124563_8_0 lp69a5_0124563_8_0 lp69a6_0124563_8_0 lp69a7_0124563_8_0 lp69b_0124563_8_0 lp69c_0124563_8_0 lp69d_0124563_8_0 lp69e_0124563_8_0 lp69f_0124563_8_0 lp69g_0124563_8_0 lp69h_0124563_8_0 lp69i_0124563_8_0 lp69j_0124563_8_0 lp69k_0124563_8_0 lp69m_0124563_8_0 lp69n_0124563_8_0 lp69p_0124563_8_0
orders=(0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356)
variants=(lp69a1 lp69a2 lp69a3 lp69a4 lp69a5 lp69a6 lp69a7 lp69b lp69c lp69d lp69e lp69f lp69g lp69h lp69i lp69j lp69k lp69m lp69n lp69p)
grid_cases=(pairfour_0124356_8_0 cr62a2_0124356_8_0)
for o in "${orders[@]}"; do
  for v in "${variants[@]}"; do grid_cases+=("${v}_${o}_8_0"); done
done
VERIFY=1 RAND=694991 timeout -k2 60 /workspace/scope/rd46 1 1 0 "${grid_cases[@]}"
VERIFY=1 RAND=692384 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 1 0 pairfour_0124356_8_0 cr62a2_0124356_8_0 cr62a4_0124356_8_0 lp69a1_0124356_8_0 lp69a2_0124356_8_0 lp69a3_0124356_8_0 lp69a4_0124356_8_0 lp69a5_0124356_8_0 lp69a6_0124356_8_0 lp69a7_0124356_8_0 lp69b_0124356_8_0 lp69c_0124356_8_0 lp69d_0124356_8_0 lp69e_0124356_8_0 lp69f_0124356_8_0 lp69g_0124356_8_0 lp69h_0124356_8_0 lp69i_0124356_8_0 lp69j_0124356_8_0 lp69k_0124356_8_0 lp69m_0124356_8_0 lp69n_0124356_8_0 lp69p_0124356_8_0
```

Per module, median TOPS over the complete pair, percentage of 1670.5 peak,
whole spread in percent, mean percentage change from pairfour on each
paired forward and reverse order, and standard error of these paired
changes. No CPU sampling for the kernel tests.

Several early timings had double-digit spreads. For the all-warpgroup
delay, a single-block publication, the alternative return lane and the
current control, separately mark the cooperative and side loops as in the
paired layer test in [returntiming.md](returntiming.md). Look for a
reduction of more than 300 cycles on the slower groups. Keep the
uninstrumented comparison separate.

`RAND=694573 timeout -k3 106 /workspace/scope/rd46 13 12 0 pairfour_0124356_8_0 cr62a2_0124356_8_0 cr62a4_0124356_8_0 lp69a1_0124356_8_0 lp69a2_0124356_8_0 lp69a3_0124356_8_0 lp69a4_0124356_8_0 lp69a5_0124356_8_0 lp69a6_0124356_8_0 lp69a7_0124356_8_0 lp69b_0124356_8_0 lp69c_0124356_8_0 lp69d_0124356_8_0 lp69e_0124356_8_0 lp69f_0124356_8_0 lp69g_0124356_8_0 lp69h_0124356_8_0 lp69i_0124356_8_0 lp69j_0124356_8_0 lp69k_0124356_8_0 lp69m_0124356_8_0 lp69n_0124356_8_0 lp69p_0124356_8_0`

277 samples, 1020.0 MHz, 308.75 W, 56 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| lp69p_0124356_8_0 | 1049.55 | 62.83 | 9.87 | +2.358 | 0.837 |
| lp69h_0124356_8_0 | 1051.04 | 62.92 | 7.07 | +2.266 | 0.390 |
| lp69a7_0124356_8_0 | 1051.54 | 62.95 | 3.32 | +1.908 | 0.482 |
| lp69a4_0124356_8_0 | 1045.65 | 62.59 | 17.60 | +1.846 | 1.606 |
| lp69b_0124356_8_0 | 1041.20 | 62.33 | 15.33 | +1.774 | 1.224 |
| lp69d_0124356_8_0 | 1047.12 | 62.68 | 5.56 | +1.542 | 0.357 |
| lp69i_0124356_8_0 | 1048.22 | 62.75 | 2.48 | +1.522 | 0.358 |
| lp69j_0124356_8_0 | 1044.52 | 62.53 | 3.92 | +1.349 | 0.344 |
| lp69n_0124356_8_0 | 1037.53 | 62.11 | 9.54 | +1.328 | 0.868 |
| lp69a1_0124356_8_0 | 1046.29 | 62.63 | 3.12 | +1.279 | 0.394 |
| lp69g_0124356_8_0 | 1044.87 | 62.55 | 2.38 | +1.264 | 0.318 |
| lp69f_0124356_8_0 | 1045.99 | 62.62 | 3.53 | +1.174 | 0.317 |
| lp69a6_0124356_8_0 | 1045.13 | 62.56 | 6.56 | +1.058 | 0.631 |
| cr62a2_0124356_8_0 | 1039.94 | 62.25 | 2.82 | +1.031 | 0.250 |
| lp69a3_0124356_8_0 | 1043.38 | 62.46 | 2.64 | +0.961 | 0.231 |
| lp69a2_0124356_8_0 | 1044.35 | 62.52 | 8.17 | +0.955 | 0.243 |
| cr62a4_0124356_8_0 | 1043.03 | 62.44 | 4.73 | +0.851 | 0.484 |
| lp69a5_0124356_8_0 | 1043.73 | 62.48 | 5.66 | +0.850 | 0.554 |
| lp69e_0124356_8_0 | 1033.99 | 61.90 | 10.00 | +0.825 | 0.587 |
| lp69m_0124356_8_0 | 1041.03 | 62.32 | 3.92 | +0.788 | 0.412 |
| lp69k_0124356_8_0 | 1039.05 | 62.20 | 4.97 | +0.475 | 0.342 |
| pairfour_0124356_8_0 | 1028.41 | 61.56 | 3.15 | +0.000 | 0.000 |
| lp69c_0124356_8_0 | 1026.64 | 61.46 | 2.43 | -0.669 | 0.383 |

Longer repeat of the seven best estimates with a fresh input, same order balancing.

`RAND=695131 timeout -k3 156 /workspace/scope/rd46 36 16 0 pairfour_0124356_8_0 cr62a2_0124356_8_0 cr62a4_0124356_8_0 lp69p_0124356_8_0 lp69h_0124356_8_0 lp69a7_0124356_8_0 lp69a4_0124356_8_0 lp69b_0124356_8_0 lp69d_0124356_8_0 lp69i_0124356_8_0`

425 samples, 1020.0 MHz, 308.74 W, 57 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| lp69d_0124356_8_0 | 1044.91 | 62.55 | 4.87 | +0.765 | 0.377 |
| lp69h_0124356_8_0 | 1045.43 | 62.58 | 1.65 | +0.633 | 0.306 |
| lp69p_0124356_8_0 | 1044.70 | 62.54 | 1.01 | +0.610 | 0.319 |
| lp69a7_0124356_8_0 | 1045.92 | 62.61 | 1.35 | +0.597 | 0.321 |
| lp69i_0124356_8_0 | 1044.91 | 62.55 | 2.43 | +0.576 | 0.371 |
| lp69a4_0124356_8_0 | 1044.47 | 62.52 | 1.46 | +0.316 | 0.341 |
| cr62a2_0124356_8_0 | 1042.57 | 62.41 | 1.78 | +0.239 | 0.299 |
| cr62a4_0124356_8_0 | 1041.96 | 62.37 | 2.05 | +0.207 | 0.279 |
| lp69b_0124356_8_0 | 1041.56 | 62.35 | 2.31 | +0.160 | 0.333 |
| pairfour_0124356_8_0 | 1036.64 | 62.06 | 5.73 | +0.000 | 0.000 |

Relative to cr62a2 within the second comparison, d won eight of eight with
mean +0.525%, SE 0.190. The corresponding figures were seven of eight,
+0.394% and 0.098 for h, seven of eight, +0.371% and 0.132 for p, and six
of eight, +0.358% and 0.191 for a7. Check those four again after the cycle
samples.

### Probe results

The four probes all built with 160 or 161 registers, no spills, C751x
diagnostics or suspected poll conflicts. In fg60w69 the letters z, a, h
and p correspond to cr62a2, lp69a7, lp69h and lp69p. The four probes and
both controls agreed on all output bytes on three inputs. Clock and global
time marks in the final launch of each group of 18, medians over eight
observations.

```
VERIFY=1 RAND=696714 timeout -k2 27 /workspace/scope/rd46 1 2 0 pairfour_0124356_8_0 beclock0_0124356_8_0 fg60w69z_0124356_8_0 fg60w69a_0124356_8_0 fg60w69h_0124356_8_0 fg60w69p_0124356_8_0
STAMPS=1 RAND=696949 timeout -k3 48 /workspace/scope/rd60 18 8 0 beclock0_0124356_8_0 fg60w69z_0124356_8_0 fg60w69a_0124356_8_0 fg60w69h_0124356_8_0 fg60w69p_0124356_8_0 >data
```

Groups 0 to 3, 4 to 6 and the side (7) are on separate lines. The time
columns are average start and latest finish in us, cycle columns are mean,
highest per-block mean, first and last half mean excluding eight visits on
the outside, and the highest group p99. For the buffered tests these are
times of the interior launch alone, excluding the opening and closing
passes on the full grid.

```
beclock0 0 0.0 13123.0 49812.2 49816.0 49781.1 49818.8 50446.0
beclock0 4 0.0 13137.2 49867.3 49909.0 49823.7 49886.3 50598.5
beclock0 7 0.6 13137.3 49803.5 49914.0 49762.5 49819.5 50574.5
fg60w69z 0 0.0 10178.2 50920.6 50926.5 50671.5 50690.9 53459.5
fg60w69z 4 0.0 10232.1 50670.5 50680.5 50673.8 50690.2 51256.5
fg60w69z 7 0.1 10061.6 49755.0 49808.5 49730.5 49735.5 50358.0
fg60w69a 0 0.0 10049.4 50243.4 50248.0 49994.8 50003.8 53423.0
fg60w69a 4 -0.1 10104.4 50012.5 50014.5 49994.3 50004.2 50896.0
fg60w69a 7 0.6 10065.3 49764.5 49818.5 49737.0 49749.5 50325.0
fg60w69h 0 0.0 10053.2 50261.4 50265.5 50015.4 50023.0 53200.0
fg60w69h 4 -0.0 10108.6 50031.8 50033.5 50015.7 50022.0 50904.0
fg60w69h 7 0.4 10065.0 49762.0 49810.5 49731.5 49751.0 50332.0
fg60w69p 0 0.0 10213.3 50276.4 50281.5 50032.8 50042.0 53306.5
fg60w69p 4 -0.0 10269.6 50047.3 50049.0 50033.5 50041.0 50830.5
fg60w69p 7 0.4 10218.5 49762.0 49802.5 49737.5 49742.0 50309.5
```

All three delayed publications shortened the main second-half average by
648 to 687 cycles relative to cr62a2. On this instrumented run, bringing
the two main groups closer to the side group's time shortened the slowest
group time for h and a but left p slightly slower in wall time. The
frequencies and code of stamped builds differ. Keep timing the
uninstrumented versions.

Final uninstrumented comparison against cr62a2 itself, on a fresh input.

`RAND=691701 timeout -k3 110 /workspace/scope/rd46 44 18 0 cr62a2_0124356_8_0 lp69d_0124356_8_0 lp69h_0124356_8_0 lp69p_0124356_8_0 lp69a7_0124356_8_0`

290 samples, 1005.0 MHz, 309.01 W, 58 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| lp69a7_0124356_8_0 | 1040.66 | 62.30 | 1.04 | +0.527 | 0.075 |
| lp69p_0124356_8_0 | 1040.89 | 62.31 | 1.03 | +0.475 | 0.103 |
| lp69h_0124356_8_0 | 1039.97 | 62.25 | 0.65 | +0.463 | 0.039 |
| lp69d_0124356_8_0 | 1039.77 | 62.24 | 1.13 | +0.409 | 0.113 |
| cr62a2_0124356_8_0 | 1034.34 | 61.92 | 0.91 | +0.000 | 0.000 |

Keep for worker tests. All four gained 0.409 to 0.527% over cr62a2 here
and gained in the preceding repeat. They use the full signal delay of all
three warpgroups, even though the number of notifications and placement of
the synchronization differ. Neither a single group nor the longer delay to
step 1 showed an advantage in the previous repeat.
