# Per-column return in the complete worker

## Prediction before changes, 2026-12-19 UTC

The first longer [standalone test](columnslots.md) put cs99g 0.641% ahead
of rf85a, SE 0.094. That is about 0.36 percentage points ahead of the best
short control. The separate cs99n variant on the longer schedule gained
0.503%, SE 0.130. Check these variants in the [cleaned
worker](pairedrelease.md) if the repeat supports them. Roll out the same
publication and acknowledgement mechanism in a development copy. The
standalones grouped all three warpgroups within a block before publishing.
The worker currently uses a separate publication per warpgroup, 48 per
row. Compare a single publication per block and a version retaining 48, in
which only the first warpgroup adds the per-column bit. Expected
full-worker improvement of about 0.1 to 0.3% over the short opening with
no returns on the independent rows. The extra barrier may offset it. Keep
a plain version unless the speedup is clear.

The new fields consume bits 8 to 23 in a single publication word. The
maximum count in bits 0 to 7 is 48. A full count therefore implies a
complete bitmap, valid until reader recovery finishes. Recheck mixed
locations and forced misses at the level of complete output. Keep the two
opening products and partial-grid behavior unchanged.

## Split publication model

```
g++ -std=c++17 -Wall -Wextra -O3 check102.cpp -o check102
./check102
```

Adapted the concurrent model from [column returns](columnslots.md). Check
each of 65,536 possible column masks for seven different orders of all 48
contributions, then test capacities of 4 and 8, both lengths, lead 2 and
48 different families of progress per miss location. Split the column
credit into three increments. Randomize which position among those
increments sets the location bit. Recompute the source slot of each read
and each replay from the resulting publication and verify that it has
never subsequently been overwritten. This exercises the count and
ownership logic. Device visibility and synchronization need separate
checks.

All 45,792 cases passed, 10,889,472 rows including 2,523,011 mixed
placements, 46,041,859 reuses and 5,664,940 rows of replay.

## Worker versions

* c102g uses cs99g with x101s. Four return slots and a probe at step 10
distributed at step 14. The producers publish once per block after a full
block barrier.
* c102w keeps the three warpgroup publications of x101s, with only thread
zero adding the location bit. Same slots and steps.
* c102n uses cs99n with x101i. Eight return slots, a probe at step 8
distributed at step 12, and one publication per block.
* c102z is a diagnostic on g. It limits reuse to alternating columns and
forces an independent miss at step 137 on block 13.
* c102x is a diagnostic on the longer layout, with eight slots, three
publications per block, alternating columns and a forced miss at step 139
on block 13.

```
for l in g n w z x; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/c102$l" tests/vectors/tpow-v1.json 2
done
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/c102g" sm_90a "$tmp/bin134/c128g102"
```

All ten known answers passed. CUDA 13.4.92, using the same options as
x101i, used 158 registers for together with no spills or C751 warnings on
all five versions. In all five the only kernels with changed instruction
sequences were together, finish and extra, as intended. No local loads or
stores and no suspect polling conflicts in those 15 bodies.

The sandboxed CUDA 12.8.93 build c128g102 also passed. Compared with
v128s100 it changed the same three projected kernels and the four opening
kernels identified in [the cleanup](pairedrelease.md), removed one unused
kernel and retained 43 instruction sequences. No local loads or stores in
the three changed projection kernels, no flagged polling conflicts, spills
or C751 warnings.

## Integrated validation

Stock NVIDIA H100 NVL at the default 310 W, driver 595.112.13, EPYC 9654
96-Core Emb Processor, 2026-12-19 UTC. CUDA 13.4.92 except ready43,
r101stage and c128g102 built with CUDA 12.8.93. See [release checks](pairedrelease.md) for all
commands, local throughput and telemetry. Both diagnostic versions and all
four ordinary variants agreed with the controls on all 53 cases and the
Rust checks of 192 distinct units. The ordinary variants additionally
passed the complete local-gpu profile. Their result files identify the
transferred executables exactly.

## Timing

See [paired timing](pairedrelease.md) on the same NVL. All workers beat
ready43 in six of six pairs on calls of 1,013,760 units. Comparing to
their respective parents, c102n improved 0.278% with SE 0.182 over x101i
and c102g gained 0.124% with SE 0.100 over x101s. The 48-publication c102w
gained 0.211% with SE 0.134. The CUDA 12.8.93 build of g had a gain of
0.085% with SE 0.169 over r101stage. There is substantial uncertainty in
all of these estimates. Select g for longer trials because it improved
with both compilers and because of the earlier repeat in
[isolation](columnslots.md).

## Full-size comparison

```
REPS=5 UNITS=4194304 WARM=0 GATE=78 timeout -k2 393 python3 -u /workspace/mirror.py ready43 x101s c102g
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q102long | ready43 | 10 | 996.965 | 59.68 | 0.426 | 975.00 | 308.86 | 58 | 0x4 | 0.0110 | +0.000 | 0.000 | 0/5 |
| q102long | x101s | 10 | 1016.048 | 60.82 | 0.778 | 1020.00 | 308.74 | 58 | 0x4 | 0.0123 | +1.890 | 0.092 | 5/5 |
| q102long | c102g | 10 | 1016.213 | 60.83 | 0.504 | 1020.00 | 308.78 | 58 | 0x4 | 0.0112 | +1.949 | 0.057 | 5/5 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q102long | c102g | x101s | +0.059 | 0.064 | 3/5 | -0.128 | +0.255 |

## Decision

On 4,194,304-unit calls the CUDA 13.4.92 builds x101s and
c102g beat the CUDA 12.8.93 build ready43 in all five pairs.
This comparison includes both code and compiler effects. The former gained 1.890% with standard
error 0.092 percentage points. The latter gained 1.949% with SE
0.057. The direct difference for adding the column decisions
was +0.059% with SE 0.064, winning three of five. We have no
clear full-length advantage for the extra credits. Keep x101s.
The direct comparison between complete workers matters more
here than the isolated improvement in the last two products.
