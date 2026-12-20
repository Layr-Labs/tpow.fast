# Feeding two consecutive layers

## Hypothesis before editing, 2026-12-19 UTC

The projection in [projectedpair.md](projectedpair.md) did not benefit
from the sliding buffer. Test it upstream of the middle layers instead.
First compute the embedding and layer 1 of 256 tile rows. In the 200-step
cooperative section expand the next two 384-row bands on four dedicated
blocks. Each of the 64 layer 1 blocks computes one output tile per step.
The first 32 layer 2 blocks take two complete rows per step across two 2
by 8 clusters. Another twelve blocks take three rows every four steps in a
3 by 4 group inside the cluster with the embedding. Twenty independent
layer 2 blocks read the first 250 rows. A 32-step ordinary pass on 128
blocks finishes layer 2. At 34+200+32 steps the nominal schedule has the
same length as the existing first and second layers. Keep 398+147 of the
1056 intermediate tile rows in small reusable buffers. The target saving
is about 0.5 to 1% on the pair, or roughly 70 to 140 us at the development
board's sustained clock. Test whole rows and sliding storage, check all
multicast addresses, ownership and dependencies, and compare the entire
second activation before trusting a timing result. No changes to the
mathematical operations.

Before instrumentation, measure whether four embedding blocks can stay
within the consumer iteration, and whether the twelve readers rotating
columns require more time than those with fixed weights. A 1000 cycle
difference per iteration would cost 200000 cycles over the central launch.
Use a clock and global timer pair at the beginning and end of each role,
including the opening and closing passes.

## Design and static checks

The first cooperative prefix covers 220 rows of 192 and the separate
launch handles 36. Of the 256 rows, 250 feed the next side stream, two
seed the 2 by 8 groups and three seed the 3 by 4 group. The last row is
retained. The rolling section covers source rows 256+4i+r for i from 0 to
199. The first two row ranks are consumed one step later except on the
last iteration. The third rank is consumed by the 3 by 4 group in the next
four-step window on three of every four iterations through i=194. Its
other 53 rows, the fourth rank's 200 rows and two final rows join the one
retained row. The suffix reads these 256 compacted rows, restoring the
logical order at its output.

The C++ checker included the exact scheduling helpers. `g++ -std=c++17 -O3
-Wall -Wextra -I solvers/h100-nvl links55a.cpp -o links55a && ./links55a`
passed 245 schedule combinations, 8279040 tiles, 132464640 stage accesses,
82320000 cluster peer checks and the producer/consumer dependency test.
Compared every input of the reader to the writer's exact byte offset
including the remapping of the suffix. The small buffers and all these
probes are outside the worker.

Build flags match [projectedpair.md](projectedpair.md). All modules use
sm_90a and the driver uses --cudart shared. The CUDA 12.8.93 build had no
register spills or stack use. fepr1–6, 8 and 9 used 162 registers in
co_pair, fepr7 used 168. Under CUDA 13.4.92, only fepr2 and fepr3 avoided
spills among the new variants. fepr7 spilled 160 store bytes and 140 load
bytes. The other spilling modules had eight byte frames. No C7519. Use the
12.8 build for this test.

## NVL tests

310 W H100 NVL, EPYC 9454, 570.195.03. Development measurements only. The
fdb2f20 worker first, `REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78
python3 -u /workspace/mirror.py orig`, gave 991.0129 and 994.6045 TOPS,
median 992.809 or 59.43% peak, spread 0.362%, median 982.5 MHz and 308.44
W, 56 C max, mask 0x4, 0.0077 cores max. `timeout -k3 62
/workspace/scope/weights8 10 6 554697 1 48 > data` picked 0145623 ten of
ten times.

fepr0 is the cooperative first product followed by the regular second one.
fepr1 keeps two whole rows for each fast reader rank and six bands for the
embedding. fepr2 and fepr3 use sliding buffers with 4 or 8 trailing
columns. For the other changes start again with fepr1. fepr4 uses four
embedding bands, fepr5 eight, fepr6 swaps phases between slow and fast,
fepr7 unrolls four steps, fepr8 uses three complete rows per fast rank and
fepr9 shortens a preload loop. fetime0 through 2 add timers.

The unroll-four version fepr7 had 786432 wrong words starting at byte
201326592, the beginning of tile row 256. The same failure reproduced with
direct launch and memcheck, which reported no memory error. Remove fepr7.
The graph comparison with the others got as far as the first, successful,
full-buffer comparison of all modules, then timed out. In isolation each
of fepr1 and fepr2 got through the first comparison and four further
inputs before timing out. The control and its instrumented version
completed 16 comparisons. Direct calls of the two new modules matched the
control on 16 comparisons and all twelve remaining modules matched on
seven. This leaves an unresolved correctness risk, independent of speed.
Do not introduce the two-stage schedule into the worker.

```
VERIFY=1 RAND=555821 timeout -k2 26 /workspace/scope/rd55 1 4 0 fepr0_0145623_8_0 fepr1_0145623_8_0 fepr2_0145623_8_0 fepr3_0145623_8_0 fepr4_0145623_8_0 fepr5_0145623_8_0 fepr6_0145623_8_0 fepr7_0145623_8_0 fepr8_0145623_8_0 fepr9_0145623_8_0 fetime0_0145623_8_0 fetime1_0145623_8_0 fetime2_0145623_8_0
VERIFY=1 DIRECT=1 RAND=555821 timeout -k2 32 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd55 1 3 0 fepr0_0145623_8_0 fepr7_0145623_8_0
VERIFY=1 RAND=558926 timeout -k2 32 /workspace/scope/rd55 1 8 0 fepr0_0145623_8_0 fepr1_0145623_8_0 fepr2_0145623_8_0 fepr3_0145623_8_0 fepr4_0145623_8_0 fepr5_0145623_8_0 fepr6_0145623_8_0 fepr8_0145623_8_0 fepr9_0145623_8_0 fetime0_0145623_8_0 fetime1_0145623_8_0 fetime2_0145623_8_0
VERIFY=1 RAND=557425 timeout -k2 14 /workspace/scope/rd55 1 9 0 fepr0_0145623_8_0 fepr1_0145623_8_0
VERIFY=1 RAND=557426 timeout -k2 14 /workspace/scope/rd55 1 9 0 fepr0_0145623_8_0 fepr2_0145623_8_0
VERIFY=1 RAND=557425 timeout -k2 11 /workspace/scope/rd55 1 15 0 fepr0_0145623_8_0 fetime0_0145623_8_0
VERIFY=1 DIRECT=1 RAND=555531 timeout -k2 11 /workspace/scope/rd55 1 15 0 fepr0_0145623_8_0 fepr1_0145623_8_0 fepr2_0145623_8_0
VERIFY=1 DIRECT=1 RAND=557872 timeout -k2 15 /workspace/scope/rd55 1 6 0 fepr0_0145623_8_0 fepr1_0145623_8_0 fepr2_0145623_8_0 fepr3_0145623_8_0 fepr4_0145623_8_0 fepr5_0145623_8_0 fepr6_0145623_8_0 fepr8_0145623_8_0 fepr9_0145623_8_0 fetime0_0145623_8_0 fetime1_0145623_8_0 fetime2_0145623_8_0
```

`VERIFY=1 DIRECT=1 RAND=554821 timeout -k2 28 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd55 1 1 0 fepr0_0145623_8_0 fepr1_0145623_8_0 fepr2_0145623_8_0 fepr4_0145623_8_0 fepr5_0145623_8_0 fepr6_0145623_8_0 fepr8_0145623_8_0 fepr9_0145623_8_0` matched and reported no memcheck errors. The set did not include fepr7, already rejected. The static analysis from [handoff.md](handoff.md), run over co_pair with `python3 ../poll55.py fepr[1-9].sass fetime[12].sass`, found a potential UR10 lifetime overlap only for fepr7. At offset 0x16540 it holds a rank divided by two. The wait loop yields at 0x165a0. This rank is used again at 0x166c0, but the path skipping the poll can also write UR10 before the next synchronization. This is a lead on the data mismatch. It does not explain the graph timeouts. fepr1 and fepr9 produced identical normalized instructions at the main kernel.

### Direct timing

Median effective embedding and two-product TOPS, percent of 1670.5 peak,
full spread, mean gain in successive forward and reverse pairs and
standard error in percentage points. CPU and official spread are
unavailable for these probes.

`DIRECT=1 RAND=551674 timeout -k3 86 /workspace/scope/rd55 26 12 0 fepr0_0145623_8_0 fepr1_0145623_8_0 fepr2_0145623_8_0 fepr3_0145623_8_0 fepr4_0145623_8_0 fepr5_0145623_8_0 fepr6_0145623_8_0 fepr8_0145623_8_0 fepr9_0145623_8_0`

237 samples, 990.0 MHz, 308.67 W, 67 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_0145623_8_0 | 969.75 | 58.05 | 3.00 | +0.000 | 0.000 |
| fepr4_0145623_8_0 | 961.45 | 57.55 | 2.63 | -0.842 | 0.296 |
| fepr2_0145623_8_0 | 951.44 | 56.96 | 3.78 | -1.829 | 0.360 |
| fepr3_0145623_8_0 | 949.14 | 56.82 | 2.78 | -1.848 | 0.318 |
| fepr6_0145623_8_0 | 947.82 | 56.74 | 2.56 | -2.206 | 0.174 |
| fepr1_0145623_8_0 | 945.57 | 56.60 | 3.28 | -2.348 | 0.358 |
| fepr9_0145623_8_0 | 947.11 | 56.70 | 2.28 | -2.385 | 0.157 |
| fepr8_0145623_8_0 | 942.44 | 56.42 | 1.65 | -2.840 | 0.191 |
| fepr5_0145623_8_0 | 942.10 | 56.40 | 1.55 | -3.104 | 0.272 |

`DIRECT=1 STAMPS=1 RAND=556612 timeout -k2 44 /workspace/scope/rd55 10 8 0 fetime0_0145623_8_0 fetime1_0145623_8_0 fetime2_0145623_8_0 >data`

Each line gives the variant, phase, role, number of repeats, median start
and end ms relative to block zero, median mean and high cycle count,
cycles per step (zero for embedding) and MHz from elapsed cycles and time.
Phase 0 roles are main four-row group, two-row group, slow group,
embedding, side and side tail. Phase 1 roles are layer 1, two-row layer 2,
three-row layer 2, embedding and side. Phase 2 roles are main, mid and
side of the final product.

```
fetime0 0 0 8 -0.0 7.146 6971156 6972438 50516 976
fetime0 0 1 8 -0.0 7.139 6964642 6965038 50468 979
fetime0 0 2 8 -0.0 7.08 6914327 6914428 50841 976
fetime0 0 3 8 -0.0 7.088 6899710 6915304 0 976
fetime0 0 4 8 0.356 6.878 6353708 6357984 49638 980
fetime0 0 5 8 0.356 6.827 6358742 6360514 49678 982
fetime0 2 0 8 7.153 13.682 6358641 6367384 49677 977
fetime0 2 1 8 7.158 13.613 6353464 6353592 49636 984
fetime0 2 2 8 7.16 13.687 6357566 6365710 49668 980
fetime1 0 0 8 -0.0 1.776 1758967 1760300 51734 991
fetime1 0 1 8 -0.0 1.773 1756530 1757010 51663 991
fetime1 0 2 8 -0.001 1.682 1667190 1667273 52100 991
fetime1 0 3 8 -0.001 1.719 1689015 1703526 0 991
fetime1 0 4 8 0.098 1.503 1390920 1391590 49676 989
fetime1 0 5 8 0.099 1.707 1591344 1592602 49730 989
fetime1 1 0 8 1.788 12.179 10271862 10275840 51359 990
fetime1 1 1 8 1.788 12.187 10282210 10283602 51411 989
fetime1 1 2 8 1.788 12.132 10228034 10228108 51140 990
fetime1 1 3 8 1.788 12.07 10165938 10166372 0 990
fetime1 1 4 8 1.79 11.851 9955426 9958802 49777 990
fetime1 2 0 8 12.194 13.809 1597272 1598144 49915 990
fetime1 2 1 8 12.199 13.814 1599460 1599540 49983 990
fetime1 2 2 8 12.2 13.812 1595795 1596300 49869 990
fetime2 0 0 8 -0.0 1.801 1759894 1762212 51762 978
fetime2 0 1 8 0.0 1.798 1757768 1758504 51699 980
fetime2 0 2 8 0.0 1.704 1666928 1667078 52092 978
fetime2 0 3 8 0.001 1.743 1689236 1703865 0 978
fetime2 0 4 8 0.099 1.526 1391138 1391963 49684 980
fetime2 0 5 8 0.099 1.719 1591398 1592778 49731 983
fetime2 1 0 8 1.813 12.556 10509070 10514680 52545 976
fetime2 1 1 8 1.813 12.563 10517532 10523064 52588 980
fetime2 1 2 8 1.812 12.502 10451253 10451374 52256 976
fetime2 1 3 8 1.813 12.441 10391270 10391524 0 976
fetime2 1 4 8 1.815 12.031 9955259 9958236 49776 981
fetime2 2 0 8 12.57 14.209 1597237 1598154 49914 977
fetime2 2 1 8 12.574 14.199 1599033 1599134 49970 984
fetime2 2 2 8 12.576 14.213 1596396 1597328 49887 982
```

Dead end. The faster of the two instrumented combinations needs 51359
cycles for each central producer step and 51411 for a two-row consumer.
Both exceed the independent first and second product means of 50516 and
49677. Even the best direct timing, using four embedding bands, lost
0.842%, SE 0.296. Leave out this schedule and the instrumentation.
