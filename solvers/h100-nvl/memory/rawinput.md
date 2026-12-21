# Preparing only the 64-byte input rows ahead of the first layer

## Hypothesis before editing, 2026-12-18

The cooperative first product spends 43,400
cycles on active work for 384 by 2048 output
bytes per producer according to [six.md](six.md).
To use six producers with six regular slots,
their work should fit comfortably within a
reader step, even when one pair has to prepare
a band for a smaller set of readers. With the
extra wait for a free slot, the previous loop
at 54,211 cycles per step missed the target of
50,000. Moving the entire embedding into a
separate pass was slower in a complete worker.

Try preparing only X0, the 64 bytes per row
before embedding. Generate each input once
and reorder it into the exact SW64 locations
needed at the first multiply. Use a single
bulk load of 24 KiB per block. The shared copy
is ready for all three warpgroups to compute
on, so a block can now process a band in two
visits of 192 rows. Keep the two visits
independent in separate parts of shared memory
and retain the same weights throughout. Vary
when to start the load. Compare with the
original cooperative product and include the
new preparation kernel in all timing.

The X0 footprint over 896 tiles of 192 rows
is 11,010,048 bytes. Use temporary storage
separate from the physical ring. The 160
tiles on the side keep their current path
initially. Cutting two full steps saves about
100,000 cycles, so the cost of the new launch
must fit well within this. Compare eight
and six producers. Only consider four if
the measured active work per producer can
approach 29,000 cycles. Test the input mapping
and the boundaries of all three shared inputs
and the ring before the device checks.

### Static checks

`g++ -std=c++17 -Wall -Wextra -O3 -Itg12 raw40.cpp -o raw40 && ./raw40`

The checker found one writer for each of
11,010,048 input bytes, verified every one of
22,020,096 activation addresses for single-
and double-buffer layouts, and checked 196,608
16-byte output stores over a band in both
layouts. The weight base moves up by 8192
bytes for the single-buffer case and by
32768 for double buffering. Even then the
last cached bias lies below the ordinary
product's shared-memory allocation. Each
warpgroup waits for completion of its
24 KiB copy. Both versions use the existing
synchronization before publishing the result
to protect the activation bank as well.
The scheduler and global ring are unchanged.

### Test builds

| Build | Input preparation and producer assignment |
|---|---|
| bj0, bj1, bj2 | Eight producers in four pairs as in ua0. Load the input after the previous ring has returned the slot, before the slot wait, or one job ahead with double buffering. |
| bj3, bj4 | Load before the slot wait, with six producers on the original ua1 and ua2 schedules. |
| bj5, bj6, bj7 | All three load choices using ua8 with six regular slots. |
| bj8 | Load before the wait in ua10 with nine slots. |
| bj9 | As bj6 with both 192-row visits unrolled. |
| bj10, bj11, bj12 | As bj6 with 128, 384 or 512 threads in the input generation block, replacing 256. |
| bj13, bj14, bj15 | Record clocks in bj1, bj6 and bj7 as for up0 and up8. |

Both CUDA 13.4.92 and CUDA 12.8.93 compiled
all 16 versions with no spill loads, no spill
stores and no C751 warnings for sm_90a. The
first product used 164 to 166 registers in
the timing binaries and up to 168 with clocks.

### Development measurement, 2026-12-18 UTC

The board for all measurements in this note,
[bulkoutput.md](bulkoutput.md) and
[evencredit.md](evencredit.md) was the same
310 W NVIDIA H100 NVL with driver 595.112.07
and a Xeon Platinum 8452Y. CUDA 13.4.92,
sm_90a with CUTLASS v3.9.2 for the test
libraries and timing drivers. Compare against
ua0 on the selected placement 4012356. See
[startup.md](startup.md) for the corresponding
original worker and the exact binary checked in
this session. The initial paired comparison
used the original implementation with its
previous idle disabled. Both calls passed.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 43022 1 48 > data
VERIFY=1 RAND=402146 timeout -k2 30 /workspace/scope/rd11 1 7 0 ua0_4012356_8_0 ua8_4012356_8_0 bj0_4012356_8_0 bj1_4012356_8_0 bj2_4012356_8_0 bj3_4012356_8_0 bj4_4012356_8_0 bj5_4012356_8_0 bj6_4012356_8_0 bj7_4012356_8_0 bj8_4012356_8_0 bj9_4012356_8_0 bj10_4012356_8_0 bj11_4012356_8_0 bj12_4012356_8_0
VERIFY=1 RAND=402613 timeout -k2 32 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 1 0 ua0_4012356_8_0 ua8_4012356_8_0 bj0_4012356_8_0 bj1_4012356_8_0 bj2_4012356_8_0 bj3_4012356_8_0 bj4_4012356_8_0 bj5_4012356_8_0 bj6_4012356_8_0 bj7_4012356_8_0 bj8_4012356_8_0 bj9_4012356_8_0 bj10_4012356_8_0 bj11_4012356_8_0 bj12_4012356_8_0
```

| Job | Worker | Calls | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Max CPU | Change % | SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q43ctl | orig | 2 | 1026.943 | 61.48 | 0.07 | 1012.5 | 308.11 | 43 | 0x4 | 1.7394 | +0.000 | 0.000 |

All ten reads selected 4012356, median 109.0
microseconds. The comparison matched the
combined first product on seven fresh sets of
weights and biases with the test driver's same
input descriptor. Each of the 14 alternatives
matched all 830,472,192 output bytes of ua0
each time. One more complete comparison with
Compute Sanitizer also passed with zero
errors. The diagnostics have no worker CPU
accounting.

### Instrumented traversal

```sh
for head in 0;do
echo "head $head"
RAND=40910 timeout -k2 42 /workspace/scope/clk17 8 10 "$head" up0_4012356_8_0 up8_4012356_8_0 bj13_4012356_8_0 bj14_4012356_8_0 bj15_4012356_8_0 | awk -v head=$head '{print head,$0}' >> data
done
date -u
```

The five initial hashes matched
`1c3eb13602323817`. Follow the timing procedure
in [six.md](six.md). Show median cycles per
step and final time in microseconds on the
readers. The producer columns are active cycles
per job, wait cycles per job and final time.
All times start inside the first product and
exclude the preceding X0 launch.

| Build | Four rows | Two rows | Octet | Narrow | Active / wait / end | Side start | Side end | Other four end |
|---|---|---|---|---|---|---:|---:|---:|
| bj14_4012356_8_0 | 51214 / 6876.4 | 51345 / 6892.9 | 51099 / 6899.8 | 51026 / 6486.0 | 35882 / 10349 / 6828.9 | 343.0 | 6391.6 | 6591.1 |
| bj15_4012356_8_0 | 51219 / 6961.5 | 51389 / 6984.9 | 51171 / 6985.1 | 51070 / 6568.9 | 35861 / 10465 / 6920.3 | 346.9 | 6484.5 | 6685.7 |
| up8_4012356_8_0 | 54264 / 6856.6 | 54470 / 6887.5 | 54082 / 6891.7 | 53625 / 6438.5 | 43593 / 5467 / 6833.5 | 317.6 | 6031.6 | 6217.3 |
| up0_4012356_8_0 | 50868 / 6877.0 | 51062 / 6908.6 | 50975 / 6797.2 | — | 43377 / 19149 / 6852.3 | 334.7 | 6527.5 | 6524.8 |
| bj13_4012356_8_0 | 51521 / 6989.7 | 51337 / 6973.4 | 51238 / 6847.9 | — | 35781 / 27293 / 6924.3 | 341.3 | 6561.4 | 6561.4 |

### Complete pairs of operations including input preparation

Each timing includes preparation where applicable.
Use the paired change and standard error method
described in [issueorder.md](issueorder.md).

`RAND=402161 timeout -k3 66 /workspace/scope/rd11 29 14 0 ua0_4012356_8_0 ua8_4012356_8_0 bj0_4012356_8_0 bj1_4012356_8_0 bj2_4012356_8_0 bj3_4012356_8_0 bj4_4012356_8_0 bj5_4012356_8_0 bj6_4012356_8_0 bj7_4012356_8_0 bj8_4012356_8_0 bj9_4012356_8_0 bj10_4012356_8_0 bj11_4012356_8_0 bj12_4012356_8_0`

246 samples, 1065.0 MHz, 308.21 W, 52 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| ua0_4012356_8_0 | 1009.61 | 60.44 | 2.18 | +0.000 | 0.000 |
| bj2_4012356_8_0 | 1007.50 | 60.31 | 3.27 | -0.571 | 0.242 |
| bj1_4012356_8_0 | 1002.40 | 60.01 | 3.02 | -1.040 | 0.225 |
| bj0_4012356_8_0 | 1002.63 | 60.02 | 3.44 | -1.040 | 0.217 |
| bj4_4012356_8_0 | 1002.92 | 60.04 | 1.37 | -1.058 | 0.202 |
| bj3_4012356_8_0 | 1000.09 | 59.87 | 2.80 | -1.505 | 0.355 |
| bj5_4012356_8_0 | 999.04 | 59.80 | 3.29 | -1.508 | 0.189 |
| bj6_4012356_8_0 | 997.98 | 59.74 | 1.78 | -1.661 | 0.208 |
| bj10_4012356_8_0 | 996.28 | 59.64 | 2.54 | -1.717 | 0.142 |
| bj9_4012356_8_0 | 993.52 | 59.47 | 2.55 | -1.859 | 0.261 |
| bj7_4012356_8_0 | 994.23 | 59.52 | 3.48 | -1.929 | 0.312 |
| bj12_4012356_8_0 | 994.36 | 59.52 | 2.27 | -1.981 | 0.200 |
| bj11_4012356_8_0 | 990.54 | 59.30 | 3.72 | -2.088 | 0.297 |
| ua8_4012356_8_0 | 984.95 | 58.96 | 2.70 | -2.794 | 0.237 |
| bj8_4012356_8_0 | 972.90 | 58.24 | 3.26 | -4.238 | 0.307 |

### Verdict

Revert. The input copy reduced active cycles on
the six producers from 43,593 to 35,882, but the
wait rose from 5,467 to 10,349. The improvement
over ua8 in bj6 does not recover its loss against
ua0. All the six-producer variants lost at least
1.058% against ua0. The best eight-producer
variant, bj2, lost 0.571%, SE 0.242. The active
time is still well above the target for trying
four producers.

