# Changing both notifications in the layers before projection

## Hypothesis before editing, 2026-12-19 UTC

The late-publication and early-return measurements were made on two
ordinary middle layers. The [projected pair](projectedpair.md) trailed the
independent products on one NVL and gained on another. It spends longer
processing the last tile. In particular it must hold the last input shared
slot until projection has read it. Test each of the two changes alone and
in combination with the projection enabled. If the reader can return space
before the last stages and the writer can publish during the first two
matrix groups, aim for a gain of 0.6 to 1.4% on the pair. That would make
this an option to combine with a separate embedding and first pair.

Leave all arithmetic, row assignments, leader selection for transfers and
projection reduction unchanged. The main four writer groups and three
reader groups still use 198 and 200 steps, respectively. Test the same row
credit counts, with the additional projection safety checks. Compare the
entire 25952256-byte projection buffer against two separate products
before measuring time.

## Setup and dependency checks

CUDA 12.8.93, same flags and rd54 as [projectedpair.md](projectedpair.md).
Use prhead0 for ordinary launches and prhead1 for the original projection
pair. Letter a returns from thread 128 on step 10 after checking
completion of the step 11 request, then the producer publishes from each
warpgroup during the next step 0. Variants p and s move the return to
threads 256 and 160. Variant d keeps the per-warpgroup barrier immediately
after the epilogue and delays only the signal. Variant h uses a single
barrier across 384 threads and one signal per block in place of three.
Variant c moves only the return. Variant r moves only the publication.
Variants e and l use two and six extra slots and move the returns to steps
12 and 8 after checking steps 13 and 9 respectively.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" links71.cpp -o links71 && ./links71
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos71.cpp -o pos71 && ./pos71
```

All nine builds have 158 or 159 registers in co_pair, no spills and no
C751 warnings. Added an edge from the projection operand load in the third
warpgroup and a completion dependency through projection to the checking
model in [releaseworker.md](releaseworker.md). All ten schedules sorted
without cycles. Checked 60928000 nodes and 122150512 edges. The three
buffer lengths and 35 placements cover 3548160 tiles, 56770560 transfers
and 16128000 peer checks.

## Measurements

NVIDIA H100 NVL at the provider default of 310 W, driver 595.112.07, Xeon
Platinum 8452Y. Development-only tests. See
[releaseworker.md](releaseworker.md) for the fdb2f20 baseline on this
board before these tests. The three commands below use CUDA 12.8.93. As in
[projectedpair.md](projectedpair.md), names encode layout, phase increment
and skew. The placement selector favored 4012536 in all ten repeats. The
graph comparison checks all 35 layouts on the nine changes, as well as
both controls on 0124356. Direct launches on 4012536 agreed across all
eleven modules under memcheck with no errors. Compared the complete
25952256 bytes twice in each case.

```
timeout -k3 62 /workspace/scope/weights8 10 6 718003 1 48 > data
mods="pj71a pj71p pj71d pj71h pj71c pj71r pj71s pj71e pj71l"
orders="0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356"
args="prhead0_0124356_8_0 prhead1_0124356_8_0"
for o in $orders; do
    for m in $mods; do
        args="$args ${m}_${o}_8_0"
    done
done
VERIFY=1 RAND=719811 timeout -k2 53 /workspace/scope/rd54 1 1 1 $args
VERIFY=1 DIRECT=1 RAND=719651 timeout -k2 46 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd54 1 1 1 prhead0_4012536_8_0 prhead1_4012536_8_0 pj71a_4012536_8_0 pj71p_4012536_8_0 pj71d_4012536_8_0 pj71h_4012536_8_0 pj71c_4012536_8_0 pj71r_4012536_8_0 pj71s_4012536_8_0 pj71e_4012536_8_0 pj71l_4012536_8_0
```

Measured the median effective rate of the two products including
projection. Spread is full range divided by median. Change is the mean
over ratios of paired sums relative to the first entry in the command. SE
is in percentage points. This test has no host contribution or official
CPU accounting.

`RAND=715963 timeout -k3 92 /workspace/scope/rd54 18 16 1 prhead0_4012536_8_0 prhead1_4012536_8_0 pj71a_4012536_8_0 pj71p_4012536_8_0 pj71d_4012536_8_0 pj71h_4012536_8_0 pj71c_4012536_8_0 pj71r_4012536_8_0 pj71s_4012536_8_0 pj71e_4012536_8_0 pj71l_4012536_8_0`

237 samples, 1065.0 MHz, 308.13 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pj71d_4012536_8_0 | 1043.84 | 62.49 | 3.28 | +1.507 | 0.104 |
| pj71h_4012536_8_0 | 1036.88 | 62.07 | 4.17 | +1.428 | 0.099 |
| pj71c_4012536_8_0 | 1039.38 | 62.22 | 3.70 | +1.286 | 0.206 |
| pj71a_4012536_8_0 | 1038.62 | 62.17 | 3.98 | +1.197 | 0.134 |
| pj71s_4012536_8_0 | 1041.19 | 62.33 | 3.79 | +1.114 | 0.170 |
| pj71l_4012536_8_0 | 1039.46 | 62.22 | 3.34 | +1.083 | 0.176 |
| pj71p_4012536_8_0 | 1041.34 | 62.34 | 4.45 | +1.008 | 0.112 |
| prhead1_4012536_8_0 | 1030.14 | 61.67 | 5.70 | +0.786 | 0.159 |
| pj71r_4012536_8_0 | 1033.05 | 61.84 | 4.65 | +0.536 | 0.168 |
| pj71e_4012536_8_0 | 1026.47 | 61.45 | 4.36 | +0.130 | 0.112 |
| prhead0_4012536_8_0 | 1025.03 | 61.36 | 4.10 | +0.000 | 0.000 |

Compare against the previous projected pair itself in the next run.

`RAND=711942 timeout -k3 102 /workspace/scope/rd54 28 22 1 prhead1_4012536_8_0 prhead0_4012536_8_0 pj71d_4012536_8_0 pj71h_4012536_8_0 pj71c_4012536_8_0 pj71a_4012536_8_0`

265 samples, 1065.0 MHz, 308.14 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pj71c_4012536_8_0 | 1050.07 | 62.86 | 2.45 | +0.179 | 0.176 |
| pj71d_4012536_8_0 | 1051.08 | 62.92 | 3.07 | +0.143 | 0.354 |
| pj71h_4012536_8_0 | 1049.55 | 62.83 | 2.30 | +0.115 | 0.307 |
| prhead1_4012536_8_0 | 1048.63 | 62.77 | 3.40 | +0.000 | 0.000 |
| pj71a_4012536_8_0 | 1048.82 | 62.78 | 1.97 | -0.057 | 0.224 |
| prhead0_4012536_8_0 | 1039.26 | 62.21 | 2.89 | -0.916 | 0.168 |

`RAND=710638 timeout -k3 90 /workspace/scope/rd54 29 22 1 prhead1_4012536_8_0 pj71d_4012536_8_0 pj71c_4012536_8_0 pj71h_4012536_8_0 prhead0_4012536_8_0`

229 samples, 1065.0 MHz, 308.13 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pj71h_4012536_8_0 | 1050.14 | 62.86 | 2.84 | +0.221 | 0.171 |
| prhead1_4012536_8_0 | 1048.98 | 62.79 | 3.08 | +0.000 | 0.000 |
| pj71c_4012536_8_0 | 1048.28 | 62.75 | 1.56 | -0.133 | 0.217 |
| pj71d_4012536_8_0 | 1047.78 | 62.72 | 3.61 | -0.164 | 0.358 |
| prhead0_4012536_8_0 | 1036.35 | 62.04 | 2.86 | -1.139 | 0.272 |

On the first comparison d led prhead0 by 1.507%, SE 0.104, and the
previous projection pair by 0.717%, SE 0.182. On repeat, c led the
independent products by 1.105%, SE 0.102, and the previous pair by only
0.179%, SE 0.176. In the last set only h was faster than prhead1 on
average. Its advantage against the independent products in the three sets
was 1.428%, 1.041% and 1.381%. Treat the gain against the earlier pair as
inconclusive. Keep h, d, c and a for comparison in [full
workers](projectionworker.md).
