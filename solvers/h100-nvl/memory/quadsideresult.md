# Side quad result

TPOW_OWN_QUAD_SIDE (default 1) on d5f90580. Of the 12 side CTAs on uGPU_B, four become one 2x2 portable cluster on columns 14..15, rows 0..1. The other eight stay as four 1x2 pairs. With the switch at 0 the tree is d5f90580.

The 2x2 cluster multicasts W across its two rows and X across its two columns. That removes about 74 KiB per unit of W reads from L2, and the W2 reads of those tiles no longer cross between the two L2 halves.

Rented H100 NVL at the 400 W cap, driver 620.70.06, Dec 23 2026:
- exact.sh passed against d5f90580: 512 public units, high-index KATs and four fresh seeds, including the 4,194,304-unit size.
- ab.sh at 4,194,304 units, 16 alternating rounds: control 1293.736 TOPS, quad 1292.477 TOPS (medians). The paired change is -0.027 % with a standard error of 0.050 pp.

A second rental ran TPOW_DEBUG_UGPU=1 with one extra print. It reported `[quad] sample_smids failed`, then the six-pair topology. The 132-CTA sampling launch with a 4-CTA cluster cannot place every CTA on its own SM at once on the H100 NVL (compare residency.md: 120 concurrent blocks with 4-block clusters). So the quad is never admitted, and this A/B timed d5f90580's path against d5f90580. To test the L2 read saving, first find a cluster mix that admits 132 CTAs.
