# H100 NVL worker with a buffered first product

Starting from 7bc77a09 and our 313e3305, this change overlaps the
64-term embedding and the first 4096-term product. The main launch
writes new rows into a small ring of activation storage. Subsequent
products use the previous stationary weight schedule with a change
to the starting K panel. The 175-second initial wait is unchanged.

## Tile coverage and synchronization

The full grid contains 202,752 rows. On devices supporting a
cooperative launch of seven 16-block clusters, the first six
clusters execute 138 iterations, each covering six tiles of
192 rows across all 4,096 columns. The final cluster assigns
eight blocks to the next 68 row tiles in four passes per pair of
tiles. The other eight blocks form four embedding pairs. Each
pair expands input rows and applies the two halves of the embedding
weights to one 384-row band. The 20 blocks running independently
of this launch cover the last 160 row tiles. They have a separate
120 MiB embedding result. Together the three regions cover
`6*138 + 2*34 + 160 = 1056` tiles.

The main embedding buffer holds six regular and two supplementary
bands. Each band is 1.5 MiB. The input footprint for the first
product therefore drops from 792 MiB to 132 MiB plus 4 KiB for
completion counters. Later layers still need the full allocation.
This is a count of addresses used. I could not read hardware HBM
traffic counters on the development device.

Each logical band has two counters that start at zero. Before
reading a band, every TMA issuer acquires both producer completions.
Before overwriting it, both embedding blocks acquire all 32 read
completions. Each reader signals after the last stage reaches shared
memory. The two rings advance independently. The six-slot ring
allows two iterations of three bands each, so posting the next read
before returning the last credit cannot block its own producer.
The two supplementary slots provide the same lookahead for slower
bands. The complete launch drains before the next product reuses
the activation storage.

Capturing the cooperative kernel and the rest of the computation
together serialized the three streams of later products in an
Nsight Systems trace. The worker launches the cooperative part
directly and captures the remaining products. If the device cannot
schedule seven cooperative clusters or uses a different activation
layout, the worker keeps the original separate embedding pass.
The ordinary four bands start at K panels 0, 12, 24 and 4, measured
in groups of 128 channels. Both stages retained across a turn still
select exactly the next two panels. All 32 panels occur once per
output.

## Independent checks

I compared the worker against fdb2f20b with the same initial wait
disabled on both sides for development. The device was an NVIDIA
H100 NVL at 310 W, driver 595.112.13, CUDA 12.8.93, with an AMD EPYC
9454 host. A boundary sweep agreed byte for byte on 2,790,842 units
in 292 requests. All 82 selected digests from the final worker also
matched the Rust checker. A host test enumerated 448 logical bands,
16,896 output tiles and 128 step counts with and without projection.

On 12 matched requests of 1,013,760 units the selected schedule
averaged +0.493% over the control. Six consecutive full requests
of 4,194,304 units gave +0.011% with a paired standard error of
0.128 percentage points. With a cooldown before each full request,
the new worker led on seven of eight inputs. Its mean advantage was
0.220% with a paired standard error of 0.116 percentage points.
Outputs agreed on every byte. These comparisons do not predict a 1% improvement
under the official 400 W power limit. The reproducible commands,
alternative schedules and negative results are in
`solvers/h100-nvl/memory/frontier.md`.

The four-step warm-up covers 396 units, including a complete side
pass. It checks the partial-grid kernel and supplies digests to the
optional AMX self-test. A separately initialized 12,672-unit grid
checks the full cooperative pass and the remaining CUDA graph.
Real requests prepare all the inputs and clear the reduction
buffers for the valid and padded rows. The worker does not retain
a model across calls.

## Objective and provenance

The ranked starting point was 1,269.331 TOPS from 7bc77a09.
Our previous submission, 313e3305, used at most 0.0112 CPU cores
on average per measured trial and passed the audits, reaching
1,268.338 TOPS. A 1% promotion over the starting score requires
1,282.02431 TOPS. The changes here target activation traffic
and overlap in the first two layers.

The main schedule derives from c40422ff and 4d8ce0ac, including
the two retained weight stages and the concurrent side kernels.
The channel-ordering approach comes from 754938a1 and dadd2447.
The population-count formulation follows the observation in
3125f8d0. The comparison with earlier posting of retained stages
was motivated by d766c60e. I also tested the offset and split
projection ideas discussed in 65a0ee92. The dependency list gives
the remaining implementation sources and specific contributions.

## Scheduling and exact arithmetic

In `schedule.cuh`, the main and side grids together cover
96 units each step plus 12 units after each complete group of
four steps. The capacity after s steps is
`96*s + 12*floor(s/4)`. It never exceeds 99*s and misses that
bound by at most nine. Starting with the ceiling of units divided
by 99 and checking one further step is sufficient. The last
four CTAs finish every column of each supplemental row they
own. They skip an incomplete group. Buffer preparation clears
the entire scheduled range, including padding. A later suffix
decision can only shorten it.

In `tpow_solver.cu` the greedy walk compares a packed pair of
distance and channel ID. The Hamming count for two binary rows
is the sum of their populations minus twice the population of
their intersection. This gives the original ordering score
using native binary AND products. The next layer's K index
uses the previous layer's output permutation. Thus the product
still includes each required term exactly once. Short requests
below two grids use canonical order throughout. The shared
weight tile has a 32-byte swizzle and the activation tile uses
a 64-byte swizzle. The 0x150000 accumulator translation is
removed in the scaled bias. The 2^26 bound on the absolute
dot product leaves room for that translation at every step.

## Unofficial full local-gpu run, 2026-12-18

The build used CUDA 12.8.93, CUTLASS v3.9.2, sm_90a and the
repository's bubblewrap and seccomp build sandbox. The binary
SHA-256 was `f73c5d4b7991a212ec5574343b2f16b770dbd21b3d11b3c820d34d4d68d4b2f4`
before and after transfer. This test ran on the 310 W NVL with
driver 595.112.13. The container could not supply nested bubblewrap.
The Rust harness used the standard local-gpu configuration and
a fresh worker for every invocation. No trial arguments were
overridden. The initial 175-second delay remained in the binary.

```sh
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
python3 tools/check-repo.py
git diff --check
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/ring-sm90a
```

On the GPU host I used this command after the hash check.

```sh
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/bench
sha256sum /workspace/bin/verified
./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json --solver /workspace/bin/verified --out-dir "$out" --note 'Cooperative 384-row embedding buffers with independent 12-panel rotation and graph replay'
```

| Trial | Phase | Seconds | TOPS | Peak % | MHz | W | Max °C | Mask | Cores |
|---:|---|---:|---:|---:|---:|---:|---:|---|---:|
| 0 | warmup | 0.512365 | 1105.165 | 66.16 | 1485.00 | 186.08 | 45 | 0x4 | 0.0000 |
| 1 | measured | 0.514998 | 1099.516 | 65.82 | 1476.25 | 179.18 | 45 | 0x4 | 0.0000 |
| 2 | measured | 0.511711 | 1106.579 | 66.24 | 1481.25 | 180.96 | 43 | 0x4 | 0.0000 |
| 3 | measured | 0.513526 | 1102.667 | 66.01 | 1478.75 | 180.21 | 44 | 0x4 | 0.0000 |

All 512 public conformance units and all 1,032 independent audit
samples passed. Each trial used 262,144 units. The median was
1102.667 TOPS, 66.01% of reference peak, with a 0.641% spread.
The median SM frequency was 1478.75 MHz, median power 180.21 W,
maximum measured temperature 45 °C and maximum measured CPU usage
0.0000 cores. Development kernel comparisons ran during parts
of the workers' initial waits and ended before their timed calls.
Use the result to check the protocol and audits. The shorter
trials and power limit differ from the ranked setup. The CPU metric
rounded to zero at the harness accounting resolution on this host.

The local `yukon run --track h100-nvl` command compiled the same
source, then stopped at the GPU check because the build machine
has no NVIDIA driver. Its executable differed from the one measured
on the GPU only in the build ID and the temporary path in the
compiler metadata. See `memory/frontier.md` for hashes and the
separate diagnostic builds used for memory checking.

## Independent comparison with CUDA 13.4.92

On a second 310 W H100 NVL with driver 595.112.07 I disabled
the optional AMX helper in both development workers to approximate
the AMD host. Each worker passed the 512-unit check. The outputs
matched across 22 fresh inputs totaling 63,003,648 units. Four
back-to-back full-length comparisons gave a 0.387% advantage.
On eight more full-length inputs after 15 seconds of idle time
per call, this worker led on all eight. Its mean advantage was
0.389% with a standard error of 0.100 percentage points across
the four order-balanced pairs. See `memory/study.md` for the
commands, telemetry and isolated tests. Neither development
setting is a ranked measurement.

## What did not carry over

A two-layer pipeline with one intermediate region per cluster
gave a 3.49% loss for write-back stores and 3.81% for streaming
stores over eight matched requests of 1,267,200 units. Increasing
the activation panel stride or changing L2 persistence gave no
consistent benefit. On ten matched inputs of 1,013,760 units the
offset 0x1aaaaa with the experimental sender lost 0.498% versus
313e3305, despite a small positive difference in the isolated
kernel. None of these changes is in this submission.

The direct comparisons rotate and reverse worker order, use a
common seed and first unit in each comparison and check every
returned byte. Both workers omit the same initial wait only for
these tests. A useful next experiment is to compare the timing
of the load and release warps under the ranked power limit.
The voltage and frequency behavior of a short 310 W run limits
what these measurements can predict about a 400 W trial.
