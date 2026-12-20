# Reusing completed rows on the side path

## Hypothesis before editing, 2026-12-19 UTC

The first longer comparison of [one-way publication](opportunistic.md)
suggests that a lead of two rows can recover time on the pair. Even in
that version all 229 rows are written to separate physical locations. With
timely side readers, a smaller set of locations can be overwritten
repeatedly, potentially reducing writes to device memory. In the 310 W
experiment the target is another 0.3 to 0.6% on the pair. Any slot
decision must cost less than that, especially the atomic instructions,
shared communication and bookkeeping in the activation issuer. Preserve
the final suffix replay even when every side reader starts before the main
grid.

Use four rows at first with an overflow row available for every later
producer iteration. Before storing a row, have each of its 16 blocks try
one acquire load of the count of consumers that completed a row four
visits earlier. Sixteen returns allow the physical slot of that earlier
index modulo four to be reclaimed. A smaller count means the block
proposes the current row's own permanent location. One acquire-release
compare-and-swap per producer block chooses the same location across the
whole row. It is safe to propose reuse even after some previous overflows
because side readers acknowledge in order, and any reader that begins to
miss does not acknowledge that or any later row. The original slot
assigned to a residue cannot be needed again once all 16 have acknowledged
the most recent row with that residue.

Keep producer and consumer counters independent. A producer never waits
for the side grid. A successful reader returns its credit only after all
of its activation reads have retired. A replay after the join uses the
recorded physical indices, and no slot belonging to a row in the replay
suffix can have been reused. Model this including mixed timing among
blocks, rapid overwrites, partial row completion and sticky failure. Test
the fallbacks separately before collecting timing results.

## Host model and variants

```
g++ -std=c++17 -Wall -Wextra -O3 check82.cpp -o check82 && ./check82
18320 cases 4177040 rows 18085 reused 4063691 overflow 52274329 consumer checks 2594076 replayed 60 complete OK
g++ -std=c++17 -Wall -Wextra -O3 turn82.cpp -o turn82 && ./turn82
27480 cases 6265560 rows 42612 reused 6080052 overflow 84637792 consumer checks 3638822 replayed 100 complete OK
g++ -std=c++17 -Wall -Wextra -O3 flat82.cpp -o flat82 && ./flat82
36640 cases 8354080 rows 1086762 reused 7076790 overflow 117001648 consumer checks 4682592 replayed 140 complete OK
```

The first version varied the rates of 16 independent producers and 16
readers, with the first miss at each possible index, starting at index
zero in the fourth rank. Included total failure and total success. It
seldom reached the reuse path. Added faster consumer groups, then
producers that move through the computation together, more like the
cooperative kernel. The last set included over one million reuses. Checked
every overwrite, all returned columns and every necessary replay after
producers finished. All sets used capacities 3, 4, 5, 6 and 8 with two and
four prefills.

Versions of82a through e use 4, 3, 5, 6 and 8 rows. Decide the slot at
step 14. For f and g move it to 10 or 8 with 4 or 5 rows. Return the side
credit after step 15 has arrived, from thread 128 for the preceding tests
or thread 0 and 256 for h and i. j uses four prefills and six rows.
Otherwise keep two prefills. Test codes w, x, y and z use two prefills
with the same forced misses or launch orders as
[opportunistic.md](opportunistic.md). With CUDA 12.8.93 as in that test
the three kernels used 159 to 161, 165 to 167 and 165 registers, no
spills, C751x diagnostics or suspected poll conflicts.

## GPU checks

The same 310 W NVL and unmodified control as in
[sideworker.md](sideworker.md). The placement test chose 0124563 on all
ten passes. The comparison worker reports the number of replayed rows and
reused locations for each run. It also checks the final counts of producer
and consumer completions for every index, the retry count and the choice
of physical address. All regular runs use an in-place input and output and
compare the entire 830472192 bytes against pairfour with a separate
output.

```
timeout -k3 62 /workspace/scope/weights8 10 6 825384 1 48 > data
args=(pairfour_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356;do
    for k in of82a of82b of82c of82d of82e of82f of82g of82h of82i of82j;do args+=("${k}_${o}_8_0");done
done
VERIFY=1 INPLACE=1 RAND=827733 timeout -k2 60 /workspace/scope/rd82 1 1 0 "${args[@]}"
VERIFY=1 INPLACE=1 RAND=824626 timeout -k2 49 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd82 1 1 0 pairfour_0124563_8_0 of82a_0124563_8_0 of82b_0124563_8_0 of82c_0124563_8_0 of82d_0124563_8_0 of82e_0124563_8_0 of82f_0124563_8_0 of82g_0124563_8_0 of82h_0124563_8_0 of82i_0124563_8_0 of82j_0124563_8_0 of82w_0124563_8_0 of82x_0124563_8_0 of82y_0124563_8_0 of82z_0124563_8_0
VERIFY=1 INPLACE=1 DIRECT=1 RAND=825024 timeout -k2 50 /workspace/scope/rd82 1 4 0 pairfour_0124563_8_0 of82a_0124563_8_0 of82b_0124563_8_0 of82c_0124563_8_0 of82d_0124563_8_0 of82e_0124563_8_0 of82f_0124563_8_0 of82g_0124563_8_0 of82h_0124563_8_0 of82i_0124563_8_0 of82j_0124563_8_0 of82w_0124563_8_0 of82x_0124563_8_0 of82y_0124563_8_0 of82z_0124563_8_0
```

All 350 layout and code combinations matched on two inputs. The 14
combinations under memcheck passed both inputs with no errors and the
direct launches passed five inputs. All forced w, x, y and z tests gave 1,
229, 0 and 94 replayed rows respectively. No replay in the unforced
checks. Here are counts over two inputs at each of 35 placements. Return
timing strongly changed the amount of reuse for h, the version with thread
zero sending the signal. Under memcheck the reuse on a fell from 225 of
225 to 45 and 58. Thus the overflow path is also exercised.

```
test samples min-replay max-replay min-reuse median-reuse max-reuse eligible
of82a 70 0 0 225 225.0 225 225
of82b 70 0 0 199 226.0 226 226
of82c 70 0 0 224 224.0 224 224
of82d 70 0 0 223 223.0 223 223
of82e 70 0 0 221 221.0 221 221
of82f 70 0 0 225 225.0 225 225
of82g 70 0 0 224 224.0 224 224
of82h 70 0 0 47 55.0 72 225
of82i 70 0 0 225 225.0 225 225
of82j 70 0 0 221 221.0 221 221
```

## Timing

Use CUDA events on the pair, with separate input and output, randomized
then reversed orders, as in [opportunistic.md](opportunistic.md). Spread
is range over median and the change is the mean of paired sums ratios
minus one. SE is in percentage points. No worker CPU accounting.

`RAND=824599 timeout -k3 99 /workspace/scope/rd46 18 16 0 op81a_0124563_8_0 lp69a7_0124563_8_0 of82a_0124563_8_0 of82b_0124563_8_0 of82c_0124563_8_0 of82d_0124563_8_0 of82e_0124563_8_0 of82f_0124563_8_0 of82g_0124563_8_0 of82h_0124563_8_0 of82i_0124563_8_0 of82j_0124563_8_0`

266 samples, 990.0 MHz, 308.98 W, 58 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| of82g_0124563_8_0 | 1015.74 | 60.80 | 2.21 | +0.903 | 0.331 |
| of82b_0124563_8_0 | 1015.96 | 60.82 | 2.62 | +0.884 | 0.328 |
| of82e_0124563_8_0 | 1012.03 | 60.58 | 3.13 | +0.455 | 0.305 |
| of82j_0124563_8_0 | 1012.97 | 60.64 | 2.87 | +0.432 | 0.223 |
| of82d_0124563_8_0 | 1009.83 | 60.45 | 3.10 | +0.395 | 0.496 |
| of82i_0124563_8_0 | 1009.27 | 60.42 | 4.03 | +0.283 | 0.580 |
| of82a_0124563_8_0 | 1006.50 | 60.25 | 4.30 | +0.242 | 0.450 |
| of82f_0124563_8_0 | 1007.23 | 60.30 | 3.16 | +0.150 | 0.276 |
| of82c_0124563_8_0 | 1010.76 | 60.51 | 3.51 | +0.093 | 0.273 |
| op81a_0124563_8_0 | 1008.25 | 60.36 | 3.34 | +0.000 | 0.000 |
| of82h_0124563_8_0 | 998.89 | 59.80 | 1.45 | -0.866 | 0.274 |
| lp69a7_0124563_8_0 | 997.04 | 59.69 | 3.59 | -0.883 | 0.363 |

The short comparison suggested that the three-slot version b and the
earlier five-slot decision g were worth extending to longer samples.
Include e and j with more rows and the original two buffered controls.

## Longer comparison

`RAND=822212 timeout -k3 211 /workspace/scope/rd46 44 32 0 op81a_0124563_8_0 lp69a7_0124563_8_0 of82g_0124563_8_0 of82b_0124563_8_0 of82e_0124563_8_0 of82j_0124563_8_0`

610 samples, 975.0 MHz, 308.95 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| of82e_0124563_8_0 | 1006.69 | 60.26 | 2.34 | +0.027 | 0.117 |
| op81a_0124563_8_0 | 1007.65 | 60.32 | 2.30 | +0.000 | 0.000 |
| of82g_0124563_8_0 | 1007.56 | 60.31 | 2.88 | -0.002 | 0.166 |
| of82b_0124563_8_0 | 1006.64 | 60.26 | 1.84 | -0.002 | 0.125 |
| of82j_0124563_8_0 | 1005.97 | 60.22 | 2.59 | -0.227 | 0.165 |
| lp69a7_0124563_8_0 | 997.72 | 59.73 | 2.77 | -0.951 | 0.098 |

Both variations b and g matched the fixed locations to within a few
thousandths of a percentage point. The baseline with 198 rolling steps
trailed by almost a percent, confirming the value of the one-way release
on this allocation. Run a second check outside the graph for b and g.

`DIRECT=1 RAND=822981 timeout -k3 112 /workspace/scope/rd46 44 32 0 op81a_0124563_8_0 of82b_0124563_8_0 of82g_0124563_8_0`

306 samples, 990.0 MHz, 309.10 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| op81a_0124563_8_0 | 1009.35 | 60.42 | 2.66 | +0.000 | 0.000 |
| of82b_0124563_8_0 | 1005.23 | 60.18 | 3.34 | -0.298 | 0.265 |
| of82g_0124563_8_0 | 1002.97 | 60.04 | 2.33 | -0.580 | 0.244 |

The direct runs also found no improvement. The costs of agreeing on a
destination and returning credits appear to cancel any savings on this
board. Keep the independent, non-reused locations for subsequent tests.
Abandoned the full [reuse worker](slotworker.md) before performance
testing.
