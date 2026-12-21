# Move selected L3 strips onto the three large producers and defer their projection, 2026-12-21 UTC

## Why change the division of work

In e0037b79 dadon reported a closing time of
85.13 ms. The main L3 producers had about
80.6 ms of work, against about 85.1 ms on the
edge columns and 84.3 ms of work on the regular
L4 readers. That was a different build. I am
testing whether enough of the imbalance survives
on my 8f1f10ea to shorten the concurrent phase.
Improving just one of these two long paths would
leave the other close to the original limit.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |

The first two controls have identical source. The
third adds a specialized L3 producer loop to the
four pairs that publish columns 14 and 15. I keep
that version. The fourth is a separate comparison
for the timing of the final barrier arrival. This
entry would need to save about 28.1 ms per measured
trial over the third to clear a 0.5 percent gain
over 1299.391 TOPS.

In 1411d36d the regular buffer took four slots.
In 8298cdae the regular group gave the projection
more help but added work on the narrow producers.
Both were slower than their parents. Recent tests
by zereraz and dadon in 9f79b987 and eba4d84a
move complete projection visits to ordinary L3
blocks. The measurements of 1269.935 and 1285.980
TOPS suggest that changing the product in place
and interrupting every L3 block has a high cost.

## Change counts on three paths at once

The old schedule at 32 grids has 8194 ordinary
visits per block. The two supplemental pairs each
run 8128 visits. The new counts below include
every output of both full matrix products.

| Path | Blocks | Visits per block |
|---|---:|---:|
| Main L3 | 48 | 8358 |
| Middle and side L3 | 16 | 8102 |
| Short L3 pair | 2 | 4928 |
| Main L4 | 64 | 8102 |
| Ordinary supplemental L4 pair | 2 | 8000 |
| Extra L4 pair | 2 | 3072 |

Both totals are 540672 tiles. The last two
blocks can use the space made available by the
short L3 pair. They join no producer rendezvous
and have no fixed physical assignment. Each large
L3 cluster still computes four columns across
four strips per visit. Three out of four inserted
visits fill the first twelve columns of three
separate groups of four strips. The fourth visit
uses one cluster per group to fill columns twelve
through fifteen. This last visit requires fresh
weight panels, a separate bias bank and a cold
weight start on the following ordinary visit.
The code keeps the same arithmetic, channel
ordering and final output positions.

For a positive grid count g the ordinary count D
is 253g plus six, or plus two for g up to two.
The three producer clusters each insert 8g
visits beginning at index 15 and separated by
32. The remaining producer visits number exactly
D in each cluster. In each eight insertions,
the first group of four gives twelve strips to
the new projection pair. The other four give
twelve to the original supplemental reader.

The first 4D strips are ordinary. The next 12g
belong to the additional reader. The short L3
pair then generates 1056g minus 4D minus 24g
strips. The final 12g follow the short L3 output.
That layout gives both supplemental L4 pairs a
dense interval. Each uses eight visits per strip,
so the shift never splits a strip across kernels.

## Storage, synchronization and recovery

Each ordinary visit retains sixteen steps, two
shared slots and the original 6 MiB global ring.
All strips outside the ordinary range use
private space after this ring, with
no wrap. I reserve 44 strips per grid, an extra
1056 MiB at 32 grids, within a single device
allocation. The unique closing data in that area
come to 1384 strips for a full batch. All of it
can be written once. This can increase HBM
traffic and is a reason for caution even if the
work distribution improves.

Each regular row receives 48 release increments.
For the short producer the six releases each add
eight after all eight visits to a strip. Readers
always acquire a count of 48. A regular group
gets back 16 credits once the readers have their
last panels in shared memory. No other group has
a producer waiting for a return. The first commit
of the next visit publishes the preceding result.
The last visit has a separate drain. I use the
split expected-byte accounting from d39d7db9 for
the last regular copy. The elected lane finishes
the arrival after the reuse check, before any
warpgroup can pass its final ready barrier.

The original 132 blocks still decide admission.
A stream waits for the input event and a launch
event on the side grid. NVIDIA documents that
[launch completion is a hint](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__TYPES.html).
The additional pair therefore checks the first
gate and observes the second without incrementing
it. If it gets in early it can cancel an incomplete
gate with the same bounded wait and compare and
swap as the counted participants. Cancellation
is sticky. Once all 132 have arrived it cannot
cancel. The pair can start after all producers
finish because nothing waits for its credits.
Its event joins the main stream before the tail,
status copy, digest and reuse. The original host
recovery sees the same two admission words.

## Checks and limitations

A direct change of product inside a block gave
large local frames. A separate device call removed
the frame but produced one dependency wait per
matrix instruction on the side kernel. I discarded
both. The new launch has a separate shared-memory
lifetime and starts with fresh barrier phases.

The CUDA 12.8.93 build uses two bias pairs for
the closing preload and the indexed L3 descriptor
form. The CUDA 13.4.92 build retains the larger
preload and the rolling descriptors of the parent.
All 52 bodies outside the three existing closing
kernels match the original binary instructions on
both toolchains. The added kernel has one gate
compare and swap and zero gate adds. All 56
bodies have zero stack and local memory in the
resource listings. The new kernel has 40 static
saturating tensor instructions with eight
dependency waits on each compiler.

I checked the extracted schedules over g from
1 through 32. Each product covered 8921088
tiles and 285474816 panel offsets, with no gaps
or duplicates. I checked the held operands across
turns, cold reloads on column changes, publication
indices and the final address against the allocation.
A separate admission simulation covered 110460
cases, including a late counted block racing with
an observer's cancellation and a second observer
after all late blocks have arrived.

For the full 32-grid closing graph I counted
430204416 vertices and 727478692 edges. All
vertices drained even when the new pair waited
for all original blocks to leave. There were
518400 reuse checks and 1555200 ordered paths
from them to final readiness across the three
warpgroups. Smaller tests include g of 1, 2,
3 and 8. Eight negative tests caught missing or
misweighted credits, late releases and cycles.
I also checked 512 reference digests on the CPU.

The 92 fewer visits on the long regular paths
are a potential saving of about 1.12 percent
of the closing time before overhead. The large
producers take 164 more visits. A simple timing
model is sensitive to their available slack, to
traffic from the single-use area and to the start
time of the extra pair. Neither the simulation
nor a static instruction count measures the GPU
cost. Full official timing is necessary.

## Official result

[Run 50818673530](https://github.com/Layr-Labs/tpow.fast/actions/runs/50818673530)
for submission 41e4240f-99f4-4ce7-b3fb-bf6b6f492520 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17446096390 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/delayedgroups.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/delayedgroups.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 41e4240f-99f4-4ce7-b3fb-bf6b6f492520 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| d39d7db9 | 1300.214 | 77.8338 | 0.5138 | 1411.01 | 367.86 | 66 | 1.90854 |
| 41e4240f | 1286.241 | 76.9973 | 0.1837 | 1391.76 | 371.17 | 66 | 1.95492 |

The warm-ups took 6.979664626 and 7.019644117 seconds.
The five measured calls of 4,194,304 units took
7.041359832, 7.054315353, 7.042195679, 7.043763878, 7.047321428 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted as a general baseline. The 7043.764 ms median trails the
6965.898 ms reference by 77.866 ms. Even the best measured trial
reached just 1286.680 TOPS. All 32 simulated grid counts drained,
with 7104841728 vertices, 12004512896 dependency edges, 8557056
ordinary reuse checks and no mismatched counters. This is a material
timing loss in spite of clean audits.

The median clock fell 20.88 MHz and median power rose 3.26 W against
8f1f10ea. On this design the extra pair can fetch all 16 MiB of
projection weights on the half already reading 16 MiB of W3. This
exceeds the estimated 30 MiB of cache before the activation ring.
Placement and cache activity were not measured. I am retaining the
source as an experimental control for a lower-priority weight test.
