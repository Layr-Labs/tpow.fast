# Assigning the half panels to multicast senders

## Rationale, 2026-12-18

Whole panels in whole.md increased cycle counts. The
original half-panel arrangement in mixed.md uses every
block in the 4 by 4 group for two sends per ordinary
stage. Test the order in which the thread block ranks
read the panel halves. In the baseline, bits 1 and 0
of each coordinate select the panel and half, respectively.
The four column ranks in a row read the activation and
the four row ranks in a column read the weight panel.
For the same weight tile adjacent blocks send the first
and second halves of one panel. The same assignment
holds across the two physical slots.

Keep the seven releases per block, even on retained
steps. Consider alternating between the panels or
changing which half is sent sooner, as well as weighting
one side of the activation or weight transfer to share
memory service across ranks with different distances
to their source. A pair of blocks on opposite sides
of the transpose can move 4 KiB from one to the other.
For example rank 0 reads 16 KiB of a 24 KiB activation
panel, leaving 8 KiB for rank 1, while rank 0 reads
12 KiB of a weight panel and rank 1 reads 20 KiB.
A checkerboard assignment keeps the total at 28 KiB.
Ensure each reader gets the right pair of consecutive
ranges in the right place. This changes neither lifetime
nor transfer size at a receiver. Test both product types
and reject spills. A 0.3% increase at fixed power could
justify a change.

### Host verification

```sh
g++ -std=c++17 -Wall -Wextra -Wno-unused-parameter -O3 -Itg12 -I"$n" slices15.cpp -o check15"$n"
./check15"$n"
```

All twelve checks compiled and passed. Each checked
128 source and receiver pairs including both operands,
the multicast masks and every 1 KiB region of the
112 KiB destination. For a fresh step the total
per issuer was 28 KiB in every case. The first
compilation used an immediate constraint on a field
of a runtime struct. nvcc rejected this even where
it constant folds to an immediate, so pass the two
literal values in those cases. Use the same nvcc and
cuobjdump commands as whole.md.

* sw0 and sw1 exchange the panel and half bits
  of the activation or weight coordinate. sw2 does both.
* sw3, sw4 and sw5 use the XOR of row and column
  for the activation, weight or both. sw6 changes
  only the low bit on both.
* sw7, sw8, sw9 and sw10 adjust the boundary by
  +4, −4, +8 or −8 KiB for the first activation
  half on even rows and the first weight half on
  odd columns. Reverse the adjustment elsewhere.
* sw11 issues weights first on every block, with
  the original split and assignment.

### Results

On the same 310 W H100 NVL as whole.md with the
q14ctl control, CUDA 13.4.92, driver 595.112.07,
Xeon Platinum 8452Y. No spills or C751. sw0 to sw6
and sw11 used 156 and 154 registers in the two
main kernels. sw7 to sw10 used 155 and 154.

```sh
VERIFY=1 RAND=5175 timeout -k2 32 /workspace/scope/rd9 1 12 0 sx0_0124563_8_0 sw0_0124563_8_0 sw1_0124563_8_0 sw2_0124563_8_0 sw3_0124563_8_0 sw4_0124563_8_0 sw5_0124563_8_0 sw6_0124563_8_0 sw7_0124563_8_0 sw8_0124563_8_0 sw9_0124563_8_0 sw10_0124563_8_0 sw11_0124563_8_0
VERIFY=1 RAND=12518 timeout -k2 32 /workspace/scope/rd9 1 12 1 sx0_0124563_8_0 sw0_0124563_8_0 sw1_0124563_8_0 sw2_0124563_8_0 sw3_0124563_8_0 sw4_0124563_8_0 sw5_0124563_8_0 sw6_0124563_8_0 sw7_0124563_8_0 sw8_0124563_8_0 sw9_0124563_8_0 sw10_0124563_8_0 sw11_0124563_8_0
```

All twelve variants agreed on twelve fresh inputs
in each comparison. Check every byte of 830,472,192
for the ordinary product and 25,952,256 for the
projection. The timing comparisons below use eight
pairs of shuffled and reverse orders, 32 iterations
per sample. Change and SE follow tailgroups.md.
These are development kernel rates with no host
CPU contribution.

`RAND=93018 timeout -k3 70 /workspace/scope/rd9 32 16 0 sx0_0124563_8_0 sw0_0124563_8_0 sw1_0124563_8_0 sw2_0124563_8_0 sw3_0124563_8_0 sw4_0124563_8_0 sw5_0124563_8_0 sw6_0124563_8_0 sw7_0124563_8_0 sw8_0124563_8_0 sw9_0124563_8_0 sw10_0124563_8_0 sw11_0124563_8_0`

503 sensor samples for the job, median 1005.0 MHz, median 308.4 W, maximum 59.0 °C, mask 0x5. Checksum `562a4e42981a0e98`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1019.29 | 61.02 | 2.71 | +0.000 | 0.000 |
| 1 | sw0_0124563_8_0 | 1015.08 | 60.77 | 2.38 | -0.032 | 0.168 |
| 1 | sw1_0124563_8_0 | 1017.66 | 60.92 | 3.15 | -0.135 | 0.215 |
| 1 | sw2_0124563_8_0 | 1018.70 | 60.98 | 2.88 | +0.137 | 0.130 |
| 1 | sw3_0124563_8_0 | 1017.28 | 60.90 | 3.17 | -0.093 | 0.200 |
| 1 | sw4_0124563_8_0 | 1020.66 | 61.10 | 3.05 | +0.096 | 0.185 |
| 1 | sw5_0124563_8_0 | 1021.88 | 61.17 | 4.67 | +0.147 | 0.174 |
| 1 | sw6_0124563_8_0 | 1013.12 | 60.65 | 3.18 | -0.143 | 0.100 |
| 1 | sw7_0124563_8_0 | 1010.95 | 60.52 | 3.20 | -0.389 | 0.250 |
| 1 | sw8_0124563_8_0 | 1010.72 | 60.50 | 3.19 | -0.446 | 0.192 |
| 1 | sw9_0124563_8_0 | 1011.53 | 60.55 | 3.19 | -0.644 | 0.195 |
| 1 | sw10_0124563_8_0 | 1011.87 | 60.57 | 2.88 | -0.338 | 0.167 |
| 1 | sw11_0124563_8_0 | 1013.59 | 60.68 | 2.63 | -0.221 | 0.142 |

`RAND=93018 timeout -k3 70 /workspace/scope/rd9 32 16 1 sx0_0124563_8_0 sw0_0124563_8_0 sw1_0124563_8_0 sw2_0124563_8_0 sw3_0124563_8_0 sw4_0124563_8_0 sw5_0124563_8_0 sw6_0124563_8_0 sw7_0124563_8_0 sw8_0124563_8_0 sw9_0124563_8_0 sw10_0124563_8_0 sw11_0124563_8_0`

503 sensor samples for the job, median 1005.0 MHz, median 308.4 W, maximum 59.0 °C, mask 0x5. Checksum `8a92fce36edb4ccb`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1042.83 | 62.43 | 2.57 | +0.000 | 0.000 |
| 1 | sw0_0124563_8_0 | 1043.02 | 62.44 | 0.88 | -0.326 | 0.216 |
| 1 | sw1_0124563_8_0 | 1042.75 | 62.42 | 1.32 | -0.365 | 0.215 |
| 1 | sw2_0124563_8_0 | 1043.10 | 62.44 | 1.24 | -0.320 | 0.173 |
| 1 | sw3_0124563_8_0 | 1042.93 | 62.43 | 2.91 | -0.205 | 0.179 |
| 1 | sw4_0124563_8_0 | 1043.05 | 62.44 | 1.92 | -0.195 | 0.163 |
| 1 | sw5_0124563_8_0 | 1043.11 | 62.44 | 1.05 | -0.313 | 0.171 |
| 1 | sw6_0124563_8_0 | 1043.07 | 62.44 | 2.15 | -0.081 | 0.060 |
| 1 | sw7_0124563_8_0 | 1043.24 | 62.45 | 2.22 | -0.378 | 0.155 |
| 1 | sw8_0124563_8_0 | 1043.26 | 62.45 | 2.10 | -0.402 | 0.218 |
| 1 | sw9_0124563_8_0 | 1043.24 | 62.45 | 3.03 | -0.196 | 0.175 |
| 1 | sw10_0124563_8_0 | 1043.21 | 62.45 | 2.15 | -0.229 | 0.184 |
| 1 | sw11_0124563_8_0 | 1043.15 | 62.45 | 3.19 | -0.200 | 0.147 |


Revert all. The best change in mean paired rate on
the ordinary product was +0.147%, less than its
standard error of 0.174 percentage points. No
projection variant improved the paired rate.

