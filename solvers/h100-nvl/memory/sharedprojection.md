# Sharing the end row in the pair with projection

## Hypothesis before changes, 2026-12-19 UTC

The [projection worker](projectionworker.md) lost about 0.46% to the
independent products on the higher-clock device, though it was a little
faster than the separate products on the NVL. Apply the [end row
split](sharedend.md) at the following pair, with the same target of saving
1 of 257 steps, or roughly 0.39% on the pair at most from the scheduling
improvement alone. The extra 32-wide projection depends on every
contribution to each output element. In the first direction the two sets
of eight partial sums at the boundary have to meet in the same 192 by 32
slice of the precleared result. In the other direction the ordinary first
product writes the two halves in the two launches, and the final pass
reads the whole of it. Check the position of each slice, its preclear and
the completion of every reduction before reusing shared storage. Compare
the projected control with both directions at equal work.

## Host model and code generation

Use the same labels f and r as [sharedend.md](sharedend.md). Letters a, p,
d, h and c are from [the projection test](projectionrelease.md), c
retaining the original publication. The 214th row tile counting from zero
is divided into two sets of eight columns. In f, the side phase and the
next short pass both contribute to it with a single initial clear. In r,
after the two sets of ordinary writers join, a single pass consumes all
its input channels. Both use the same release after completing the
projection as the older version.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check78.cpp -o check78 && ./check78
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" link78.cpp -o link78 && ./link78
```

Checked 2365440 tile positions, 37847040 stages and 24837120 peer accesses
for 70 combinations of orientation and layout. Each of three slices of the
reduction for each of the 1056 rows received all 16 contributions exactly
once. Activation reuse of the last stage is disabled on column turns for
the projected product. The graph for 0124356 includes this final use of
the shared slot, and all ten versions were acyclic, with 60318720 nodes,
121743088 edges and 25217280 peer checks in aggregate. Compiled ten end78
modules using the [two-phase commands](twophases.md) on CUDA 12.8.93. All
had 40 static IGMMA, eight WARPGROUP.DEPBAR instructions, no C751 warnings
or spills and no flagged uniform register conflicts on the polling
branches. The main kernel used 159 registers for forward and 156 for
reverse, except fh and rd which had 160.

## Measurements

Same 310 W NVL and fdb2f20 reference as in [sharedend.md](sharedend.md).
All 352 cases agreed on 25952256 bytes. The additional twelve cases under
memcheck also agreed and reported no errors.

```
args=(prhead0_0124356_8_0 prhead1_0124356_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356;do
    for k in end78fa end78fp end78fd end78fh end78fc end78ra end78rp end78rd end78rh end78rc;do args+=("${k}_${o}_8_0");done
done
VERIFY=1 RAND=786923 timeout -k2 57 /workspace/scope/rd54 1 1 1 "${args[@]}"
VERIFY=1 RAND=780863 timeout -k2 57 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd54 1 1 1 prhead0_0124563_8_0 pj71h_0124563_8_0 end78fa_0124563_8_0 end78fp_0124563_8_0 end78fd_0124563_8_0 end78fh_0124563_8_0 end78fc_0124563_8_0 end78ra_0124563_8_0 end78rp_0124563_8_0 end78rd_0124563_8_0 end78rh_0124563_8_0 end78rc_0124563_8_0
```

Follow the timing and averaging convention in that note, here with the
projection included. The two controls for throughput are prhead0
(independent products) and pj71h (prior pair).

## Graph comparison

`RAND=781234 timeout -k3 130 /workspace/scope/rd54 22 18 1 prhead0_0124563_8_0 pj71h_0124563_8_0 end78fa_0124563_8_0 end78fp_0124563_8_0 end78fd_0124563_8_0 end78fh_0124563_8_0 end78fc_0124563_8_0 end78ra_0124563_8_0 end78rp_0124563_8_0 end78rd_0124563_8_0 end78rh_0124563_8_0 end78rc_0124563_8_0`

351 samples, 1050.0 MHz, 308.27 W, 56 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| end78fh_0124563_8_0 | 1035.92 | 62.01 | 1.55 | +1.784 | 0.145 |
| end78fd_0124563_8_0 | 1034.72 | 61.94 | 2.38 | +1.708 | 0.219 |
| end78rc_0124563_8_0 | 1035.02 | 61.96 | 2.03 | +1.677 | 0.261 |
| end78fp_0124563_8_0 | 1035.19 | 61.97 | 2.21 | +1.660 | 0.224 |
| pj71h_0124563_8_0 | 1034.65 | 61.94 | 1.92 | +1.611 | 0.205 |
| end78rh_0124563_8_0 | 1034.26 | 61.91 | 2.26 | +1.524 | 0.247 |
| end78fc_0124563_8_0 | 1034.22 | 61.91 | 1.51 | +1.492 | 0.084 |
| end78fa_0124563_8_0 | 1032.43 | 61.80 | 1.21 | +1.442 | 0.106 |
| end78rp_0124563_8_0 | 1033.67 | 61.88 | 1.34 | +1.426 | 0.205 |
| end78ra_0124563_8_0 | 1030.70 | 61.70 | 1.60 | +1.236 | 0.205 |
| end78rd_0124563_8_0 | 1029.53 | 61.63 | 1.46 | +1.126 | 0.079 |
| prhead0_0124563_8_0 | 1019.21 | 61.01 | 1.97 | +0.000 | 0.000 |

The longer comparison uses pj71h as the reference to isolate the effect of
this change.

`RAND=783913 timeout -k3 216 /workspace/scope/rd54 48 30 1 pj71h_0124563_8_0 prhead0_0124563_8_0 end78fh_0124563_8_0 end78fd_0124563_8_0 end78rc_0124563_8_0 end78fp_0124563_8_0`

613 samples, 1035.0 MHz, 308.26 W, 57 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pj71h_0124563_8_0 | 1030.20 | 61.67 | 0.58 | +0.000 | 0.000 |
| end78fd_0124563_8_0 | 1030.03 | 61.66 | 0.64 | -0.015 | 0.037 |
| end78fh_0124563_8_0 | 1029.74 | 61.64 | 0.67 | -0.036 | 0.045 |
| end78fp_0124563_8_0 | 1028.84 | 61.59 | 0.82 | -0.120 | 0.043 |
| end78rc_0124563_8_0 | 1029.11 | 61.60 | 1.00 | -0.138 | 0.047 |
| prhead0_0124563_8_0 | 1015.38 | 60.78 | 0.70 | -1.423 | 0.038 |

The best split version finished 0.015% behind pj71h with SE 0.037%. The
four finalists all trailed that control in this longer comparison. The
projected pair still improved on prhead0 on this card, in line with
[projectionrelease.md](projectionrelease.md). There is no evidence for
replacing pj71h as the projected control or the existing worker with this
more complex schedule. Reverted.
