# Weight and activation swizzles for four-row groups

## Hypothesis before changes, 2026-12-18

The public layout in wire_layout.h uses 64-byte
swizzles on each group of 64 rows of activations and
32-byte swizzles for the 256 rows of each weight
panel. In the new worker W now arrives from four
ranks, each transferring 16 KiB, and the 12 KiB
activation transfers begin or end inside a group.
A 64-byte weight swizzle keeps a whole 256 by 64
plane together in each half-panel. A 128-byte one
keeps all 128 K positions of 128 rows together.
For X, a 32-byte plane contains two 16-byte stores
per row, while at 128 bytes each row takes a full
cache line. This changes which words travel together
and the arithmetic needed to describe the next K
offset. Try all three supported widths for each
operand and for the activation store. Aim for 0.3%
or more on the worker's three regular products.
Keep the logical K order and the physical choice
of cluster groups fixed in all comparisons.

Verify the vector addressing for every thread
including the second output row, the plane offsets
of all four matrix instructions and all 256 weight
rows. Convert the same random data into the correct
weight and activation orders before any timing.
Translate every result back to the original format
before the byte comparison. The last product never
changes its W5 format and has no activation store.
No conversions go into the timed region.

## Address checks

```
g++ -std=c++17 -O3 -Wall -Wextra -I. check29.cpp -o check29 && ./check29
g++ -std=c++17 -O3 -Wall -Wextra -I. vec29.cpp -o vec29 && ./vec29
```

The host test against the worker's wire and schedule
headers matched the independent swizzle formula for
all three widths. Each width covers 1,048,576 packed
weight vectors and 51,904,512 activation vectors,
both row offsets used by all 128 stores per warp
group for each of the four vectors per lane, and
the four K steps. The driver conversion function
passed the same full X and W address checks.
Each of the 512 store destinations is unique.
All 27 regular variants and the harness compiled
without spills or C751 warnings for sm_90a.

## Device checks

### Hardware and fresh control

H100 NVL at the provider default of 310 W, Xeon Platinum
8452Y, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. The tests in this note
and [residency.md](residency.md) used the same GPU. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. AMX was active on this CPU.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q29ctl | orig | 2 | 1009.789 | 60.45 | 1.64 | 1012.5 | 307.92 | 43 | 0x4 | 1.7418 | +0.000 | 0.000 |

The selection test chose 0124563. 48 refers to the same
four-row weight-sharing test used for earlier microbenchmarks.

```
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=2684 timeout -k2 50 /workspace/scope/rd29 1 9 0 sx0_0124563_8_0 wl101_0124563_8_0 wl001_0124563_8_0 wl011_0124563_8_0 wl021_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0 wl201_0124563_8_0 wl211_0124563_8_0 wl221_0124563_8_0 wl000_0124563_8_0 wl002_0124563_8_0 wl010_0124563_8_0 wl012_0124563_8_0 wl020_0124563_8_0 wl022_0124563_8_0 wl100_0124563_8_0 wl102_0124563_8_0 wl110_0124563_8_0 wl112_0124563_8_0 wl120_0124563_8_0 wl122_0124563_8_0 wl200_0124563_8_0 wl202_0124563_8_0 wl210_0124563_8_0 wl212_0124563_8_0 wl220_0124563_8_0 wl222_0124563_8_0
VERIFY=1 RAND=3445 timeout -k2 40 /workspace/scope/rd29 1 15 1 sx0_0124563_8_0 wl101_0124563_8_0 wl001_0124563_8_0 wl011_0124563_8_0 wl021_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0 wl201_0124563_8_0 wl211_0124563_8_0 wl221_0124563_8_0
```

All 27 regular variants matched the reference on nine fresh
inputs each, 830,472,192 output bytes per input, after
converting back to the original order. All nine head
variants matched on 15 fresh inputs each, 25,952,256
output bytes per input. The first random input also gave
matching checksums across candidates in each test.

## GPU timing

```
"$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -Xptxas=-v --cudart shared rd29.cu -L "$root/lib" -ldl -o "$tmp/bin134/rd29"
for f in sx0 wl101;do ../cuda134/bin/cuobjdump -sass "$f.so" |sed -nE 's#^.*(/\* 0x[0-9a-f]{16} \*/)$#\1#p' >"$f.sass.hex";wc -l "$f.sass.hex"; sha256sum "$f.sass.hex"; done
cmp sx0.sass.hex wl101.sass.hex || true
```

The three digits after wl select the X input,
weight and X output widths, respectively. Zero
means 32 bytes, one 64 and two 128. The final
digit is always one for the head. All 18,960
hexadecimal instruction halves matched for sx0
and wl101. Their two independent builds provide
a measure of noise. Each test uses shuffled
forward and reverse pairs of sweeps as in the
earlier development runs, excluding two warm-up
rounds. TOPS is the median across the remaining
rounds. The percent change is the mean of the
paired rate ratios relative to sx0. SE uses the
population standard deviation of those ratios
divided by the square root of the number of pairs.
These are isolated kernels, without a CPU score
or official status. The regular kernel is used for
the two central products. The final product
includes the projection.

### Regular

`RAND=91857 timeout -k3 89 /workspace/scope/rd29 20 16 0 sx0_0124563_8_0 wl101_0124563_8_0 wl001_0124563_8_0 wl011_0124563_8_0 wl021_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0 wl201_0124563_8_0 wl211_0124563_8_0 wl221_0124563_8_0 wl000_0124563_8_0 wl002_0124563_8_0 wl010_0124563_8_0 wl012_0124563_8_0 wl020_0124563_8_0 wl022_0124563_8_0 wl100_0124563_8_0 wl102_0124563_8_0 wl110_0124563_8_0 wl112_0124563_8_0 wl120_0124563_8_0 wl122_0124563_8_0 wl200_0124563_8_0 wl202_0124563_8_0 wl210_0124563_8_0 wl212_0124563_8_0 wl220_0124563_8_0 wl222_0124563_8_0`

345 sensor samples for the job, median 990.0 MHz, median 308.12 W, maximum 52.0 °C, mask 0x5. Checksum `8661bba41c8b7c74`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1007.24 | 60.30 | 1.47 | +0.000 | 0.000 |
| 1 | wl101_0124563_8_0 | 1007.44 | 60.31 | 4.49 | -0.045 | 0.250 |
| 1 | wl001_0124563_8_0 | 1007.25 | 60.30 | 0.80 | -0.004 | 0.037 |
| 1 | wl011_0124563_8_0 | 1007.50 | 60.31 | 4.02 | +0.148 | 0.210 |
| 1 | wl021_0124563_8_0 | 1007.18 | 60.29 | 2.70 | -0.118 | 0.154 |
| 1 | wl111_0124563_8_0 | 1007.19 | 60.29 | 1.87 | +0.080 | 0.076 |
| 1 | wl121_0124563_8_0 | 1007.12 | 60.29 | 4.02 | +0.171 | 0.193 |
| 1 | wl201_0124563_8_0 | 1007.29 | 60.30 | 1.34 | -0.217 | 0.094 |
| 1 | wl211_0124563_8_0 | 1007.46 | 60.31 | 3.72 | +0.169 | 0.193 |
| 1 | wl221_0124563_8_0 | 1006.85 | 60.27 | 1.77 | -0.136 | 0.111 |
| 1 | wl000_0124563_8_0 | 1005.30 | 60.18 | 0.49 | -0.177 | 0.041 |
| 1 | wl002_0124563_8_0 | 1005.65 | 60.20 | 1.06 | -0.255 | 0.080 |
| 1 | wl010_0124563_8_0 | 1005.48 | 60.19 | 1.51 | -0.381 | 0.130 |
| 1 | wl012_0124563_8_0 | 1005.24 | 60.18 | 1.60 | -0.588 | 0.208 |
| 1 | wl020_0124563_8_0 | 1005.70 | 60.20 | 4.26 | +0.009 | 0.211 |
| 1 | wl022_0124563_8_0 | 1005.05 | 60.16 | 2.04 | -0.316 | 0.092 |
| 1 | wl100_0124563_8_0 | 1005.55 | 60.19 | 1.61 | -0.329 | 0.108 |
| 1 | wl102_0124563_8_0 | 1005.68 | 60.20 | 1.90 | -0.290 | 0.100 |
| 1 | wl110_0124563_8_0 | 1005.67 | 60.20 | 2.54 | -0.464 | 0.180 |
| 1 | wl112_0124563_8_0 | 1005.69 | 60.20 | 1.65 | -0.128 | 0.093 |
| 1 | wl120_0124563_8_0 | 1005.45 | 60.19 | 2.41 | -0.196 | 0.088 |
| 1 | wl122_0124563_8_0 | 1005.65 | 60.20 | 1.92 | -0.232 | 0.072 |
| 1 | wl200_0124563_8_0 | 1004.93 | 60.16 | 0.89 | -0.343 | 0.097 |
| 1 | wl202_0124563_8_0 | 1005.68 | 60.20 | 2.42 | -0.406 | 0.146 |
| 1 | wl210_0124563_8_0 | 1005.20 | 60.17 | 1.13 | -0.292 | 0.075 |
| 1 | wl212_0124563_8_0 | 1005.71 | 60.20 | 2.97 | -0.255 | 0.178 |
| 1 | wl220_0124563_8_0 | 1005.81 | 60.21 | 3.19 | +0.007 | 0.147 |
| 1 | wl222_0124563_8_0 | 1005.56 | 60.20 | 1.04 | -0.255 | 0.060 |

### Head

`RAND=91861 timeout -k3 64 /workspace/scope/rd29 28 22 1 sx0_0124563_8_0 wl101_0124563_8_0 wl001_0124563_8_0 wl011_0124563_8_0 wl021_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0 wl201_0124563_8_0 wl211_0124563_8_0 wl221_0124563_8_0`

224 sensor samples for the job, median 1065.0 MHz, median 307.615 W, maximum 53.0 °C, mask 0x4. Checksum `348ef45c6cb1aa29`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1042.45 | 62.40 | 3.03 | +0.000 | 0.000 |
| 1 | wl101_0124563_8_0 | 1038.85 | 62.19 | 5.94 | -0.224 | 0.316 |
| 1 | wl001_0124563_8_0 | 1047.20 | 62.69 | 3.01 | +0.336 | 0.282 |
| 1 | wl011_0124563_8_0 | 1046.19 | 62.63 | 6.01 | +0.611 | 0.520 |
| 1 | wl021_0124563_8_0 | 1046.71 | 62.66 | 3.39 | +0.407 | 0.272 |
| 1 | wl111_0124563_8_0 | 1049.20 | 62.81 | 4.05 | +0.550 | 0.409 |
| 1 | wl121_0124563_8_0 | 1050.27 | 62.87 | 5.43 | +0.649 | 0.415 |
| 1 | wl201_0124563_8_0 | 1042.58 | 62.41 | 3.02 | +0.142 | 0.295 |
| 1 | wl211_0124563_8_0 | 1039.05 | 62.20 | 5.13 | -0.160 | 0.341 |
| 1 | wl221_0124563_8_0 | 1041.38 | 62.34 | 3.03 | +0.140 | 0.282 |

### Repeat on independent input

The two following comparisons use different data
and more paired sweeps of the leading variants.
The head is also checked with only six repetitions
per switch to reduce the intervals between samples
when the clock is varying rapidly.

`RAND=9918 timeout -k3 62 /workspace/scope/rd29 30 34 0 sx0_0124563_8_0 wl101_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0 wl211_0124563_8_0 wl011_0124563_8_0`

224 sensor samples for the job, median 990.0 MHz, median 307.775 W, maximum 53.0 °C, mask 0x4. Checksum `101dc563d0e13fe4`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 997.85 | 59.73 | 4.85 | +0.000 | 0.000 |
| 1 | wl101_0124563_8_0 | 997.77 | 59.73 | 6.51 | +0.092 | 0.180 |
| 1 | wl111_0124563_8_0 | 995.43 | 59.59 | 4.90 | +0.145 | 0.342 |
| 1 | wl121_0124563_8_0 | 997.74 | 59.73 | 11.11 | +0.309 | 0.408 |
| 1 | wl211_0124563_8_0 | 997.70 | 59.72 | 6.09 | +0.122 | 0.195 |
| 1 | wl011_0124563_8_0 | 997.60 | 59.72 | 4.85 | +0.364 | 0.387 |

`RAND=9919 timeout -k3 63 /workspace/scope/rd29 14 92 1 sx0_0124563_8_0 wl101_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0 wl011_0124563_8_0`

220 sensor samples for the job, median 1050.0 MHz, median 307.455 W, maximum 54.0 °C, mask 0x4. Checksum `176ed170eb002ecd`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1028.24 | 61.55 | 17.12 | +0.000 | 0.000 |
| 1 | wl101_0124563_8_0 | 1042.00 | 62.38 | 15.42 | +0.262 | 0.309 |
| 1 | wl111_0124563_8_0 | 1034.53 | 61.93 | 15.99 | +0.245 | 0.264 |
| 1 | wl121_0124563_8_0 | 1027.37 | 61.50 | 15.33 | +0.154 | 0.235 |
| 1 | wl011_0124563_8_0 | 1030.74 | 61.70 | 15.28 | -0.015 | 0.266 |

`RAND=7773 timeout -k3 39 /workspace/scope/rd29 6 140 1 sx0_0124563_8_0 wl101_0124563_8_0 wl111_0124563_8_0 wl121_0124563_8_0`

115 sensor samples for the job, median 1050.0 MHz, median 307.51 W, maximum 54.0 °C, mask 0x4. Checksum `89e8a1caa1f9a4a6`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1027.17 | 61.49 | 18.40 | +0.000 | 0.000 |
| 1 | wl101_0124563_8_0 | 1028.41 | 61.56 | 18.40 | -0.068 | 0.152 |
| 1 | wl111_0124563_8_0 | 1027.12 | 61.49 | 19.79 | -0.168 | 0.175 |
| 1 | wl121_0124563_8_0 | 1027.26 | 61.49 | 18.44 | +0.008 | 0.160 |

## Decision

Inconclusive for the input widths, reverted for the store.
Changing the output format to either 32 or 128 bytes gave
a lower median for all 18 such variants. The leading
regular product result, wl121 at +0.171% paired with
SE 0.193%, had a slightly lower median than the control.
Its repeat had an 11.11% spread. The head result also
favored wl121 initially, by 0.649% with SE 0.415%.
On the longer head repeat the identical second build
of the control outscored every variant.

As an additional check divide each forward plus reverse
rate by the mean of the corresponding sums from both
identical builds. For wl121 on the head, the mean change
fell from +0.767% in 11 pairs to +0.031% in 46 pairs,
then +0.040% in the short-switch run. It won 36 of the
last 70 pairs, with a median change of +0.002% and
sample standard error of 0.125%. The 64-byte weight
swizzle wl111 won 28 of 70. There is no reason to
change the current layout from this experiment.

