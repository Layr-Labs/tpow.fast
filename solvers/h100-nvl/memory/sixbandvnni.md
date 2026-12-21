# Four-edge weight grouping and VNNI cache tiling

## Source and implementation

I started from LotorSec's edd7e3dc, keeping the 4 by 2 returns, and used
0x471's 693ba1e5 schedule as the starting point for the six shared bands.
Both descend from 0x471's 9e74cfee paired returns and dadon's d7b93141
persistent QB8 and overlapping activation buffers on c7188b1 (7d18ca44).
The inherited CPU vector microkernels, TMA movement, WGMMA and deferred
graphs remain in use.

A hardware probe on the NVL indicated that the last and first columns
in a group of four also matter. The old three-edge score omitted that
distance. I added it at position three to both the regular beam and the
rescue search and passed the same parameters to the occupancy queries.
The cycle weights are 35, 28, 35, 28 with 11 for a rotated neighbour and
4 for a straight neighbour. The permutation changes the physical layout,
including the next layer's input order. It leaves every mathematical dot
product unchanged. Reducing the shared prefix to six K256 bands lets L3
reuse the overlapping space after the sixth L4 transfer. The return still
waits for the odd slot. This trades more storage for earlier availability.

The host uses the AVX-512 VNNI path on capable processors. I test nine
ways to process up to 24 units at a time. The candidates include the
original spare-slot traversal and a two-page traversal with 1, 4 or 16
panels per stripe. Each stripe lets multiple row chunks reuse a weight
panel before eviction. Each chunk has its own output slot. Four hidden
layers return to the original page. The search uses the warm model in
tpow_init, in forward then reverse order with a nine-second upper bound.
Each completed 96-unit measurement must agree with the GPU. Only completed
measurements contribute to selection. Real weights and inputs are computed
after the timed request arrives. The single process retains the host
budget guard and the original ordered suffix join.

## Reproduction

Measurements on 21 December 2026 used one NVIDIA H100 NVL at 400 W,
driver 595.91.07, nvcc 13.4.92, sm_90a and the standard sandbox. The
full profile uses a 55 °C gate, two warm-ups and five measured trials,
each with 4,194,304 units. Every full run below passed 512 conformance
units and 7,182 audits. These are local results. No public ranking is
inferred from them.

Run from the benchmark root. The worker and output variables name a
fresh binary and results directory for each variant.

```sh
tools/build-solver.sh solvers/h100-nvl sm_90a "$worker"
target/release/tpow-bench --leaderboard leaderboards/h100-nvl.json --solver "$worker" --out-dir "$out"
```

For rows marked CLI the commands were `yukon setup --track h100-nvl`
and `yukon run --track h100-nvl`. Three-trial screens used the same
direct command with `--warmup 0 --trials 3`. They checked 512 conformance
units and 3,078 audits. Estimated joules are the median of mean board
power times elapsed seconds for each measured trial. This estimate uses
sparse telemetry. The clock and power are the harness medians.

## Full measurements

The controls c7188b1 and c7v use the promoted kernel. A trailing v selects
VNNI even where AMX is present. The p12 and p8 rows use 9e74cfee and
693ba1e5. Edge adds the closing distance and changes the overlap to the
number shown. Both adds the 4 by 2 returns. Tile6v adds the C++ tuner to
both6v. The same worker binary gave the two successive tile6v results.

| Variant | TOPS | Peak % | Spread % | SM MHz | W | Est. J | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| c7188b1 | 1296.093 | 77.5872 | 0.5841 | 1371.12 | 367.77 | 2570.7 | 60.0 | 1.74861 |
| c7188b1 | 1302.016 | 77.9417 | 0.1244 | 1377.6 | 368.73 | 2565.8 | 57.0 | 1.74853 |
| p12 | 1306.074 | 78.1846 | 0.1504 | 1384.0 | 368.38 | 2555.0 | 57.0 | 1.74838 |
| p8 | 1305.787 | 78.1675 | 0.073 | 1382.8 | 367.35 | 2548.4 | 57.0 | 1.74854 |
| p8 | 1305.757 | 78.1656 | 0.0927 | 1384.0 | 368.33 | 2555.7 | 57.0 | 1.74867 |
| p12 | 1305.694 | 78.1619 | 0.1548 | 1381.2 | 368.09 | 2554.0 | 57.0 | 1.74939 |
| c7188b1 | 1301.142 | 77.8893 | 0.0456 | 1378.8 | 368.24 | 2564.1 | 56.0 | 1.74922 |
| edge8 | 1306.539 | 78.2125 | 0.1683 | 1383.4 | 368.19 | 2554.3 | 57.0 | 1.74851 |
| edge12 | 1305.849 | 78.1711 | 0.1151 | 1381.8 | 367.68 | 2551.5 | 57.0 | 1.74834 |
| edge6 | 1306.948 | 78.237 | 0.1212 | 1385.0 | 365.42 | 2534.5 | 56.0 | 1.74857 |
| c7188b1 | 1301.521 | 77.9121 | 0.0637 | 1375.8 | 368.23 | 2563.1 | 56.0 | 1.7483 |
| c7v | 1300.346 | 77.8417 | 0.2218 | 1376.2 | 369.47 | 2572.3 | 56.0 | 1.95483 |
| edge8v | 1305.339 | 78.1406 | 0.1906 | 1384.0 | 368.02 | 2554.0 | 56.0 | 1.95483 |
| edge8v | 1304.561 | 78.0941 | 0.1872 | 1381.2 | 368.57 | 2558.5 | 57.0 | 1.95406 |
| c7v | 1298.642 | 77.7397 | 0.1785 | 1381.78 | 367.27 | 2563.2 | 56.0 | 1.95442 |
| CLI edge6 | 1311.889 | 78.5327 | 0.5029 | 1393.8 | 364.76 | 2522.3 | 55.0 | 1.74976 |
| c7v | 1298.776 | 77.7477 | 0.1764 | 1380.2 | 367.25 | 2562.9 | 56.0 | 1.95445 |
| both6v | 1305.318 | 78.1393 | 0.0713 | 1382.8 | 368.59 | 2558.1 | 56.0 | 1.95522 |
| tile6v | 1311.925 | 78.5349 | 0.1317 | 1390.0 | 367.89 | 2539.1 | 53.0 | 1.95341 |
| tile6v | 1312.459 | 78.5668 | 0.1573 | 1390.6 | 368.27 | 2542.5 | 52.0 | 1.95566 |

The untuned VNNI control ran at 1,298.776 TOPS, and the six-band GPU
changes together reached 1,305.318 in the same sequence. Initializing
the tuner also changed the thermal conditions. The median gate was 44 °C
for both of those workers and 39 °C and 38 °C in the next two runs.
The full difference cannot be assigned to host arithmetic. I kept the
combined version for its repeated full results.

## Development screens and other attempts

| Variant | TOPS | Peak % | Spread % | SM MHz | W | Est. J | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| c7v | 1301.691 | 77.9222 | 0.0667 | 1380.2 | 369.1 | 2569.0 | 56.0 | 1.95398 |
| p8v | 1307.173 | 78.2504 | 0.1318 | 1384.8 | 368.18 | 2553.0 | 56.0 | 1.95408 |
| edge8v | 1307.644 | 78.2786 | 0.3657 | 1384.6 | 369.07 | 2562.1 | 56.0 | 1.95494 |
| both8v | 1306.518 | 78.2112 | 0.112 | 1389.0 | 365.81 | 2534.9 | 56.0 | 1.95503 |
| p8v | 1306.652 | 78.2192 | 0.0216 | 1383.2 | 368.51 | 2555.2 | 56.0 | 1.95422 |
| c7v | 1300.354 | 77.8422 | 0.1045 | 1381.6 | 366.06 | 2550.3 | 56.0 | 1.95341 |
| lane8 | 1306.413 | 78.2049 | 0.0993 | 1384.0 | 367.84 | 2548.5 | 56.0 | 1.74792 |
| both8 | 1306.009 | 78.1807 | 0.0669 | 1385.0 | 368.38 | 2556.3 | 56.0 | 1.74856 |
| edge8 | 1309.271 | 78.376 | 0.2372 | 1387.2 | 365.27 | 2527.6 | 55.0 | 1.74868 |
| col0 | 1308.474 | 78.3283 | 0.0712 | 1384.6 | 368.15 | 2549.6 | 56.0 | 1.74843 |
| joint4 | 1308.456 | 78.3272 | 0.0193 | 1385.8 | 368.55 | 2551.9 | 56.0 | 1.75071 |
| order4 | 1308.728 | 78.3435 | 0.1289 | 1385.2 | 366.98 | 2541.1 | 56.0 | 1.74932 |
| edge8 | 1307.139 | 78.2484 | 0.2775 | 1382.6 | 368.86 | 2551.1 | 56.0 | 1.74903 |
| edge6 | 1295.555 | 77.5549 | 0.4359 | 1371.71 | 368.14 | 2580.2 | 65.0 | 1.7476 |
| combo6 | 1300.721 | 77.8642 | 0.1467 | 1373.8 | 367.93 | 2561.5 | 58.0 | 1.74807 |
| fill6 | 1302.836 | 77.9908 | 0.1487 | 1383.0 | 368.77 | 2562.0 | 57.0 | 1.74862 |
| nat6 | 1304.689 | 78.1017 | 0.2605 | 1384.2 | 368.47 | 2560.6 | 56.0 | 1.74979 |
| both6 | 1308.681 | 78.3406 | 0.166 | 1384.2 | 368.71 | 2553.9 | 56.0 | 1.74901 |
| edge4 | 1306.226 | 78.1937 | 0.4064 | 1383.0 | 368.15 | 2558.0 | 56.0 | 1.74918 |
| edge2 | 1304.862 | 78.112 | 0.2659 | 1385.4 | 367.07 | 2548.7 | 56.0 | 1.74913 |
| edge6 | 1307.345 | 78.2607 | 0.1671 | 1383.4 | 368.27 | 2552.1 | 55.0 | 1.7489 |
| edge8 | 1310.114 | 78.4264 | 0.2708 | 1395.2 | 364.84 | 2522.3 | 55.0 | 1.74971 |
| epochs | 1305.473 | 78.1487 | 0.2312 | 1384.0 | 367.54 | 2550.2 | 56.0 | 1.74928 |
| strip2 | 1305.107 | 78.1267 | 0.1364 | 1384.2 | 368.17 | 2555.1 | 56.0 | 1.74877 |
| strip4 | 1305.482 | 78.1492 | 0.1785 | 1384.2 | 366.0 | 2543.5 | 56.0 | 1.74834 |
| strip6 | 1305.622 | 78.1576 | 0.1135 | 1386.0 | 367.75 | 2551.9 | 55.0 | 1.74886 |
| early10 | 1305.968 | 78.1783 | 0.2554 | 1386.0 | 367.89 | 2552.9 | 56.0 | 1.74876 |
| early4p | 1306.379 | 78.2029 | 0.119 | 1385.0 | 368.25 | 2553.4 | 55.0 | 1.74761 |
| edge8 | 1307.325 | 78.2595 | 0.3232 | 1384.4 | 367.84 | 2545.5 | 56.0 | 1.74779 |
| edge6 | 1308.773 | 78.3462 | 0.3632 | 1387.2 | 367.39 | 2543.3 | 55.0 | 1.7488 |
| fixed6 | 1307.827 | 78.2896 | 0.1464 | 1384.8 | 368.08 | 2548.6 | 56.0 | 1.74955 |
| direct6 | 1307.992 | 78.2994 | 0.2556 | 1384.0 | 368.05 | 2546.5 | 56.0 | 1.74833 |
| xor6l4 | 1306.345 | 78.2008 | 0.0402 | 1383.0 | 367.56 | 2549.1 | 56.0 | 1.74901 |
| twin6lo | 1305.912 | 78.1749 | 0.1048 | 1384.8 | 367.4 | 2549.8 | 56.0 | 1.74843 |
| stride6lo | 1306.194 | 78.1918 | 0.1037 | 1380.2 | 367.7 | 2551.9 | 55.0 | 1.74881 |
| self6lo | 1305.512 | 78.151 | 0.145 | 1384.8 | 367.42 | 2549.7 | 55.0 | 1.74921 |
| edge6 | 1307.111 | 78.2467 | 0.1574 | 1382.8 | 367.85 | 2549.7 | 56.0 | 1.74859 |

The column-only and joint ordering experiments (col0, joint4 and order4)
tested whether physical K neighbours added useful information. They were
within the control variation. Lane8 and both8 tested the four-by-two
mapping. Native embedding byte order (nat6), extra shared refills (fill6)
and their combination (combo6) did not establish a repeatable gain.
That sequence also started unusually hot. I dropped two- and four-band
overlaps. Changing the first activation ring and credit schedule (epochs,
strip and early), varying fixed or direct returns and remapping the
sixteen-CTA peers (xor, twin, stride and self) did not improve the
control consistently. These experiments were reverted. Carrying 4, 8
or 16 projection words into the next tile introduced 64, 64 and 80
bytes of stack respectively, so I dropped all three before ranking.

## Independent checks

A separate 700 W H100 SXM comparison checked all output bytes on 37
requests totalling 9,874,688 units against c7188b1, including repeated
requests, different seeds and offset boundaries. The same worker hash
was tested on the NVL. All nine CPU layouts matched independent CPU
reference data for sizes 1 through 24. The 192-unit CPU-only tests reduced
the best median from 241.139 to 216.072 ms on one host and from 220.935
to 217.885 ms on another. Those measurements apply only to the CPU code.
The panel enumeration covered all 216 layout and length combinations.
An integer model checked the Y3 ring and packed score bounds. Separate
Lean proofs checked the exact channel permutations and accumulator
bounds. They do not model CUDA scheduling or compiler lowering.
