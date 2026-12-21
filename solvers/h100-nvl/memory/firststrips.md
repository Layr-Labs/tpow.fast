# Sharing the first layer's four-row strip

## Rationale, 2026-12-18

The regular 4 by 4 groups in panels.md reduce ordinary
weight traffic from 32 to 16 KiB per block per unretained
stage and increase activation traffic from 6 to 12 KiB.
Using this shape on 64 of the 96 fast readers of the first
layer could remove 64 times 138 times 14 times 10 KiB,
less two additional 6 KiB inputs per iteration. Most of the
difference is in repeated reads from cache. The narrow
buffer reuse in the first product may already be sufficient.
Aim for 0.6% per first product, about 0.15% end to end.

For the first four groups in the layout use the four
rows covered by the first two bands for each step. The
next two groups cover the remaining two rows as before
in 2 by 8. The sole remaining group embeds and finishes
the slow bands with the same 8 plus 8 assignment as
before, even if it is now scheduled in an earlier position.
Only the low four bits define the local ranks. Compare
against keeping the 2 by 8 organization on those first
four groups, and against leaving every physical assignment
as in the first product. Use unchanged reader and writer
counts, full launch sizes, model and input calculations.
Test panel offsets, including starting both 4 by 4 and
2 by 8 on the same pair of panels.

Use the 4 by 4 schedule that already passed independently
for the later layers. Sharing and phase assignment have
to be checked again for the first layer. In particular
the previously independent row pairs now share all four
of their weight senders. A band has 32 readers but a
group may stall waiting for the publication of a second
band. The order and circular buffer must permit both
bands plus the next two to be published before returning
the current credits.

## Register pressure

The unmodified control and reordered 2 by 8 rb1 used
166 registers with no spills. Adding the first 4 by 4
path in rb2 generated 88 bytes each of spill stores and
loads with 168 registers. Local memory instructions appear
in all three multiplication paths. Inspect the same branch
with two steps of unrolling for the first layer, then vary
the number of prefetched bias pairs from four to two or
zero. This changes neither the bias nor when the tile can
be published. Compile out variable phases independently to
check if the pressure is in setup. If no version can avoid
spills, use a different assignment with only one full
reader shape. A benefit on 64 blocks is unlikely to make up
for losing more than a percent on the remaining readers.

Two steps of unrolling gave zero spills with 168, 166
and 166 registers for four, two and zero prefetched
bias pairs in rc0, rc1 and rc2. The static phase rc5
also had no spills at 168 registers. At four steps the
version without prefetch rc3 still had 48 bytes of spill
stores and loads and the fixed phase rc4 had 80. Retain
only the builds without spills. The first compilation
of the embedded test source included the schedule twice.
Corrected by including it once before the embedded
headers. A macro name in the C++ unroll pragma was not
expanded, so use a constant expression of the template
arguments. Checked the resulting IGMMA counts in SASS.

Before measuring, compare the same changes to only
the two-step versions with two prefetched bias pairs.
Use normal priority on the rotating activation (re12),
three or four time steps of buffering (re9 and re12s),
a different first panel of the slower eight-block group
(re6) and the original cluster geometry with two steps
(re0). A larger ring costs cache capacity but should
reduce synchronization when cross-band readers wait for
both producers. Test the changed priority because the
supplier and four distinct readers use the same small
number of addresses. Target 0.3% on first-layer time.
This leaves the later layers unaffected.

## Host model and command lines

```sh
g++ -std=c++17 -Wall -Wextra -O3 -I"$name" -DQUAD="$quad" check11.cpp -o check11"$name"
./check11"$name"
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -ldl rd11.cu -L "$root/lib" -o "$tmp/bin134/rd11"
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
cuobjdump -sass "$f.so" > "$f.sass"
```

Compiler CUDA 13.4.92, sm_90a. rb0 is the first product
from b273646b extracted from the mq16 source. Feed uses
the original 2 by 8 and 2 by 4 and its own panel choices.
rb1, rc0, re6, re9 and re12s cover the five schedule
classes. The first uses quad=0. All the others use
quad=1. Each passed 840 assignments, 14,192,640 tiles,
227,082,240 stages. Checked the producer ordering, slot
bounds and the previous use of every slot. Checked 32
reader completions per band, two producing blocks per pair,
agreement of all multicast endpoints on panel and reuse,
bias slots, all terms exactly once and each output position
covered without a duplicate. This is a model of the logical
schedule. Dynamic scheduling and memory visibility also
require separate device checks.

The device driver runs the complete first product including
the smaller side embedding. The 64-term embedding and
4,096-term first product are counted for all 202,752 rows and
4,096 output channels. X uses the same deterministic PRG
midstate across all variants. The verifier regenerates both
sets of weights and the bias, and overwrites both scratch
regions and the output with different patterns before each
candidate. Compare every byte, including results in bands
that use the same physical slot. The measured loop reuses
the same matrix shapes to test throughput. This excludes
the rest of the worker and the host protocol.

Name suffixes use the seven cluster indices in physical order,
then the starting offset in pairs of panels, then the
per-group increment in pairs of panels. On rb1 and re0
the effective starts are the band number times the offset
plus the half number times the increment. On the first four
4 by 4 groups they are the group number times the increment.
The two remaining fast groups use the offset and then
the offset plus the increment. The eight slow readers use
panel 24 except on re6 where they use 16 plus twice the offset.
All are reduced modulo 32. rc5 fixes offset and increment
at 8 and 0 respectively.

The first kernel uses 166 registers on rb0, rb1, rc1,
rc2, re6, re9, re12 and re12s, 162 on re0 and 168 on rc0
and rc5. All 11 choices have zero spills.

## Measurements on the 310 W H100 NVL

Driver 595.112.13 on an EPYC 9454. All measurements here
are from a development rental. The direct original
worker ran without its initial idle in the same way as
the first control in placement.md. All other timings
are isolated CUDA event measurements. Sensor samples
at 200 ms span the entire job, including setup and two
conditioning rounds. For the order comparisons the
two tables share the same 525 samples. There is no
worker CPU measurement in these isolated tests.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 75 python3 -u /workspace/mirror.py orig
export LD_LIBRARY_PATH=/workspace/scope:/usr/local/cuda/lib64 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
VERIFY=1 RAND=98245 timeout -k2 65 /workspace/scope/rd11 1 3 0 rb0 rb1_0123456_4_0 rb1_4560123_4_0 rb1_4506123_4_0 rb1_4056123_4_0 rb1_0456123_4_0 rb1_4501623_4_0 rb1_4051623_4_0 rb1_0451623_4_0 rb1_4015623_4_0 rb1_0415623_4_0 rb1_0145623_4_0 rb1_4501263_4_0 rb1_4051263_4_0 rb1_0451263_4_0 rb1_4015263_4_0 rb1_0415263_4_0 rb1_0145263_4_0 rb1_4012563_4_0 rb1_0412563_4_0 rb1_0142563_4_0 rb1_0124563_4_0 rb1_4501236_4_0 rb1_4051236_4_0 rb1_0451236_4_0 rb1_4015236_4_0 rb1_0415236_4_0 rb1_0145236_4_0 rb1_4012536_4_0 rb1_0412536_4_0 rb1_0142536_4_0 rb1_0124536_4_0 rb1_4012356_4_0 rb1_0412356_4_0 rb1_0142356_4_0 rb1_0124356_4_0 rc1_0123456_8_0 rc1_4560123_8_0 rc1_4506123_8_0 rc1_4056123_8_0 rc1_0456123_8_0 rc1_4501623_8_0 rc1_4051623_8_0 rc1_0451623_8_0 rc1_4015623_8_0 rc1_0415623_8_0 rc1_0145623_8_0 rc1_4501263_8_0 rc1_4051263_8_0 rc1_0451263_8_0 rc1_4015263_8_0 rc1_0415263_8_0 rc1_0145263_8_0 rc1_4012563_8_0 rc1_0412563_8_0 rc1_0142563_8_0 rc1_0124563_8_0 rc1_4501236_8_0 rc1_4051236_8_0 rc1_0451236_8_0 rc1_4015236_8_0 rc1_0415236_8_0 rc1_0145236_8_0 rc1_4012536_8_0 rc1_0412536_8_0 rc1_0142536_8_0 rc1_0124536_8_0 rc1_4012356_8_0 rc1_0412356_8_0 rc1_0142356_8_0 rc1_0124356_8_0 rc0_0124563_8_0 rc2_0124563_8_0 rc5_0124563_8_0 re0_0124563_4_0 re6_0124563_8_0 re9_0124563_8_0 re12_0124563_8_0 re12s_0124563_8_0 rc1_0124563_0_0 rc1_0124563_0_1 rc1_0124563_0_2 rc1_0124563_0_4 rc1_0124563_2_0 rc1_0124563_2_1 rc1_0124563_2_2 rc1_0124563_2_4 rc1_0124563_4_0 rc1_0124563_4_1 rc1_0124563_4_2 rc1_0124563_4_4 rc1_0124563_6_0 rc1_0124563_6_1 rc1_0124563_6_2 rc1_0124563_6_4 rc1_0124563_8_1 rc1_0124563_8_2 rc1_0124563_8_4 rc1_0124563_10_0 rc1_0124563_10_1 rc1_0124563_10_2 rc1_0124563_10_4 rc1_0124563_12_0 rc1_0124563_12_1 rc1_0124563_12_2 rc1_0124563_12_4 rc1_0124563_14_0 rc1_0124563_14_1 rc1_0124563_14_2 rc1_0124563_14_4 rc0_4012536_8_0 rc2_4012536_8_0 rc5_4012536_8_0 re0_4012536_4_0 re6_4012536_8_0 re9_4012536_8_0 re12_4012536_8_0 re12s_4012536_8_0 rc1_4012536_0_0 rc1_4012536_0_1 rc1_4012536_0_2 rc1_4012536_0_4 rc1_4012536_2_0 rc1_4012536_2_1 rc1_4012536_2_2 rc1_4012536_2_4 rc1_4012536_4_0 rc1_4012536_4_1 rc1_4012536_4_2 rc1_4012536_4_4 rc1_4012536_6_0 rc1_4012536_6_1 rc1_4012536_6_2 rc1_4012536_6_4 rc1_4012536_8_1 rc1_4012536_8_2 rc1_4012536_8_4 rc1_4012536_10_0 rc1_4012536_10_1 rc1_4012536_10_2 rc1_4012536_10_4 rc1_4012536_12_0 rc1_4012536_12_1 rc1_4012536_12_2 rc1_4012536_12_4 rc1_4012536_14_0 rc1_4012536_14_1 rc1_4012536_14_2 rc1_4012536_14_4
timeout -k3 62 /workspace/scope/weights8 16 6 73631 1 48 > data
```

| Job | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max cores | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q11ctl | orig | 2 | 996.341 | 59.64 | 0.07 | 967.5 | 308.82 | 56 | 0x4 | 0.0077 | +0.000 | 0.000 |

All 148 candidates agreed on the first input with
checksum `a9ca69b27318ad43`. Every byte of each of
three more 830,472,192-byte outputs matched. The
mode 48 selector chose 0124563 on all 16 passes,
with 110.0 microseconds median versus 12.74% longer
for the next assignment, 0451236.

### Four-row groups

`RAND=302 rd11 23 8 0 rb0 rc1_0123456_8_0 rc1_4560123_8_0 rc1_4506123_8_0 rc1_4056123_8_0 rc1_0456123_8_0 rc1_4501623_8_0 rc1_4051623_8_0 rc1_0451623_8_0 rc1_4015623_8_0 rc1_0415623_8_0 rc1_0145623_8_0 rc1_4501263_8_0 rc1_4051263_8_0 rc1_0451263_8_0 rc1_4015263_8_0 rc1_0415263_8_0 rc1_0145263_8_0 rc1_4012563_8_0 rc1_0412563_8_0 rc1_0142563_8_0 rc1_0124563_8_0 rc1_4501236_8_0 rc1_4051236_8_0 rc1_0451236_8_0 rc1_4015236_8_0 rc1_0415236_8_0 rc1_0145236_8_0 rc1_4012536_8_0 rc1_0412536_8_0 rc1_0142536_8_0 rc1_0124536_8_0 rc1_4012356_8_0 rc1_0412356_8_0 rc1_0142356_8_0 rc1_0124356_8_0`

525 sensor samples for the job, median 990.0 MHz, median 308.67 W, maximum 69.0 °C, mask 0x5. Checksum `1682822258e2b0a6`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | rb0 | 943.29 | 56.47 | 3.21 | +0.000 | 0.000 |
| 1 | rc1_0123456_8_0 | 949.20 | 56.82 | 2.17 | +0.978 | 0.232 |
| 1 | rc1_4560123_8_0 | 948.76 | 56.79 | 3.17 | +0.460 | 0.368 |
| 1 | rc1_4506123_8_0 | 946.59 | 56.67 | 3.26 | +0.371 | 0.350 |
| 1 | rc1_4056123_8_0 | 944.34 | 56.53 | 3.55 | +0.180 | 0.427 |
| 1 | rc1_0456123_8_0 | 948.46 | 56.78 | 3.75 | +0.276 | 0.445 |
| 1 | rc1_4501623_8_0 | 944.99 | 56.57 | 2.90 | +0.388 | 0.110 |
| 1 | rc1_4051623_8_0 | 951.02 | 56.93 | 4.36 | +0.553 | 0.555 |
| 1 | rc1_0451623_8_0 | 947.91 | 56.74 | 3.80 | +0.205 | 0.481 |
| 1 | rc1_4015623_8_0 | 945.92 | 56.62 | 3.34 | +0.610 | 0.205 |
| 1 | rc1_0415623_8_0 | 947.74 | 56.73 | 2.63 | +0.549 | 0.246 |
| 1 | rc1_0145623_8_0 | 941.26 | 56.35 | 2.98 | +0.124 | 0.088 |
| 1 | rc1_4501263_8_0 | 952.09 | 56.99 | 3.00 | +0.903 | 0.181 |
| 1 | rc1_4051263_8_0 | 949.15 | 56.82 | 4.10 | +0.491 | 0.237 |
| 1 | rc1_0451263_8_0 | 952.50 | 57.02 | 5.10 | +0.899 | 0.404 |
| 1 | rc1_4015263_8_0 | 951.12 | 56.94 | 2.90 | +0.862 | 0.274 |
| 1 | rc1_0415263_8_0 | 945.97 | 56.63 | 2.24 | +0.755 | 0.159 |
| 1 | rc1_0145263_8_0 | 946.66 | 56.67 | 3.77 | +0.503 | 0.244 |
| 1 | rc1_4012563_8_0 | 949.24 | 56.82 | 3.61 | +0.760 | 0.173 |
| 1 | rc1_0412563_8_0 | 947.54 | 56.72 | 2.17 | +0.724 | 0.295 |
| 1 | rc1_0142563_8_0 | 941.69 | 56.37 | 5.45 | +0.332 | 0.544 |
| 1 | rc1_0124563_8_0 | 950.34 | 56.89 | 2.45 | +1.172 | 0.152 |
| 1 | rc1_4501236_8_0 | 946.05 | 56.63 | 2.45 | +0.516 | 0.203 |
| 1 | rc1_4051236_8_0 | 944.44 | 56.54 | 3.08 | +0.526 | 0.233 |
| 1 | rc1_0451236_8_0 | 946.27 | 56.65 | 3.05 | +0.568 | 0.286 |
| 1 | rc1_4015236_8_0 | 945.60 | 56.61 | 2.31 | +0.673 | 0.167 |
| 1 | rc1_0415236_8_0 | 945.54 | 56.60 | 2.97 | +0.449 | 0.148 |
| 1 | rc1_0145236_8_0 | 944.35 | 56.53 | 3.69 | +0.498 | 0.297 |
| 1 | rc1_4012536_8_0 | 947.46 | 56.72 | 2.65 | +0.897 | 0.215 |
| 1 | rc1_0412536_8_0 | 946.11 | 56.64 | 4.13 | +0.808 | 0.274 |
| 1 | rc1_0142536_8_0 | 948.34 | 56.77 | 3.16 | +0.521 | 0.331 |
| 1 | rc1_0124536_8_0 | 947.16 | 56.70 | 3.13 | +0.496 | 0.294 |
| 1 | rc1_4012356_8_0 | 944.46 | 56.54 | 4.16 | +0.079 | 0.308 |
| 1 | rc1_0412356_8_0 | 950.14 | 56.88 | 4.31 | +0.210 | 0.523 |
| 1 | rc1_0142356_8_0 | 949.37 | 56.83 | 3.98 | +0.485 | 0.263 |
| 1 | rc1_0124356_8_0 | 946.56 | 56.66 | 2.66 | +0.713 | 0.071 |

### Reordering the original two-row groups

`RAND=302 rd11 20 6 0 rb0 rb1_0123456_4_0 rb1_4560123_4_0 rb1_4506123_4_0 rb1_4056123_4_0 rb1_0456123_4_0 rb1_4501623_4_0 rb1_4051623_4_0 rb1_0451623_4_0 rb1_4015623_4_0 rb1_0415623_4_0 rb1_0145623_4_0 rb1_4501263_4_0 rb1_4051263_4_0 rb1_0451263_4_0 rb1_4015263_4_0 rb1_0415263_4_0 rb1_0145263_4_0 rb1_4012563_4_0 rb1_0412563_4_0 rb1_0142563_4_0 rb1_0124563_4_0 rb1_4501236_4_0 rb1_4051236_4_0 rb1_0451236_4_0 rb1_4015236_4_0 rb1_0415236_4_0 rb1_0145236_4_0 rb1_4012536_4_0 rb1_0412536_4_0 rb1_0142536_4_0 rb1_0124536_4_0 rb1_4012356_4_0 rb1_0412356_4_0 rb1_0142356_4_0 rb1_0124356_4_0`

525 sensor samples for the job, median 990.0 MHz, median 308.67 W, maximum 69.0 °C, mask 0x5. Checksum `1682822258e2b0a6`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | rb0 | 920.58 | 55.11 | 2.38 | +0.000 | 0.000 |
| 1 | rb1_0123456_4_0 | 919.54 | 55.05 | 0.69 | -0.180 | 0.280 |
| 1 | rb1_4560123_4_0 | 923.74 | 55.30 | 3.07 | +0.471 | 0.171 |
| 1 | rb1_4506123_4_0 | 921.24 | 55.15 | 1.85 | +0.117 | 0.446 |
| 1 | rb1_4056123_4_0 | 917.79 | 54.94 | 0.52 | -0.464 | 0.348 |
| 1 | rb1_0456123_4_0 | 917.60 | 54.93 | 0.50 | -0.549 | 0.370 |
| 1 | rb1_4501623_4_0 | 917.89 | 54.95 | 2.09 | -0.128 | 0.344 |
| 1 | rb1_4051623_4_0 | 917.68 | 54.93 | 1.16 | -0.385 | 0.424 |
| 1 | rb1_0451623_4_0 | 921.00 | 55.13 | 1.59 | +0.098 | 0.174 |
| 1 | rb1_4015623_4_0 | 918.60 | 54.99 | 4.72 | +0.251 | 0.938 |
| 1 | rb1_0415623_4_0 | 918.46 | 54.98 | 2.99 | -0.245 | 0.624 |
| 1 | rb1_0145623_4_0 | 918.08 | 54.96 | 1.38 | -0.138 | 0.295 |
| 1 | rb1_4501263_4_0 | 920.91 | 55.13 | 3.28 | -0.559 | 0.185 |
| 1 | rb1_4051263_4_0 | 919.67 | 55.05 | 0.52 | -0.308 | 0.349 |
| 1 | rb1_0451263_4_0 | 920.81 | 55.12 | 1.26 | -0.040 | 0.322 |
| 1 | rb1_4015263_4_0 | 920.89 | 55.13 | 0.56 | -0.076 | 0.349 |
| 1 | rb1_0415263_4_0 | 921.08 | 55.14 | 0.56 | -0.025 | 0.272 |
| 1 | rb1_0145263_4_0 | 920.99 | 55.13 | 2.01 | +0.237 | 0.365 |
| 1 | rb1_4012563_4_0 | 921.43 | 55.16 | 0.92 | -0.003 | 0.335 |
| 1 | rb1_0412563_4_0 | 920.88 | 55.13 | 1.31 | +0.144 | 0.344 |
| 1 | rb1_0142563_4_0 | 918.30 | 54.97 | 0.68 | -0.442 | 0.352 |
| 1 | rb1_0124563_4_0 | 923.10 | 55.26 | 0.84 | +0.231 | 0.375 |
| 1 | rb1_4501236_4_0 | 919.50 | 55.04 | 0.38 | -0.229 | 0.283 |
| 1 | rb1_4051236_4_0 | 926.67 | 55.47 | 2.34 | +0.654 | 0.262 |
| 1 | rb1_0451236_4_0 | 919.52 | 55.04 | 0.65 | -0.369 | 0.348 |
| 1 | rb1_4015236_4_0 | 920.80 | 55.12 | 0.81 | -0.137 | 0.371 |
| 1 | rb1_0415236_4_0 | 917.73 | 54.94 | 5.52 | -1.209 | 0.472 |
| 1 | rb1_0145236_4_0 | 919.67 | 55.05 | 0.36 | -0.222 | 0.340 |
| 1 | rb1_4012536_4_0 | 918.97 | 55.01 | 2.56 | +0.115 | 0.085 |
| 1 | rb1_0412536_4_0 | 918.06 | 54.96 | 0.22 | -0.440 | 0.322 |
| 1 | rb1_0142536_4_0 | 922.92 | 55.25 | 2.22 | +0.431 | 0.258 |
| 1 | rb1_0124536_4_0 | 918.33 | 54.97 | 1.31 | -0.194 | 0.316 |
| 1 | rb1_4012356_4_0 | 919.03 | 55.02 | 1.45 | -0.179 | 0.458 |
| 1 | rb1_0412356_4_0 | 917.66 | 54.93 | 1.04 | -0.313 | 0.394 |
| 1 | rb1_0142356_4_0 | 918.23 | 54.97 | 0.15 | -0.439 | 0.309 |
| 1 | rb1_0124356_4_0 | 919.59 | 55.05 | 1.65 | -0.300 | 0.573 |


The first choice of the selector ranked highest by
paired mean for four-row groups, +1.172% with paired
standard error 0.152 percentage points. Keeping the
original order of the four-row groups still gave
+0.978%. The two-row order search was less promising.
The leading +0.654% for 4051236 was selected from
35 results. It requires a repeat.

The rc1_0124563_8_0 result reversed in the phase and
body comparisons with the card near 70 °C. For a separate
temperature check repeat the same weights and biases with
a 55 °C starting gate. Use 49 launches per sample, two
untimed conditioning rounds and six timed rounds, with
the original first product, rc1 and re6. Reuse 302, 7434,
748 and 69510 from the order, phase, body and repeat tests.
This also checks if differences across random inputs can
explain the direction of the change.

### Four-row panel changes

`RAND=7434 rd11 25 8 0 rb0 rc1_0124563_0_0 rc1_0124563_0_1 rc1_0124563_0_2 rc1_0124563_0_4 rc1_0124563_2_0 rc1_0124563_2_1 rc1_0124563_2_2 rc1_0124563_2_4 rc1_0124563_4_0 rc1_0124563_4_1 rc1_0124563_4_2 rc1_0124563_4_4 rc1_0124563_6_0 rc1_0124563_6_1 rc1_0124563_6_2 rc1_0124563_6_4 rc1_0124563_8_0 rc1_0124563_8_1 rc1_0124563_8_2 rc1_0124563_8_4 rc1_0124563_10_0 rc1_0124563_10_1 rc1_0124563_10_2 rc1_0124563_10_4 rc1_0124563_12_0 rc1_0124563_12_1 rc1_0124563_12_2 rc1_0124563_12_4 rc1_0124563_14_0 rc1_0124563_14_1 rc1_0124563_14_2 rc1_0124563_14_4`

312 sensor samples for the job, median 945.0 MHz, median 308.98 W, maximum 70.0 °C, mask 0x4. Checksum `335762f2395b17b7`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | rb0 | 925.00 | 55.37 | 1.23 | +0.000 | 0.000 |
| 1 | rc1_0124563_0_0 | 920.28 | 55.09 | 1.43 | -0.624 | 0.159 |
| 1 | rc1_0124563_0_1 | 921.04 | 55.14 | 2.55 | -0.318 | 0.291 |
| 1 | rc1_0124563_0_2 | 920.38 | 55.10 | 0.68 | -0.570 | 0.212 |
| 1 | rc1_0124563_0_4 | 924.43 | 55.34 | 1.44 | -0.073 | 0.125 |
| 1 | rc1_0124563_2_0 | 924.24 | 55.33 | 2.74 | -0.185 | 0.389 |
| 1 | rc1_0124563_2_1 | 922.16 | 55.20 | 1.69 | -0.397 | 0.193 |
| 1 | rc1_0124563_2_2 | 924.32 | 55.33 | 1.92 | -0.166 | 0.271 |
| 1 | rc1_0124563_2_4 | 922.40 | 55.22 | 1.08 | -0.362 | 0.124 |
| 1 | rc1_0124563_4_0 | 922.78 | 55.24 | 1.35 | -0.481 | 0.172 |
| 1 | rc1_0124563_4_1 | 921.14 | 55.14 | 2.42 | -0.255 | 0.042 |
| 1 | rc1_0124563_4_2 | 923.50 | 55.28 | 1.37 | -0.257 | 0.242 |
| 1 | rc1_0124563_4_4 | 921.62 | 55.17 | 3.13 | -0.226 | 0.392 |
| 1 | rc1_0124563_6_0 | 920.09 | 55.08 | 1.14 | -0.491 | 0.099 |
| 1 | rc1_0124563_6_1 | 923.34 | 55.27 | 0.82 | -0.308 | 0.175 |
| 1 | rc1_0124563_6_2 | 920.26 | 55.09 | 1.83 | -0.596 | 0.307 |
| 1 | rc1_0124563_6_4 | 924.53 | 55.34 | 1.47 | -0.282 | 0.201 |
| 1 | rc1_0124563_8_0 | 919.35 | 55.03 | 1.47 | -0.544 | 0.181 |
| 1 | rc1_0124563_8_1 | 922.30 | 55.21 | 0.46 | -0.457 | 0.135 |
| 1 | rc1_0124563_8_2 | 923.37 | 55.28 | 1.95 | -0.240 | 0.118 |
| 1 | rc1_0124563_8_4 | 925.08 | 55.38 | 1.42 | -0.262 | 0.182 |
| 1 | rc1_0124563_10_0 | 921.37 | 55.16 | 2.33 | -0.274 | 0.423 |
| 1 | rc1_0124563_10_1 | 922.26 | 55.21 | 2.01 | -0.525 | 0.277 |
| 1 | rc1_0124563_10_2 | 921.13 | 55.14 | 1.90 | -0.375 | 0.244 |
| 1 | rc1_0124563_10_4 | 924.50 | 55.34 | 1.67 | -0.273 | 0.219 |
| 1 | rc1_0124563_12_0 | 922.97 | 55.25 | 1.25 | -0.274 | 0.177 |
| 1 | rc1_0124563_12_1 | 923.09 | 55.26 | 0.85 | -0.415 | 0.248 |
| 1 | rc1_0124563_12_2 | 925.56 | 55.41 | 3.13 | +0.098 | 0.388 |
| 1 | rc1_0124563_12_4 | 921.34 | 55.15 | 1.28 | -0.457 | 0.077 |
| 1 | rc1_0124563_14_0 | 921.39 | 55.16 | 1.46 | -0.402 | 0.095 |
| 1 | rc1_0124563_14_1 | 922.07 | 55.20 | 1.77 | -0.348 | 0.100 |
| 1 | rc1_0124563_14_2 | 924.79 | 55.36 | 1.84 | +0.069 | 0.178 |
| 1 | rc1_0124563_14_4 | 921.04 | 55.14 | 1.30 | -0.531 | 0.156 |

### Code shape and buffer sizes

`RAND=748 rd11 46 10 0 rb0 rb1_0124563_4_0 rc0_0124563_8_0 rc1_0124563_8_0 rc2_0124563_8_0 rc5_0124563_8_0 re0_0124563_4_0 re6_0124563_8_0 re9_0124563_8_0 re12_0124563_8_0 re12s_0124563_8_0`

232 sensor samples for the job, median 945.0 MHz, median 308.99 W, maximum 71.0 °C, mask 0x4. Checksum `219ac27ed6994105`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | rb0 | 924.60 | 55.35 | 1.26 | +0.000 | 0.000 |
| 1 | rb1_0124563_4_0 | 921.86 | 55.18 | 2.22 | -0.356 | 0.139 |
| 1 | rc0_0124563_8_0 | 917.90 | 54.95 | 1.68 | -0.758 | 0.092 |
| 1 | rc1_0124563_8_0 | 918.79 | 55.00 | 1.81 | -0.559 | 0.183 |
| 1 | rc2_0124563_8_0 | 919.82 | 55.06 | 1.60 | -0.555 | 0.300 |
| 1 | rc5_0124563_8_0 | 919.52 | 55.04 | 1.54 | -0.552 | 0.289 |
| 1 | re0_0124563_4_0 | 915.19 | 54.79 | 0.70 | -1.155 | 0.206 |
| 1 | re6_0124563_8_0 | 920.56 | 55.11 | 1.65 | -0.373 | 0.130 |
| 1 | re9_0124563_8_0 | 890.41 | 53.30 | 1.42 | -3.899 | 0.232 |
| 1 | re12_0124563_8_0 | 914.78 | 54.76 | 0.93 | -1.090 | 0.132 |
| 1 | re12s_0124563_8_0 | 882.79 | 52.85 | 1.34 | -4.622 | 0.133 |

### Repeat on a different input

`RAND=69510 rd11 74 12 0 rb0 rb1_4051236_4_0 rb1_0124563_4_0 rc0_0124563_8_0 rc1_0124563_8_0 rc1_0124563_12_2 rc1_0124563_14_2 re6_0124563_8_0`

313 sensor samples for the job, median 960.0 MHz, median 308.92 W, maximum 71.0 °C, mask 0x4. Checksum `d78bf0065e70230d`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | rb0 | 925.42 | 55.40 | 0.92 | +0.000 | 0.000 |
| 1 | rb1_4051236_4_0 | 926.39 | 55.46 | 0.80 | +0.153 | 0.127 |
| 1 | rb1_0124563_4_0 | 920.32 | 55.09 | 1.83 | -0.478 | 0.056 |
| 1 | rc0_0124563_8_0 | 924.22 | 55.33 | 1.15 | -0.147 | 0.196 |
| 1 | rc1_0124563_8_0 | 922.67 | 55.23 | 1.11 | -0.292 | 0.130 |
| 1 | rc1_0124563_12_2 | 925.26 | 55.39 | 1.41 | +0.010 | 0.146 |
| 1 | rc1_0124563_14_2 | 924.24 | 55.33 | 1.30 | -0.054 | 0.216 |
| 1 | re6_0124563_8_0 | 923.22 | 55.27 | 1.12 | -0.162 | 0.099 |


With the device fully warm, the first-row setting
rc1_0124563_8_0 went from +1.172% in the first
order comparison to −0.544%, −0.559% and −0.292%
in three subsequent jobs. The leading 4051236 two-row
choice also fell to +0.153%, with SE 0.127 percentage
points on the repeat. Longer rings and changing the
priority in the cache gave no consistent improvement.
The two panel changes that led the first phase search
fell to +0.010% and −0.054% in the new comparison.

`VERIFY=1 RAND=4615 timeout -k2 60 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 0 0 rb0 rc0_0124563_8_0 rc1_0124563_8_0 re6_0124563_8_0 re9_0124563_8_0`

The separate memory check used the driver's one initial
input and no further randomization rounds. All five
checksums were `2f5faa2548b8eaa4`. Compute Sanitizer
reported zero memory errors.

### Repeat after cooling

```sh
for seed in 302 7434 748 69510
do
  while [ "$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits)" -gt 55 ]
  do
    sleep 1
  done
  RAND=$seed timeout -k2 17 /workspace/scope/rd11 49 6 0 rb0 rc1_0124563_8_0 re6_0124563_8_0
done
```

With 302, 7434, 748 and 69510 respectively, collection
gave 46, 45, 45 and 45 sensor samples between start and
finish. All four runs had 990 MHz median and mask 0x5.
Median watts were 308.66, 308.63, 308.74 and 308.60.
Maximum temperatures were 64, 63, 63 and 63 °C.
Each control and its two variants had the same checksum
as on the corresponding earlier input.

| RAND | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 302 | rc1_0124563_8_0 | 939.40 | 56.23 | 3.19 | -0.039 | 0.572 |
| 302 | re6_0124563_8_0 | 957.18 | 57.30 | 6.87 | +1.777 | 1.439 |
| 302 | rb0 | 946.03 | 56.63 | 4.87 | +0.000 | 0.000 |
| 7434 | re6_0124563_8_0 | 944.94 | 56.57 | 2.89 | -0.898 | 1.384 |
| 7434 | rb0 | 948.47 | 56.78 | 6.01 | +0.000 | 0.000 |
| 7434 | rc1_0124563_8_0 | 955.33 | 57.19 | 5.31 | -0.030 | 1.348 |
| 748 | rc1_0124563_8_0 | 950.68 | 56.91 | 5.01 | +1.424 | 0.701 |
| 748 | re6_0124563_8_0 | 960.23 | 57.48 | 5.54 | +2.934 | 0.881 |
| 748 | rb0 | 932.74 | 55.84 | 5.19 | +0.000 | 0.000 |
| 69510 | rb0 | 945.94 | 56.63 | 4.24 | +0.000 | 0.000 |
| 69510 | rc1_0124563_8_0 | 952.09 | 56.99 | 4.83 | +1.375 | 1.370 |
| 69510 | re6_0124563_8_0 | 936.58 | 56.07 | 5.34 | -0.300 | 0.559 |

The amplitude of the first-layer differences was
comparable to the noise. Two runs were close to
even for rc1. The other two favored it but by less
than the spread. Do not select the additional change
on the basis of these results. Check it in the full
worker and isolate the effect of changes in the 20
independent blocks. Retain the simple original first
layer if inconclusive.

