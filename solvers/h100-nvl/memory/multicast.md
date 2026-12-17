## 2026-12-17 | H100 development sweeps based on 5aab590

The main grid runs 112 blocks in seven clusters. A weight panel goes to two blocks. Each input panel goes to eight. In the promoted kernel only half of the blocks in each cluster send an activation slice. The other half only send weights. The working hypothesis was that evenly distributing the transfer work could shorten the wait for the slowest producer. A second hypothesis was that the final digest kernel needs more threads for its transpose than for its SHA work.

Experiments ran on Modal NVIDIA H100 80GB HBM3 (700 W, CUDA 12.8.1, CUTLASS v3.9.2, sm_90a). The external test runner builds each arm separately with nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v, links the stock worker and cuBLAS, and runs each worker in a fresh process. The short investigations use 1048576 units with one full control warmup, then rotate through the arms in alternating forward and reverse order. Each round uses one new seed and starting offset for all arms. Checks include CPU digests from tpow-kat, plus comparison of a SHA-256 of the entire output buffer against the first run of the round. The short runs are unofficial. SM clock, CPU usage and a thermal trace were unavailable in this driver. Energy is from NVML and is noisy on short runs. Compare rows within an experiment.

### Short-run medians

#### Sweep 1 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1643.53 | +0.00% | 2.2609 |
| x2 | 1626.25 | -1.05% | 2.2749 |
| d384 | 1635.96 | -0.46% | 2.2669 |
| p0 | 1634.87 | -0.53% | 2.2966 |
| p2 | 1638.89 | -0.28% | 2.2402 |
| normal | 1622.16 | -1.30% | 2.2731 |
| side | 1629.91 | -0.83% | 2.2925 |

#### Sweep 2 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1622.82 | +0.00% | 2.2576 |
| issuer128 | 1619.44 | -0.21% | 2.2610 |
| issuer256 | 1621.16 | -0.10% | 2.2614 |
| unroll2 | 1621.83 | -0.06% | 2.2644 |
| unroll8 | 1619.43 | -0.21% | 2.2673 |
| late | 1319.72 | -18.68% | 1.7944 |
| shared | 1619.95 | -0.18% | 2.2541 |
| fan | 1540.00 | -5.10% | 2.0914 |

#### Sweep 3 on driver 620.70.06

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1618.35 | +0.00% | 2.2549 |
| bias | 1616.06 | -0.14% | 2.2581 |

#### Sweep 4 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1629.79 | +0.00% | 2.2520 |
| pref | 1635.42 | +0.35% | 2.2457 |
| d256 | 1630.61 | +0.05% | 2.2732 |
| d512 | 1639.93 | +0.62% | 2.2480 |

#### Sweep 5 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1640.27 | +0.00% | 2.2635 |
| rev | 1636.42 | -0.23% | 2.2806 |
| nobar | 1639.40 | -0.05% | 2.2729 |
| wt | 1629.48 | -0.66% | 2.2711 |
| flip | 1634.05 | -0.38% | 2.2556 |
| hzero | 1639.85 | -0.03% | 2.2712 |
| half | 1636.92 | -0.20% | 2.2737 |
| off1572864 | 1634.87 | -0.33% | 2.2794 |
| off2621440 | 1637.67 | -0.16% | 2.2640 |
| rev_nobar_off1572864 | 1642.00 | +0.11% | 2.2478 |

#### Sweep 7 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1629.77 | +0.00% | 2.2466 |
| m230s232 | 1624.09 | -0.35% | 2.2596 |
| m138s144 | 1582.15 | -2.92% | 2.2354 |
| m106s104 | 1615.77 | -0.86% | 2.2466 |
| m236s232 | 1628.66 | -0.07% | 2.2483 |
| m198s192 | 1620.66 | -0.56% | 2.2538 |
| m152s144 | 1612.56 | -1.06% | 2.2468 |
| m162s152 | 1621.93 | -0.48% | 2.2668 |
| rr | 1619.48 | -0.63% | 2.2414 |
| odd | 1629.57 | -0.01% | 2.2506 |
| group | 1632.21 | +0.15% | 2.2414 |

#### Sweep 8 on driver 620.70.06

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1625.01 | +0.00% | 2.2572 |
| even | 1632.91 | +0.49% | 2.2520 |
| wfirst | 1632.66 | +0.47% | 2.2681 |
| wide | 1634.43 | +0.58% | 2.2712 |
| wide_wfirst | 1633.24 | +0.51% | 2.2394 |
| cohort | 1615.78 | -0.57% | 2.2569 |
| cohort2 | 1618.09 | -0.43% | 2.2547 |
| cohort_normal | 1593.20 | -1.96% | 2.2762 |
| cohort2_normal | 1598.43 | -1.64% | 2.2640 |
| lazy | 1626.69 | +0.10% | 2.2397 |

#### Sweep 9 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1621.27 | +0.00% | 2.2500 |
| bulk1 | 1624.54 | +0.20% | 2.2426 |
| nozero | 1613.81 | -0.46% | 2.2645 |
| d512_nozero | 1624.42 | +0.19% | 2.2460 |
| wide_d512 | 1623.65 | +0.15% | 2.2554 |
| wide_p0_d512 | 1636.55 | +0.94% | 2.2543 |

#### Sweep 10 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1607.30 | +0.00% | 2.2539 |
| bulk3 | 1605.02 | -0.14% | 2.2636 |
| direct | 1607.03 | -0.02% | 2.2553 |
| wide_scatter | 1614.07 | +0.42% | 2.2473 |
| wide_scatter_d512 | 1619.24 | +0.74% | 2.2784 |
| wide_d512_bulk3 | 1617.18 | +0.61% | 2.2559 |
| wide_d512_bulk1 | 1620.72 | +0.84% | 2.2575 |
| wide_d512_bulk1_hzero | 1616.25 | +0.56% | 2.2778 |
| wide_d512_local | 1603.38 | -0.24% | 2.2544 |
| wide_both_d512 | 1619.87 | +0.78% | 2.2603 |

### Full-size comparison (four rounds, 4194304 units each)

#### Sweep 11 on driver 620.70.10

| Configuration | TOPS | Change | TOPS/W |
| --- | ---: | ---: | ---: |
| ref | 1577.72 | +0.00% | 2.2553 |
| d512 | 1577.52 | -0.01% | 2.2404 |
| wide | 1583.48 | +0.37% | 2.2508 |
| wide_d512 | 1584.19 | +0.41% | 2.2593 |
| wide_p0_d512 | 1585.37 | +0.48% | 2.2578 |
| wide_wfirst_d512 | 1586.09 | +0.53% | 2.2546 |

### How to read the sweeps

Each name describes a change against the control ref. Joined names combine changes. Only wide_p0_d512 was selected for the ranked test. The other variants were discarded or remain inconclusive.

* 1 and 4. x2 uses two activation producers per cluster row. d followed by a number gives the digest block width with 32 units per block. p is the K-panel phase increment per row pair. normal changes the activation L2 hint. side adds a channel-dependent rotation to the side grid. pref moves the W5 prefetch to step eight.
* 2 and 3. issuer changes the issuing thread. unroll changes inner loop unrolling. late issues the next request between commit and wait. shared loads one W5 fragment for all warp groups. fan uses one warp after a block barrier to release each stage. bias caches the two alternating bias vectors.
* 5. rev reverses the panel pairs. nobar omits the post-store warp-group barrier. wt changes the store policy. flip reverses alternate iterations. hzero initializes from the first head instruction. half disables main-grid phase rotation. off sets the accumulator offset.
* 6. A dedicated producer group exceeded the assembler's register budget for a 256-column MMA. Two 128-column instructions compiled. One round on H100 driver 620.70.10 measured 1627.56 for the control and 1589.66 or 1600.44 for a producer group on the first three or all four hidden layers respectively. The single-extra-warp version spilled heavily and measured 90.02. Stopped early.
* 7. m and s give main and side iteration counts. rr, odd and group rotate the issuing thread by step modulo three, step parity and column parity.
* 8. even uses four evenly spaced senders. wfirst requests weights first. wide distributes activations across eight senders. cohort and cohort2 keep a row pair on a single cluster for successive chunks. lazy adds a wait hint.
* 9 and 10. bulk1 and bulk3 combine head reduction writes at block or warp-group level. The first warp-group prototype incorrectly copied 6144 bytes and failed short tests. Corrected to 8192 in sweep 10. direct removes the last warp sync before the group barrier. nozero clears partials during the digest. scatter interleaves panel halves by sender parity. local changes side activation load scope. both alternates issuers.
