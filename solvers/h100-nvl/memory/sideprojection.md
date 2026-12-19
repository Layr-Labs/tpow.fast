# Reading the fourth producer rank in the projection

## Hypothesis before editing, 2026-12-19 UTC

The fourth producer rank can be consumed during the central launch in the
[middle layers](opportunistic.md). The [similar proposed buffer at the
end](projectionrelease.md) should also benefit from shortening the two
ordinary launches and keeping another 229 rows close to their readers.
Projecting one layer into the last 32 columns carries additional work and
a separate output buffer. This may limit the gain. Target 0.4 to 0.9% of
the two square products. Try both one and three completion signals per
block and a few distances on the independent reader.

Keep the additional handoff strictly one-way with a bounded wait. Store
flags in a distinct scratch area. The projected output uses modular
addition. A replay of a partially complete row would double count some
terms. Once both streams join, first reset all partial sums in the missed
suffix of the independent reader. Then run all sixteen output tiles again
at those rows. This works even if a failed reader fed precomputed row zero
into a mixed multicast tile. None of those provisional outputs enter a
different row. Check early execution, a forced failure at one block and
later execution against the independent reference, with memory checking
and all physical group placements.

## Scheduling and checks

The same 16 ordinary, 231 combined and nine ordinary steps as in
[opportunistic.md](opportunistic.md) with a 232nd step on four side
blocks. A reader uses the release count at key 700+i, including the 16 or
48 updates for the preceding producer step. No reader acknowledgement for
this fourth rank. If any reader fails to see the release within 256
probes, it reports its remaining number of visits by atomic maximum to
word 1023, switches its activation multicast to an immutable precomputed
row and continues to the end of the sequence. Its partner can then finish
all its transfers. This does not require the separate per-tile flags or
the suppressed stores used in the ordinary hidden pair. The projection
barrier keeps its existing 8 bytes of shared storage.

For a maximum retry count c, the last c independent rows form [369-c,
369). Each row is 192 by 32 accumulators of 32 bits each. One 128-block
kernel clears exactly these words with one vector of four per thread per
iteration. A second kernel with eight two-block clusters replays all
contributions at those rows. This works even if every other block saw its
release and sent the correct activation. Both operations return
immediately if c is zero. The compact suffix handled by the ordinary pass
ends at row 138+e, where e is the number of initial visits to precomputed
rows. It cannot overlap the replay.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check85.cpp -o check85 && ./check85
cases 35 tiles 1182720 stages 18923520 peers 14488320 failures 52900 replay checks 6741760 OK
```

Checked the two-row lead on the host. Used the same layout test as for
[the middle pair](opportunistic.md), with the projection transfers for
readers and a check of the cleared interval and every pair of first missed
indices in the sum. CUDA 12.8.93 as in
[sharedprojection.md](sharedprojection.md). No spills, C751x diagnostics
or suspected poll conflicts. The combined kernels used 158 to 160
registers per thread, the side kernels 159 and the replay kernels 154.

For rf85a, b, c and d use 2, 4, 8 and 16 precomputed rows, respectively.
Version e changes the phase from 24 to 0 and f to 16. Version g uses
thread 256 for the consumer return. Versions h, i and j use 2, 4 and 8
rows with a single block publication after a CTA barrier. Version k uses a
warpgroup barrier before the next tile instead of after its first step.
Other settings default to a. The four forced paths follow the same w, x, y
and z cases as in [opportunistic.md](opportunistic.md).

## Testing the partial sums

Same stock 310 W NVL and unmodified control as in
[lastrelease.md](lastrelease.md). All ten assignment checks preferred
0124563. Compare 25952256 bytes of accumulators on two inputs at each of
the 35 layouts, followed by memcheck and four more comparisons with direct
launches on the preferred layout.

```
timeout -k3 62 /workspace/scope/weights8 10 6 852372 1 48 > data
args=(prhead0_0124563_8_0 prhead1_0124563_8_0 pj71a_0124563_8_0 pj71h_0124563_8_0)
for order in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for name in rf85a rf85b rf85c rf85d rf85e rf85f rf85g rf85h rf85i rf85j rf85k; do
        args+=("${name}_${order}_8_0")
    done
done
VERIFY=1 RAND=857733 timeout -k2 60 /workspace/scope/rd85 1 1 1 "${args[@]}"
VERIFY=1 RAND=854626 timeout -k2 49 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd85 1 1 1 prhead0_0124563_8_0 prhead1_0124563_8_0 pj71a_0124563_8_0 pj71h_0124563_8_0 rf85a_0124563_8_0 rf85b_0124563_8_0 rf85c_0124563_8_0 rf85d_0124563_8_0 rf85e_0124563_8_0 rf85f_0124563_8_0 rf85g_0124563_8_0 rf85h_0124563_8_0 rf85i_0124563_8_0 rf85j_0124563_8_0 rf85k_0124563_8_0 rf85w_0124563_8_0 rf85x_0124563_8_0 rf85y_0124563_8_0 rf85z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=855024 timeout -k2 50 /workspace/scope/rd85 1 4 1 prhead0_0124563_8_0 prhead1_0124563_8_0 pj71a_0124563_8_0 pj71h_0124563_8_0 rf85a_0124563_8_0 rf85b_0124563_8_0 rf85c_0124563_8_0 rf85d_0124563_8_0 rf85e_0124563_8_0 rf85f_0124563_8_0 rf85g_0124563_8_0 rf85h_0124563_8_0 rf85i_0124563_8_0 rf85j_0124563_8_0 rf85k_0124563_8_0 rf85w_0124563_8_0 rf85x_0124563_8_0 rf85y_0124563_8_0 rf85z_0124563_8_0
```

All 389 builds and placements matched, including four controls. No
unforced replays in 770 observations. Memcheck found zero errors. In both
tests of the 19 entries including the forced cases, all comparisons
matched. The count was 1 for w, 227 for x, 0 for y and 94 for z in each of
seven checks.

## Timing

Use CUDA events on the whole pair, including the 32-channel projection,
with balanced forward and reverse comparisons and no CPU accounting.
References are [the previous projected pair](projectionrelease.md) and
independent prhead0 with the same weights. Change is the average percent
change of the sums in each pair relative to pj71h. SE is in percentage
points.

`RAND=853589 timeout -k3 102 /workspace/scope/rd54 16 16 1 pj71h_0124563_8_0 prhead0_0124563_8_0 pj71a_0124563_8_0 rf85a_0124563_8_0 rf85b_0124563_8_0 rf85c_0124563_8_0 rf85d_0124563_8_0 rf85e_0124563_8_0 rf85f_0124563_8_0 rf85g_0124563_8_0 rf85h_0124563_8_0 rf85i_0124563_8_0 rf85j_0124563_8_0 rf85k_0124563_8_0`

261 samples, 1110.0 MHz, 307.73 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| rf85a_0124563_8_0 | 1072.51 | 64.20 | 1.61 | +0.621 | 0.147 |
| rf85k_0124563_8_0 | 1072.39 | 64.20 | 2.32 | +0.565 | 0.146 |
| rf85g_0124563_8_0 | 1071.08 | 64.12 | 1.43 | +0.518 | 0.183 |
| rf85e_0124563_8_0 | 1071.01 | 64.11 | 1.77 | +0.488 | 0.265 |
| rf85f_0124563_8_0 | 1070.05 | 64.06 | 1.86 | +0.469 | 0.301 |
| rf85h_0124563_8_0 | 1072.55 | 64.21 | 2.87 | +0.368 | 0.174 |
| rf85c_0124563_8_0 | 1067.71 | 63.92 | 1.81 | +0.351 | 0.224 |
| pj71a_0124563_8_0 | 1064.42 | 63.72 | 2.01 | +0.216 | 0.221 |
| rf85b_0124563_8_0 | 1070.01 | 64.05 | 2.88 | +0.161 | 0.231 |
| rf85i_0124563_8_0 | 1069.20 | 64.00 | 3.02 | +0.105 | 0.265 |
| rf85d_0124563_8_0 | 1065.21 | 63.77 | 3.26 | +0.034 | 0.341 |
| pj71h_0124563_8_0 | 1064.76 | 63.74 | 4.30 | +0.000 | 0.000 |
| rf85j_0124563_8_0 | 1065.00 | 63.75 | 3.45 | -0.052 | 0.173 |
| prhead0_0124563_8_0 | 1056.25 | 63.23 | 3.54 | -0.736 | 0.177 |

The simplest handoff a gained 0.621% versus the existing h, with the
largest paired gain in this group. Comparing the medians alone would put
both a and h at 1072.5. Extend the comparison with the top three, the
single publication h and the controls on this board. Test the actual
worker separately.

`RAND=854944 timeout -k3 172 /workspace/scope/rd54 40 28 1 pj71h_0124563_8_0 prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 rf85k_0124563_8_0 rf85g_0124563_8_0`

463 samples, 1110.0 MHz, 307.68 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| rf85h_0124563_8_0 | 1068.62 | 63.97 | 0.97 | +0.610 | 0.071 |
| rf85g_0124563_8_0 | 1067.86 | 63.92 | 0.71 | +0.599 | 0.042 |
| rf85a_0124563_8_0 | 1067.65 | 63.91 | 0.99 | +0.570 | 0.040 |
| rf85k_0124563_8_0 | 1068.07 | 63.94 | 1.10 | +0.565 | 0.060 |
| pj71h_0124563_8_0 | 1061.16 | 63.52 | 1.11 | +0.000 | 0.000 |
| prhead0_0124563_8_0 | 1050.69 | 62.90 | 1.12 | -0.951 | 0.048 |

All four settings improved the previous projection pair in the long
comparison by 0.565 to 0.610%. The ordering within that range is less
certain. Both a and h were also tested in [the worker](lastrelease.md).
Retain those two for combinations on this evidence.
