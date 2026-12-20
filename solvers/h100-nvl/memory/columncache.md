# Cache choices for a three-row handoff, 2026-12-19 UTC

The 20-column intermediate holds 2.8125 MiB of
useful bytes at a time. The writer uses streaming
stores even for these slots, and the readers
request evict-first. Cheap eviction benefits
rows never touched again, but the live slots
will be overwritten, and a spill could cost
both a dirty write and a later read. For this
small working set compare normal and evict-last
loads in the three-row clusters, evict-last
stores on just the live rows or on the paired
output, and explicit evict-first on the final
output. Earlier full-size ordinary products and
the input generator have different eviction
pressure. Predict 15–75 us on the two-product
test at 14 ms if eviction is still a factor.
Use the same placement and ownership as the
fully checked [troll12](rollingcolumns.md).
Do not transfer data or results between seeds.

CUDA 13.4.92 sm_90a built 16 cases. tcache4
and tcache10 used a predicate to steer only
live intermediate writes to a different
priority. These incurred 4-byte spill stores
and loads at 168 registers. Exclude both.
All remaining cases used 161 registers with
zero spill, stack or C7519 reports.

tcache0 and 1 choose normal or last for
three-row input reads. tcache2 and 3 choose
normal or last for the producer stores.
tcache5 and 6 select first or normal for the
consumer stores. tcache7 leaves producer stores
plain. tcache8 and 9 add last or normal loads
to tcache3. tcache11 adds first on consumer
stores to tcache8. tcache12 uses cg for the
producer, tcache13 leaves the consumer stores
plain, tcache14 selects first for the producer
and tcache15 selects normal for both intermediate
accesses. This changes neither the addresses
nor the ownership and dependency checks.

## First measurements

Use the [same rental](combinedpair.md) and
placement 0145236. The 570.195.03 driver needed
a CUDA 12.8 build. For the shared modules use
`nvcc -O3 -std=c++17 -gencode arch=compute_90a,code=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin128/$f.so"`.
All new shared modules used 160 registers with
zero handoff stack, spills or C7519. Each byte
comparison covers 830,472,192 output bytes.
See [triplecredits.md](triplecredits.md) for
table definitions. The timed scan started after
the GPU reached 62 °C or lower, but later reached
85 °C with thermal limiting. Keep only the
correctness result. Do not rank the timings.

```
VERIFY=1 RAND=511294 timeout -k2 41 /workspace/scope/rd46 1 3 0 pairfour_0145236_8_0 trio0_0145236_8_0 troll12_0145236_8_0 tcache0_0145236_8_0 tcache1_0145236_8_0 tcache2_0145236_8_0 tcache3_0145236_8_0 tcache5_0145236_8_0 tcache6_0145236_8_0 tcache7_0145236_8_0 tcache8_0145236_8_0 tcache9_0145236_8_0 tcache11_0145236_8_0 tcache12_0145236_8_0 tcache13_0145236_8_0 tcache14_0145236_8_0 tcache15_0145236_8_0
VERIFY=1 RAND=51192 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0145236_8_0 trio0_0145236_8_0 troll12_0145236_8_0 tcache0_0145236_8_0 tcache1_0145236_8_0 tcache2_0145236_8_0 tcache3_0145236_8_0 tcache5_0145236_8_0 tcache6_0145236_8_0 tcache7_0145236_8_0 tcache8_0145236_8_0 tcache9_0145236_8_0 tcache11_0145236_8_0 tcache12_0145236_8_0 tcache13_0145236_8_0 tcache14_0145236_8_0 tcache15_0145236_8_0
```

All 17 kernels agreed on the first input, three
additional inputs and one input under memcheck.
Memcheck reported zero errors.

`RAND=511151 timeout -k3 40 /workspace/scope/rd46 6 10 0 pairfour_0145236_8_0 trio0_0145236_8_0 troll12_0145236_8_0 tcache0_0145236_8_0 tcache1_0145236_8_0 tcache2_0145236_8_0 tcache3_0145236_8_0 tcache5_0145236_8_0 tcache6_0145236_8_0 tcache7_0145236_8_0 tcache8_0145236_8_0 tcache9_0145236_8_0 tcache11_0145236_8_0 tcache12_0145236_8_0 tcache13_0145236_8_0 tcache14_0145236_8_0 tcache15_0145236_8_0`

89 samples, 960.0 MHz, 308.93 W, 85 °C, mask 0x25.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0145236_8_0 | 966.69 | 57.87 | 10.01 | +0.000 | 0.000 |
| trio0_0145236_8_0 | 967.78 | 57.93 | 8.26 | -0.405 | 0.282 |
| tcache12_0145236_8_0 | 954.64 | 57.15 | 6.30 | -0.464 | 0.384 |
| tcache0_0145236_8_0 | 954.25 | 57.12 | 6.33 | -0.668 | 0.454 |
| tcache7_0145236_8_0 | 954.45 | 57.14 | 10.52 | -0.735 | 0.537 |
| tcache13_0145236_8_0 | 954.14 | 57.12 | 8.30 | -0.759 | 0.497 |
| troll12_0145236_8_0 | 954.32 | 57.13 | 8.75 | -0.769 | 0.554 |
| tcache2_0145236_8_0 | 954.55 | 57.14 | 6.46 | -0.803 | 0.491 |
| tcache9_0145236_8_0 | 954.30 | 57.13 | 5.83 | -0.855 | 0.331 |
| tcache14_0145236_8_0 | 958.13 | 57.36 | 14.27 | -0.862 | 0.435 |
| tcache5_0145236_8_0 | 960.54 | 57.50 | 11.86 | -0.875 | 0.324 |
| tcache8_0145236_8_0 | 954.12 | 57.12 | 14.28 | -1.294 | 0.347 |
| tcache3_0145236_8_0 | 954.33 | 57.13 | 14.29 | -1.403 | 0.375 |
| tcache1_0145236_8_0 | 955.57 | 57.20 | 12.37 | -1.424 | 0.571 |
| tcache6_0145236_8_0 | 953.83 | 57.10 | 10.93 | -1.507 | 0.221 |
| tcache11_0145236_8_0 | 950.96 | 56.93 | 10.92 | -1.898 | 0.230 |
| tcache15_0145236_8_0 | 954.19 | 57.12 | 9.56 | -2.004 | 0.452 |

## Repeat on the second card

The [complete worker notes](combinedpair.md)
give the control, 310 W limit and driver
595.112.13. CUDA 13.4.92, sm_90a and the
flags in [triples.md](triples.md). Placement
0124563. No thermal limiting in this repeat.

```
VERIFY=1 RAND=531294 timeout -k2 41 /workspace/scope/rd46 1 3 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll12_0124563_8_0 tcache0_0124563_8_0 tcache1_0124563_8_0 tcache2_0124563_8_0 tcache3_0124563_8_0 tcache5_0124563_8_0 tcache6_0124563_8_0 tcache7_0124563_8_0 tcache8_0124563_8_0 tcache9_0124563_8_0 tcache11_0124563_8_0 tcache12_0124563_8_0 tcache13_0124563_8_0 tcache14_0124563_8_0 tcache15_0124563_8_0
VERIFY=1 RAND=53269 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll12_0124563_8_0 tcache0_0124563_8_0 tcache1_0124563_8_0 tcache2_0124563_8_0 tcache3_0124563_8_0 tcache5_0124563_8_0 tcache6_0124563_8_0 tcache7_0124563_8_0 tcache8_0124563_8_0 tcache9_0124563_8_0 tcache11_0124563_8_0 tcache12_0124563_8_0 tcache13_0124563_8_0 tcache14_0124563_8_0 tcache15_0124563_8_0
```

All kernels matched the reference on four
full inputs and one more under memcheck.
The error count was zero.

`RAND=531151 timeout -k3 108 /workspace/scope/rd46 18 12 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll12_0124563_8_0 tcache0_0124563_8_0 tcache1_0124563_8_0 tcache2_0124563_8_0 tcache3_0124563_8_0 tcache5_0124563_8_0 tcache6_0124563_8_0 tcache7_0124563_8_0 tcache8_0124563_8_0 tcache9_0124563_8_0 tcache11_0124563_8_0 tcache12_0124563_8_0 tcache13_0124563_8_0 tcache14_0124563_8_0 tcache15_0124563_8_0`

295 samples, 1035.0 MHz, 308.02 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| tcache1_0124563_8_0 | 1007.35 | 60.30 | 2.36 | +2.413 | 0.163 |
| tcache5_0124563_8_0 | 1004.39 | 60.12 | 1.63 | +2.191 | 0.231 |
| troll12_0124563_8_0 | 1004.08 | 60.11 | 2.14 | +2.133 | 0.288 |
| tcache0_0124563_8_0 | 1003.11 | 60.05 | 1.68 | +2.084 | 0.124 |
| tcache14_0124563_8_0 | 1002.82 | 60.03 | 1.97 | +2.071 | 0.210 |
| tcache12_0124563_8_0 | 1002.79 | 60.03 | 1.84 | +1.895 | 0.216 |
| tcache6_0124563_8_0 | 1000.25 | 59.88 | 1.40 | +1.803 | 0.210 |
| tcache3_0124563_8_0 | 1002.85 | 60.03 | 1.93 | +1.772 | 0.287 |
| tcache15_0124563_8_0 | 1001.07 | 59.93 | 1.45 | +1.760 | 0.104 |
| tcache13_0124563_8_0 | 999.24 | 59.82 | 2.57 | +1.749 | 0.210 |
| tcache11_0124563_8_0 | 999.76 | 59.85 | 1.30 | +1.737 | 0.142 |
| tcache7_0124563_8_0 | 999.72 | 59.85 | 1.24 | +1.735 | 0.223 |
| trio0_0124563_8_0 | 999.87 | 59.85 | 1.62 | +1.723 | 0.179 |
| tcache2_0124563_8_0 | 1000.26 | 59.88 | 1.58 | +1.716 | 0.252 |
| tcache9_0124563_8_0 | 999.06 | 59.81 | 1.47 | +1.624 | 0.194 |
| tcache8_0124563_8_0 | 998.30 | 59.76 | 1.88 | +1.513 | 0.208 |
| pairfour_0124563_8_0 | 980.28 | 58.68 | 1.67 | +0.000 | 0.000 |

tcache1 used last-priority eviction for the
three-row input. Its six paired gains over
troll12 were positive five times, with mean
0.276% and SE 0.141. tcache5 gained 0.058%,
SE 0.220. Compare tcache1 directly with troll12
on new data.

## Independent repeat

`RAND=536717 timeout -k3 30 /workspace/scope/rd46 23 14 0 troll12_0124563_8_0 tcache1_0124563_8_0`

53 samples, 1035.0 MHz, 307.97 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0124563_8_0 | 1014.29 | 60.72 | 8.98 | +0.000 | 0.000 |
| tcache1_0124563_8_0 | 993.42 | 59.47 | 6.25 | -1.166 | 1.144 |

tcache1 won only three of seven paired
observations. The large spread persists even
without a thermal limit flag. Keep the existing
input cache hint. None of the tested changes
established a reproducible gain.
