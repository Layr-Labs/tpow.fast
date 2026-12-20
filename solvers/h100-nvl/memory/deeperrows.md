# More outstanding rows before projection, 2026-12-19 UTC

## Hypothesis before editing

The [earlier acquire](earlyacquire.md) test lost almost 4% for a
one-step shift and over 7% for a two-step shift on the 700 W
board. This suggests little spare time between receiving one
row and asking for the next. Moving the request in the other
direction delays a needed transfer. Try a longer rolling buffer
in the projected pair, holding the requests and the moments
of publication fixed. With delayed publication, the return after
an extra check of a ready barrier, three-row readers, the new
short grids and the sixteen independent readers, this sequence
has changed from [the two middle layers](returnlength.md).
See also [the original two rows](rollingcolumns.md).

Start with sc95a. Use capacities of 16D+L columns for each
cooperative row. Each step writes 16 columns of width 256, in the
order of the reader's K visits. D is the number of row steps until
a slot is first overwritten. After acquiring the returns for row
i-D, the producer of row i may reuse all 16-L overlapping columns.
The earlier L columns of its destination belonged to row i-D-1,
already consumed by those same readers. Return after verifying
the response of step 15-L, with thread 128 checking it after the
two matrix commits on 14-L. Use only even L and keep both steps
of prefill. With 32 or 64 slots the remainder can also be taken
with one mask. Leave the actual request for step 14 after the
writer acquire. If the extra slack can absorb a 500-cycle wait,
it is worth 77 microseconds per projected pair at 1.6 GHz.
A larger active footprint competes with the two sets of weights.
Too much capacity could remove the energy advantage as well as
the waits. Verify the locations of both panels and dependencies
for all steps before launching.

## Host model

For each configuration I checked both panels of all 16 columns of all
three shared rows on each of 246 written steps. The mapping to 384-row
bands is the same as in the worker. Check the inverse XOR order and both
panel limits. For each overwritten panel the preceding owner must be the
same row rank and panel, with the old column either fully retired on an
earlier iteration or transferred by step 15-L. I also sorted the same
paired dependency graph as in the earlier acquire tests, with the original
acquisition times, the delayed publication and the new overlap sizes.

| Build | D | L | Events | Waits | Physical panels | Overwrite checks |
|---|---:|---:|---:|---:|---:|---:|
| dr108a | 1 | 6 | 23808 | 491 | 132 | 23484 |
| dr108b | 1 | 8 | 23808 | 491 | 144 | 23472 |
| dr108c | 1 | 12 | 23808 | 491 | 168 | 23448 |
| dr108d | 1 | 14 | 23808 | 491 | 180 | 23436 |
| dr108e | 2 | 0 | 23808 | 490 | 192 | 23424 |
| dr108f | 2 | 4 | 23808 | 490 | 216 | 23400 |
| dr108g | 2 | 8 | 23808 | 490 | 240 | 23376 |
| dr108h | 2 | 12 | 23808 | 490 | 264 | 23352 |
| dr108i | 3 | 0 | 23808 | 489 | 288 | 23328 |
| dr108j | 3 | 4 | 23808 | 489 | 312 | 23304 |
| dr108k | 4 | 0 | 23808 | 488 | 384 | 23232 |
| dr108l | 6 | 0 | 23808 | 486 | 576 | 23040 |
| dr108m | 8 | 0 | 23808 | 484 | 768 | 22848 |

## Compiler

The isolated CUDA 12.8.93 build using `nvcc -O3 -std=c++17
-arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v
-Xcompiler=-fPIC -shared --cudart shared` and the worker,
solver and CUTLASS v3.9.2 include paths reported no spills or
WGMMA serialization warnings. All the co_pair kernels used 158
registers. The disassembly scan of all five kernels in every build
found no suspect overwrites of live uniform registers on
divergent polling paths.

## Device checks

NVIDIA H100 80GB HBM3 at the default 700 W, driver 595.112.07, Intel Xeon
Platinum 8480C. Development tests only. Initial control from the
unmodified solver on CUDA 13.4.92, using `REPS=1 UNITS=4194304 WARM=0
GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig`. Both calls
passed. Median 1,675.706 TOPS or 84.67% of nominal peak, spread 0.280%,
1,627.5 MHz, 698.41 W, 51 °C maximum, mask 0x4, maximum 1.7373 CPU cores.
The assignment sweep `timeout -k3 62 /workspace/scope/weights8 10 6
1087537 1 48` picked 0124563 on all ten rounds.

```
VERIFY=1 DIRECT=1 RAND=1083564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd95 1 1 1 prhead0_0124563_8_0 sc95a_0124563_8_0 dr108a_0124563_8_0 dr108b_0124563_8_0 dr108c_0124563_8_0 dr108d_0124563_8_0 dr108e_0124563_8_0 dr108f_0124563_8_0 dr108g_0124563_8_0 dr108h_0124563_8_0 dr108i_0124563_8_0 dr108j_0124563_8_0 dr108k_0124563_8_0 dr108l_0124563_8_0 dr108m_0124563_8_0
VERIFY=1 RAND=1087392 timeout -k2 108 /workspace/scope/rd95 1 1 1 $cases
```

For the grid, include prhead0 and sc95a in order 0124563, then the
thirteen dr108 cases for each of the 35 assignments of three
reader groups out of seven. Encode readers as 456 in order, and
the writers in the remaining four positions as 0123 in order.
The seven digits replace 0124563 in each name above for that group.
Both the initial and next input compare all 25,952,256 bytes,
including the complete projection buffer.

The sanitizer comparison and the layout grid passed. No memory errors were
reported. The grid contained 457 entries, including the two controls.

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1088321 timeout -k3 120 /workspace/scope/rd54 18 16 1 sc95a_0124563_8_0 prhead0_0124563_8_0 dr108a_0124563_8_0 dr108b_0124563_8_0 dr108c_0124563_8_0 dr108d_0124563_8_0 dr108e_0124563_8_0 dr108f_0124563_8_0 dr108g_0124563_8_0 dr108h_0124563_8_0 dr108i_0124563_8_0 dr108j_0124563_8_0 dr108k_0124563_8_0 dr108l_0124563_8_0 dr108m_0124563_8_0`

206 samples, 1605.0 MHz, 698.65 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0124563_8_0 | 1675.16 | 84.65 | 4.09 | +1.898 | 0.137 |
| dr108a_0124563_8_0 | 1651.45 | 83.45 | 1.85 | +0.583 | 0.148 |
| dr108b_0124563_8_0 | 1649.66 | 83.36 | 3.56 | +0.497 | 0.120 |
| dr108e_0124563_8_0 | 1646.35 | 83.19 | 2.85 | +0.389 | 0.146 |
| dr108c_0124563_8_0 | 1650.72 | 83.41 | 4.14 | +0.352 | 0.178 |
| dr108d_0124563_8_0 | 1649.89 | 83.37 | 3.52 | +0.303 | 0.129 |
| dr108f_0124563_8_0 | 1642.56 | 83.00 | 3.85 | +0.158 | 0.129 |
| sc95a_0124563_8_0 | 1644.02 | 83.07 | 0.92 | +0.000 | 0.000 |
| dr108h_0124563_8_0 | 1641.23 | 82.93 | 2.49 | -0.069 | 0.169 |
| dr108g_0124563_8_0 | 1639.22 | 82.83 | 1.72 | -0.141 | 0.170 |
| dr108i_0124563_8_0 | 1639.60 | 82.85 | 1.85 | -0.329 | 0.095 |
| dr108l_0124563_8_0 | 1633.97 | 82.57 | 3.61 | -0.446 | 0.174 |
| dr108k_0124563_8_0 | 1635.02 | 82.62 | 1.39 | -0.476 | 0.113 |
| dr108j_0124563_8_0 | 1636.09 | 82.67 | 3.01 | -0.512 | 0.123 |
| dr108m_0124563_8_0 | 1630.81 | 82.41 | 3.06 | -0.600 | 0.166 |

## Decision

The 22-column case led sc95a by 0.583% with standard error
0.148. Both 24 and 32 also gained. Capacities above 36 showed
negative means. The independent products still led by 1.898%
with standard error 0.137. Larger capacities alone cannot
account for that difference. Test the positive changes together
with a change to the four-block clusters, on the evidence of
[the timing probes](depthcycles.md).
