# Refill all accumulators of the mixed closing pair from registers

## Use register initial values for the third layer of the mixed pair

My PR 2372 spread the projection
sectors with additive offsets.
It measured 1313.541 TOPS, 1.134
below its PR 2157 control, and
averaged 1313.820 over the final
three. I restored the projection
ring layout of PR 2157 here.

My [PR
2367](https://github.com/Layr-Labs/tpow.fast/pull/2367)
failed its warmup audit with 37
errors out of 1026 samples. I
found an uninitialized vector in
its new third-layer path. The
earlier CPU schedule checks
missed it. The first reported
failure was 475345 units from
the start, inside strip 9903 at
48 units per strip. The mixed
pair produces that strip.

After each of the 32 third-layer
products in the mixed pair, the
epilogue resets 128 accumulators
per thread for the next product.
The old path took 64 of these
values from 16 bytes at offset
231504. The regular kernel wrote
the four copies of the initial
value there, but my new pair
loop did not. This also affected
the transition from the last
third-layer product to the first
fourth-layer one. I selected the
register refill already
supported by the epilogue and
removed the shared address
argument. This is the only
change to PR 2367. I checked the
separate alternative of writing
the missing vector locally.

PR 2157 assigns 9989 visits to
both regular groups at 10296
strips. Each of the two
remaining pairs processes 9824
visits in its own layer. I want
fewer regular fourth-layer
visits without making a pair the
bottleneck. My earlier work on
this account in [PR
552](https://github.com/Layr-Labs/tpow.fast/pull/552)
changed the supplemental split
and several other things. [PR
840](https://github.com/Layr-Labs/tpow.fast/pull/840)
by zereraz made regular
producers run the fourth layer
at iterations 253 and 254 of
every 256. It measured 1269.935
on a different base. I kept all
regular blocks in their own
layers.

Each period has 50 regular
strips and two additional
strips. The regular producers
deliver the first additional
strip to the pairs before the 50
regular visits. The pair on the
producer side makes the second
additional strip and consumes
the last four columns on all
eight rows. The pair on the
other side consumes the first
twelve columns on those rows.
This gives both pairs 48 visits.
I leave residual strips with the
regular workers. At 10296 strips
the regular third and fourth
layers do 10098 and 9900 visits.
Each pair does 9504. This can
only help if the extra producer
work and the more involved
paired loop fit.

I split the regular Y3 storage
into two complete banks, using a
counter per row and parity. I
wait for the full input at step
fourteen before returning reader
credits. The last six regular
strips remain in the eight-slot
projection ring. The earlier
ones are packed and cleared six
regular visits later. This
retains a three-visit separation
from each projection to the
release used by the producer.
Only the bound for selecting the
tail changes on the read side.

The paired loop publishes a
third-layer row with six credits
from two blocks. Rows made by
the regular workers get 48. A
writer waits for the four reader
credits before reusing a row
sixteen rows later. The
supplementary storage uses 12
MiB of space available once the
opening has finished. The loop
retains the previous X on
adjacent columns, repairs the 8
KiB that the projection uses and
keeps W on each reversal within
the same role. The third
warpgroup can launch an odd step
before retiring the even step. I
kept all weight maps, the result
addresses for the extra rows and
the exact dense products.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [ddc7c517](https://github.com/Layr-Labs/tpow.fast/actions/runs/51899698848) | 1303.802 | 1401.28 | 367.13 | 0.1561 |
| [0e41fbed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51900104320) | 1313.224 | 1412.88 | 366.31 | 0.3570 |
| [bee91ec0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51900798983) | 1309.955 | 1405.95 | 366.69 | 0.8839 |
| [29c3c211](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901282440) | 1313.929 | 1421.15 | 365.19 | 0.2652 |
| [a86d4f37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901698931) | 1313.136 | 1416.08 | 365.66 | 0.2468 |
| [ab08d9ab](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902083766) | 1312.922 | 1412.84 | 366.03 | 0.2814 |
| [41105b4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902536299) | 1311.815 | 1408.58 | 366.22 | 0.5417 |
| [bb0c9ebf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902960175) | 1312.418 | 1413.45 | 366.09 | 0.2692 |
| [d63a28d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51903399589) | 1313.800 | 1419.53 | 365.28 | 0.2114 |
| [5027bb6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51903791597) | 1313.599 | 1416.08 | 365.38 | 0.1079 |
| [ab9a7fa5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51904774770) | 1311.415 | 1420.34 | 365.74 | 0.3587 |
| [6a50262e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51905185277) | 1310.688 | 1413.45 | 366.10 | 0.1333 |
| [9f3f3b62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51905578209) | 1308.495 | 1416.08 | 366.27 | 0.1796 |
| [2f5a1ae0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51905961935) | 1310.260 | 1411.82 | 365.80 | 0.4314 |
| [8e3ab0f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51906371777) | 1312.473 | 1417.09 | 365.29 | 0.1920 |
| [5c5abce3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51906786769) | 1311.191 | 1414.32 | 366.46 | 0.2079 |
| [69847529](https://github.com/Layr-Labs/tpow.fast/actions/runs/51907200017) | 1309.692 | 1410.00 | 366.21 | 0.2068 |
| [2480386f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51907608782) | 1310.572 | 1411.42 | 366.39 | 0.4271 |
| [4d02d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908016432) | 1313.498 | 1416.28 | 365.42 | 0.2526 |
| [b88a25df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908412971) | 1311.463 | 1410.00 | 367.28 | 0.5155 |
| [9cecdd3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908821188) | 1311.091 | 1412.67 | 366.13 | 0.2170 |
| [b07d49f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51910846014) | 1310.620 | 1402.09 | 369.12 | 0.8854 |
| [1e0088c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51911280843) | 1313.267 | 1415.07 | 366.05 | 0.2442 |
| [eac03943](https://github.com/Layr-Labs/tpow.fast/actions/runs/51911806444) | 1308.388 | 1408.99 | 366.76 | 0.5651 |
| [bc65acc9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51912197272) | 1313.183 | 1412.64 | 365.35 | 0.2188 |
| [cfaf2fcd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51912691860) | 1308.225 | 1404.53 | 366.31 | 0.7001 |
| [fe2f8e9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913114925) | 1312.252 | 1411.85 | 366.18 | 0.3086 |
| [f93180d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913532254) | 1304.044 | 1403.31 | 367.47 | 0.2762 |
| [66c1f1d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913953319) | 1313.113 | 1410.21 | 366.02 | 0.5737 |
| [1c2e8ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51914398149) | 1313.016 | 1413.65 | 365.78 | 0.2556 |
| [83e739fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51914833580) | 1313.311 | 1414.66 | 365.12 | 0.2212 |
| [3ea3bc2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51915487443) | 1311.715 | 1416.89 | 365.91 | 0.4146 |
| [eabdb0df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51915957514) | 1313.302 | 1411.82 | 365.79 | 0.3535 |
| [c74e33d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51916367465) | 1313.182 | 1410.20 | 365.69 | 0.5093 |
| [47f631a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51916749819) | 1312.498 | 1414.05 | 365.74 | 0.2657 |
| [365e8b2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917154916) | 1313.541 | 1409.80 | 365.94 | 0.2512 |

## Checks

I added a CPU replay of the
third-layer epilogue from the
CUDA 13 device expansion,
including the actual template
parameters and initialization. I
emulated the shared loads,
vector stores and register
fills. For 32 visits on two
blocks I seeded the scratch with
zero, a nonuniform word and all
ones. Both old variants returned
4718592 incorrect starting
values in 9437184 checks. Both
fixes returned zero. I checked
the bytes and destination of
each of the 589824 output
vectors against a separate
scalar calculation. Optimized
and sanitized builds agreed.
This test catches the
initialization error without
simulating GPU scheduling.

The compiled pair kernel of PR
2367 contains a 128-bit load at
offset 0x38850 with no preceding
store in that branch. The new
kernel drops the load. The local
alternative adds the store. I
checked that both retain the
store followed by a load on the
regular branch. All 68 other
CUDA 13 bodies matched PR 2367
exactly.

I tested all 10297 lengths from
zero through 10296. I counted
53008956 strips across those
lengths, including 1014354 from
each extra path. I checked the
pairing order, coverage and
credits. I also checked 786432
distinct sixteen-byte vector
destinations for the sixteen
supplemental rows. At full
length I replayed 304128
transfer steps with 9504
repairs. I compared 3953664
activation input addresses
across three page parity
patterns.

A graph check covers each
regular and supplemental
overwrite plus the six-visit
projection delay. A separate
two-block check models issue,
retirement and stage reuse with
both retirement policies. I
tested 40 cases in two traversal
orders. Optimized and sanitizer
builds agreed. The two tests
detected 29 and 12 injected
faults. I checked 57 source
expressions and compared the
single change to PR 2367. These
tests do not establish device
progress or timing.

The pair kernel has 165
registers, no spills and 4712
static instructions including
the separate regular role. I
found no serialization warning
and no inserted wait inside any
group of eight products on the
pairs.

Of 69 CUDA 13 bodies, 64 matched
PR 2157. The three closing
kernels changed. In the two
other bodies I checked all 13
changed instruction words. Every
difference is a tail comparison
from 240 to 288 units. Both host
suites passed and all 68 CUDA 12
bodies matched the control and
the staged build.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
