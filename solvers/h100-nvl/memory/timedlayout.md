# Fixed-column square groups with a timed choice of cluster order

## Public results

The H100 NVL reports ce089314 by 0xChqrles and f70e021d
by AbdelStark measured 1263.785 and 1263.479 TOPS on
related four-row workers. I checked the seven times in
each, the telemetry, the source files against their
manifests and the posted results. Four supporting comparisons
are in fourrowstudy.md. a0cbc12b used the identity assignment
and scored 1257.959. The change to ce089314 improved the
reported clock, with a slightly larger timing times clock
estimate. Those independent runs measure the combined
outcome on different inputs.

Our 712db4c6 scored 1233.840 when it turned across four
groups of columns on a single input strip. The earlier
two-row 78c996c2 with fixed weight columns scored 1256.753.
Revisit the square shape while keeping those columns fixed
and measuring legal orders directly with the ordinary
product. Use s1971, the concurrent input-order worker with
integer resets. Retain its joint credit and one issuer.
The separate credit trial 14967c23 scored 1255.929.

## What changes

Each of the seven 16-block clusters has four rows by
four columns. The first four groups share all four rows
of an input strip. The other three groups share the next
strip with the 4 by 2 middle cluster and four side pairs.
The remaining two pairs still handle the supplementary
rows and the short final grids still round to the next
supported length. Every block has the same W column
throughout the full main and middle kernels. It retains
the last two W stages at a turn and the projection
weights in registers in group two. The portable fallback
has fourteen 4 by 2 clusters in the main launch.

The ordinary main grid has 2,688 MiB of X requests and
3,139.5 MiB of W requests. The two-row grid had 1,344
and 6,279 MiB respectively. Including the smaller groups,
requested source bytes excluding bias fall by 17.94
percent. This is a count of the actual requested data,
including reuse, before any cache effects. All 132 blocks
still produce the same number of output values.

## Layout selection

Time all 35 ways to select the first four groups. The
existing dummy warmup uses one grid. Rerun its third
hidden product, reading the second result on page zero
and writing the third result on page one. CUDA events
time the actual grid from stream fork to join. Use a
forward and reverse sweep, then keep the prior 0124563
assignment from panels.md, identity and four others for
a second comparison. Among the six choose the smallest
sum of the middle two of four timings. Use the same
layout word for all work, with no lookup of any physical
device identifiers. There is no search on portable groups
and no added delay. No model data crosses seeds.

## Credits and unchanged work

The four-row shape and middle and side split follow the
public comparisons above, cdd72e2a, 7893d8de and f88881c6.
The timing of a complete ordinary product follows up the
prior assignment measurements in panels.md and placement.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Validation

The layout check covered all 35 assignments, both launch
modes and all 128 lengths. It verified 76,231,680 output
tile visits. The separate request check covered 64,438,272
stages including both epilogues and rejected 12 faults.
The dependency graph sorted both products and caught
four deliberate cycles. The selector checks included 70
winner and outlier tests, tie, fallback and error cases.
An extracted stream simulation covered 811,008 schedules
and caught ten negative controls. See fourrowstudy.md
for commands, exclusions and limitations.

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 31 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
