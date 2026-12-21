# Three phases over four grids

## Prediction before changes, 2026-12-19 UTC

The three-row layout in [triples.md](triples.md)
moves 594 of 1,056 row tiles through six slots.
At the measured 0.358% advantage for that pair,
reducing the number of grid launches and moving
a greater fraction through the ring could make
the change more useful. Aim for 0.8% on the
two products together. The [older design](bundles.md)
used seven separate paired launches with a mix of
two-row and one-row consumers. With three-row
consumers all 16 columns are stationary. Try
only three launches between the ends. Earlier
single-product comparisons of 32-step and 4-step
tails suggested that the short grid at the end
can be disproportionately expensive. Eliminate
it by starting a 36-step final grid at an odd
row. Use this row origin for the physical panel
calculation, including the 384-row phase.

A 64-step ordinary front pass makes 528 rows
of the first product. In two phases of 336
steps and one of 252 steps, let three consumers
read two groups of three extant rows and then
one ring group of three per subsequent step.
The 20 side blocks consume 420, 420 and 315
extant rows in those three launches. The four
producer clusters each execute the full phase
length. Three rows per step except in the final
two steps go into the ring. Other rows append
to the end of the pending rows.

| Phase | Consumed prefix | Appended | Through ring |
|---|---|---|---|
| A | 0..425 | 528..869 | 1470..2471 |
| B | 426..851 | 870..1211 | 2472..3473 |
| C | 852..1172 | 1212..1469 | 3474..4223 |

The last ordinary grid consumes rows 1173..1469.
Of 4,224 inputs to the second product, 2,754
would go through the ring, or 65.2%. The number
of steps is 64 + 336 + 336 + 252 + 36 = 1,024.
Launching the three-row pair four times would
take 1,028. Keep the two 3,321,888,768-byte
activation buffers separate in the development
test. Compare against both ordinary grids and
repeated independent three-row pairs. Verify
the largest address and every reused slot.

Three paired layouts passed the static checks
for 35 placements each. trex0..3 compiled with
159 registers, without spills or serialization.
Try the leading transfer choices with the earlier
credit of [triplecredits.md](triplecredits.md).
Keep the number and order of launch phases fixed
to separate the effect of this change.

The first run printed -973078528 in the diagnostic for
unsigned XN=3,321,888,768 bytes. It used %d. The copies,
allocations and full comparison used XN (XN/4 unsigned
32-bit words), without any signed conversion. Correct
the status format to %u and rerun, leaving every GPU
instruction unchanged in the tested shared objects.
Expected effect on throughput zero.

See [triplecredits.md](triplecredits.md) for
the same NVL rental, control and measurement
definitions. tbase0 repeats the independent
pair four times. tbase1 repeats trio0 four
times. trex0 has the trio0 transfer pattern.
trex1 uses the two extra W relays, trex2 reuses
that and uses four X senders, trex3 retains the
relay and waits on step 14. trex4..7 all use
the earlier consumer return after the step-14
commits with an extra wait on step 15 and the
step-14 overwrite wait. trex5 also publishes
before reset, trex6 returns from thread 256 and
trex7 uses the relay. The last four use 159
registers except 158 for trex5. All compiled
without spills or C7519.

```
VERIFY=1 RAND=481011 timeout -k2 41 /workspace/scope/rd48 1 3 0 tbase0_0124563_8_0 tbase1_0124563_8_0 trex0_0124563_8_0 trex1_0124563_8_0 trex2_0124563_8_0 trex3_0124563_8_0 trex4_0124563_8_0 trex5_0124563_8_0 trex6_0124563_8_0 trex7_0124563_8_0
VERIFY=1 RAND=487133 timeout -k2 32 /workspace/scope/rd48u 1 3 0 tbase0_0124563_8_0 tbase1_0124563_8_0 trex0_0124563_8_0 trex1_0124563_8_0 trex2_0124563_8_0 trex3_0124563_8_0 trex4_0124563_8_0 trex5_0124563_8_0 trex6_0124563_8_0 trex7_0124563_8_0
VERIFY=1 RAND=48717 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd48u 1 0 0 tbase0_0124563_8_0 tbase1_0124563_8_0 trex0_0124563_8_0 trex1_0124563_8_0 trex2_0124563_8_0 trex3_0124563_8_0 trex4_0124563_8_0 trex5_0124563_8_0 trex6_0124563_8_0 trex7_0124563_8_0
```

Both the original and the corrected driver
compared the full output on an initial input
and three additional inputs. The corrected
driver reported 3,321,888,768 bytes on all
three rounds. A new input under memcheck
reported zero errors. All three invocations
agreed with four independent pairs.

`RAND=481427 timeout -k3 84 /workspace/scope/rd48 6 12 0 tbase0_0124563_8_0 tbase1_0124563_8_0 trex0_0124563_8_0 trex1_0124563_8_0 trex2_0124563_8_0 trex3_0124563_8_0 trex4_0124563_8_0 trex5_0124563_8_0 trex6_0124563_8_0 trex7_0124563_8_0`

234 samples, 1020.0 MHz, 308.21 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| tbase1_0124563_8_0 | 1004.24 | 60.12 | 1.59 | +0.733 | 0.345 |
| trex2_0124563_8_0 | 1000.10 | 59.87 | 1.19 | +0.530 | 0.181 |
| trex4_0124563_8_0 | 1002.51 | 60.01 | 1.38 | +0.498 | 0.265 |
| trex5_0124563_8_0 | 1003.61 | 60.08 | 2.46 | +0.488 | 0.293 |
| trex1_0124563_8_0 | 1002.21 | 59.99 | 1.45 | +0.472 | 0.148 |
| trex7_0124563_8_0 | 1000.71 | 59.90 | 1.77 | +0.372 | 0.367 |
| trex0_0124563_8_0 | 1000.03 | 59.86 | 1.33 | +0.358 | 0.218 |
| trex6_0124563_8_0 | 1000.31 | 59.88 | 1.49 | +0.349 | 0.289 |
| trex3_0124563_8_0 | 997.83 | 59.73 | 1.36 | +0.148 | 0.275 |
| tbase0_0124563_8_0 | 994.98 | 59.56 | 1.92 | +0.000 | 0.000 |

The larger run compares the best of the eight
new versions with both controls.

`RAND=481548 timeout -k3 54 /workspace/scope/rd48 10 14 0 tbase0_0124563_8_0 tbase1_0124563_8_0 trex2_0124563_8_0`

135 samples, 1005.0 MHz, 308.16 W, 71 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| tbase1_0124563_8_0 | 996.55 | 59.66 | 1.14 | +0.850 | 0.182 |
| trex2_0124563_8_0 | 992.74 | 59.43 | 1.79 | +0.613 | 0.320 |
| tbase0_0124563_8_0 | 985.85 | 59.02 | 2.23 | +0.000 | 0.000 |

trex2 improved on four independent pairs
by 0.613%, SE 0.320. Compared with four trio0
pairs, it was slower by 0.236%, SE 0.184 and
won two of seven paired observations. The
increase in ring coverage and the four fewer
iterations did not improve on the smaller
three-row schedule. Leave out the larger
buffers and the three-phase kernel.
