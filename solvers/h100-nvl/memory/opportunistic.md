# Consuming the fourth producer row during the long launch

## Hypothesis before editing, 2026-12-19 UTC

The fourth producer row of the [sliding middle pair](releaseworker.md) is
not in the rolling buffer. Its 198 full-size intermediate rows are written
to global memory, then read a second time only at the end of the product.
The 20 independent blocks do the same work for other rows from the opening
pass. Try putting a fourth consumer row on 16 of these blocks. The data in
a unique, permanent intermediate row may still be in cache if a producer
precedes its consumer by just a few visits. The existing cooperative
groups and memory layout have good placement for two simultaneous
matrices. Keep their 4 and 3 cluster distribution and all 20 outside
blocks on the second product for the full central pass.

With a shorter opening and closing, it should be possible to extend the
main operation from 198 to 231 steps, covering 687 rows with rolling
storage and up to another 229 with the concurrent side handoff. This might
save a further 0.4 to 0.8% over the buffered pair if the extra handoff is
inexpensive. Unlike the [two-phase attempt](twophases.md) or [six fixed
groups](stationarysix.md), no main group changes assignments or matrices.
Test at different distances between writing and reading, using a distinct
row for every such handoff.

There must be no reliance on a particular scheduling order across streams.
The CUDA 12.8 launch completion event is only a best effort. The
cooperative main kernel never waits on the side. The side can only try a
bounded number of times to get the corresponding completion. In the case
of late or absent data, use a previously completed input to allow the
pair's transfer sequence to drain and skip that block's output. Record the
longest remaining suffix across blocks. After both kernels complete,
replay that suffix for all sixteen columns from the permanent
intermediate. This also repairs any partially computed pair where only one
member missed a publication. Exercise forced misses and test for complete
output coverage when the streams run in either order. The fallback is a
correctness mechanism. Check usage separately. It should seldom activate
when there is actual overlap.

## Scheduling and coverage

The first ordinary 16 steps produce 132 full rows. Four of the independent
blocks consume rows 0 through 57 in four turns of 58 steps. The other
sixteen consume e rows starting at 58, then rows 138+e through 368 from
the new producer handoff. The three ordinary consumer ranks start on the
next six precomputed rows and go on to the 687 rolling rows starting at
369. The nine ordinary closing steps cover 74 rows starting at 64+e. They
consume the last 68-e precomputed rows, the six final rows from the three
rolling producers and the last e rows of the fourth producer rank. That
rank covers 138+e through 368 followed by 138 through 137+e. Main blocks
and the independent sixteen take 231 steps. The remaining four take 232.
The nominal critical path is still 257, with potential overlap of the one
last extra step on the four independent blocks.

Key 700+i is the publication of the fourth rank at producer iteration i. A
side reader that does not observe this publication after 256 attempts
records its remaining step count by atomic maximum at key 1023. From that
step on, its activation sends come from precomputed row zero, with no
writes to the real destination by the affected block. The peer may have
sent a different half. It may also have computed a mixed result, but
cannot write to the real destination until it has itself acquired the
producer's release. This prevents a write racing with the producer's read
of the original activation. The retry pass uses fresh bias and weight
transfers for the first visit regardless of its position in the main loop,
then reuses panels in the usual alternating order. No input from the
output buffer is required after the first product completes.

Use op81a through f for e equal to 2, 4, 6, 8, 12 and 16. Version l uses
32. The side phase is 24. For g and h use e=6 with phase 16 or 0. For i
publish even the terminal rows on rank three with e=4. For j use a single
release per block with e=4. With four-step unrolling, k used 168 registers
and 40 bytes of stack, spill stores and spill loads in the cooperative
kernel. Exclude it. The others used 161 or 162 registers there, 166 in the
side job and 156 or 157 in the retry, no spills, C751x diagnostics or
suspected poll conflicts. CUDA 12.8.93 as in [sharedend.md](sharedend.md).

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check81.cpp -o check81 && ./check81
cases 35 tiles 1182720 stages 18923520 peers 14488320 failures 51984 replay checks 6624768 OK
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" link81.cpp -o link81 && ./link81
acyclic 2 nodes 14074368 cyclic 0 all edges 28272368 peer checks 5884032
```

These host tests used e=4. The first includes all 35 placements, every
valid pair of first misses and every possible replay start. The second
models the cooperative dependency graph, with both notification counts.
The remaining side and retry work cannot block that graph. In separate
verification builds w forces block zero to miss the final transfer with
e=8. x enqueues the entire side job first, y enqueues it last, with e=4
and one probe. Version z forces block 13 to miss at index 137 with e=6.

## GPU checks

H100 NVL at the default 310 W, driver 595.112.07, EPYC 9374F. No clock or
power adjustments. Started with fdb2f20 built for sm_90a using CUDA
13.4.92. All KATs passed. Rates were 1037.900 and 1042.120 TOPS, median
1040.010, 62.26% of nominal, spread 0.406%, 1020 MHz, 308.46 W, 50 C
maximum, mask 0x4, maximum 0.0069 cores. The 48-visit placement test
selected 0123456 on all ten passes.

In the first in-place check rd81 cleared the output before the fresh input
comparison but failed to copy the input back into the aliased buffer. The
candidate op81a therefore differed on essentially every word. Separate
input and output buffers passed in that driver. The corrected rd81b below
restores the input for every comparison, using the same kernel binaries
and seeds as the initial tests.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 815999 1 48 > data
VERIFY=1 RAND=819283 timeout -k2 50 /workspace/scope/rd81 1 3 0 pairfour_0123456_8_0 op81a_0123456_8_0 op81b_0123456_8_0 op81c_0123456_8_0 op81d_0123456_8_0 op81e_0123456_8_0 op81f_0123456_8_0 op81g_0123456_8_0 op81h_0123456_8_0 op81i_0123456_8_0 op81j_0123456_8_0 op81l_0123456_8_0 op81w_0123456_8_0 op81x_0123456_8_0 op81y_0123456_8_0 op81z_0123456_8_0
args=(pairfour_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356;do
    for k in op81a op81b op81c op81d op81e op81f op81g op81h op81i op81j op81l;do args+=("${k}_${o}_8_0");done
done
VERIFY=1 INPLACE=1 RAND=810733 timeout -k2 60 /workspace/scope/rd81b 1 1 0 "${args[@]}"
VERIFY=1 INPLACE=1 RAND=814657 timeout -k2 49 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd81b 1 1 0 pairfour_0123456_8_0 op81a_0123456_8_0 op81b_0123456_8_0 op81c_0123456_8_0 op81d_0123456_8_0 op81e_0123456_8_0 op81f_0123456_8_0 op81g_0123456_8_0 op81h_0123456_8_0 op81i_0123456_8_0 op81j_0123456_8_0 op81l_0123456_8_0 op81w_0123456_8_0 op81x_0123456_8_0 op81y_0123456_8_0 op81z_0123456_8_0
VERIFY=1 INPLACE=1 DIRECT=1 RAND=815545 timeout -k2 50 /workspace/scope/rd81b 1 4 0 pairfour_0123456_8_0 op81a_0123456_8_0 op81b_0123456_8_0 op81c_0123456_8_0 op81d_0123456_8_0 op81e_0123456_8_0 op81f_0123456_8_0 op81g_0123456_8_0 op81h_0123456_8_0 op81i_0123456_8_0 op81j_0123456_8_0 op81l_0123456_8_0 op81w_0123456_8_0 op81x_0123456_8_0 op81y_0123456_8_0 op81z_0123456_8_0
```

All 385 combinations matched the reference on each of two inputs with
830472192 output bytes each. All 770 retry counts were zero. There were no
memcheck errors. Direct launches matched the initial reference plus four
additional inputs. For versions w, x, y and z the retry counts were always
1, 227, 0 and 94 respectively across the separate, memcheck and direct
runs.

## Timing

Use CUDA events on the pair, with a separate input and output as in
[sharedend.md](sharedend.md). Independent control pairfour and existing
buffered lp69a7, both CUDA 12.8.93. Random order then reversed order with
the same input. Change is the mean of paired sums ratios minus one. SE is
in percentage points. Spread is range divided by median. No worker CPU
accounting.

`RAND=814599 timeout -k3 106 /workspace/scope/rd46 18 16 0 pairfour_0123456_8_0 lp69a7_0123456_8_0 op81a_0123456_8_0 op81b_0123456_8_0 op81c_0123456_8_0 op81d_0123456_8_0 op81e_0123456_8_0 op81f_0123456_8_0 op81g_0123456_8_0 op81h_0123456_8_0 op81i_0123456_8_0 op81j_0123456_8_0 op81l_0123456_8_0`

280 samples, 1020.0 MHz, 308.73 W, 61 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| op81a_0123456_8_0 | 1044.13 | 62.50 | 3.55 | +1.103 | 0.282 |
| op81i_0123456_8_0 | 1041.30 | 62.33 | 3.13 | +0.924 | 0.274 |
| lp69a7_0123456_8_0 | 1039.52 | 62.23 | 3.43 | +0.715 | 0.340 |
| op81e_0123456_8_0 | 1035.37 | 61.98 | 2.92 | +0.645 | 0.225 |
| op81d_0123456_8_0 | 1040.46 | 62.28 | 2.43 | +0.636 | 0.320 |
| op81h_0123456_8_0 | 1039.82 | 62.25 | 2.87 | +0.598 | 0.233 |
| op81b_0123456_8_0 | 1035.23 | 61.97 | 4.06 | +0.546 | 0.286 |
| op81j_0123456_8_0 | 1036.97 | 62.08 | 2.05 | +0.492 | 0.246 |
| op81g_0123456_8_0 | 1037.79 | 62.12 | 2.46 | +0.444 | 0.176 |
| op81c_0123456_8_0 | 1035.39 | 61.98 | 3.76 | +0.426 | 0.351 |
| op81l_0123456_8_0 | 1036.08 | 62.02 | 2.43 | +0.425 | 0.248 |
| op81f_0123456_8_0 | 1034.76 | 61.94 | 2.09 | +0.310 | 0.225 |
| pairfour_0123456_8_0 | 1030.18 | 61.67 | 2.88 | +0.000 | 0.000 |

The short comparison favored op81a and i over lp69a7, with substantial
spread. Repeat with longer samples and the buffered control as the
reference. Then use direct launches for a separate check.

`RAND=815933 timeout -k3 186 /workspace/scope/rd46 46 32 0 lp69a7_0123456_8_0 pairfour_0123456_8_0 op81a_0123456_8_0 op81i_0123456_8_0 op81e_0123456_8_0`

525 samples, 990.0 MHz, 309.13 W, 66 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| op81a_0123456_8_0 | 1021.02 | 61.12 | 2.16 | +0.452 | 0.033 |
| op81i_0123456_8_0 | 1019.29 | 61.02 | 2.22 | +0.064 | 0.054 |
| lp69a7_0123456_8_0 | 1016.20 | 60.83 | 1.92 | +0.000 | 0.000 |
| op81e_0123456_8_0 | 1016.28 | 60.84 | 2.45 | -0.118 | 0.053 |
| pairfour_0123456_8_0 | 1008.95 | 60.40 | 2.34 | -0.915 | 0.062 |

The shorter lead of two beats lp69a7 by 0.452%, SE 0.033, in this longer
comparison. The four-row lead with the extra publications is within two
standard errors and the twelve-row lead is behind.

`DIRECT=1 RAND=815620 timeout -k3 128 /workspace/scope/rd46 48 34 0 lp69a7_0123456_8_0 op81a_0123456_8_0 op81i_0123456_8_0`

352 samples, 975.0 MHz, 309.36 W, 66 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| op81a_0123456_8_0 | 1012.18 | 60.59 | 1.05 | +0.217 | 0.062 |
| lp69a7_0123456_8_0 | 1010.35 | 60.48 | 1.35 | +0.000 | 0.000 |
| op81i_0123456_8_0 | 1007.45 | 60.31 | 1.45 | -0.239 | 0.083 |

The direct-launch comparison gave +0.217% for a with SE 0.062. Version i
lost 0.239%, SE 0.083. Continue with the two-row lead as a worker
experiment. The benefit in these tests applies only to the middle pair on
this device. It is not clear how often the fallback might trigger at a
different clock rate.
