# Share the last 512 L4 strips between two projection pairs

## Hypothesis

Each L4 tile includes projection and reduction work
after the hidden matrix product. If the projection
side usually finishes last, it may help to give the
regular writers more tiles and the regular readers
fewer. Losses are possible if the two costs are
already close, the extra pair starts too late, or
the wider working set costs more than the saved
time. This is a new test of work distribution.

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |

I started from 693ba1e5. I also reviewed the earlier
runs [1411d36d](unequalvisitsresult.md) at 1247.455,
[8298cdae](moreprojectionresult.md) at 1267.890,
[41e4240f](delayedgroupsresult.md) at 1286.241,
[ded15fec](deferredweightsresult.md) at 1289.329 and
[9eaec7c0](splitstripsresult.md) at 1290.132 TOPS.
Those results caution against lengthening L3 too
much, moving weight columns on regular workers or
adding another stream. The new design keeps the
column assignments, uses the original three streams
and limits the change to 64 visits either way for
the regular workers at 32 grids.

## Work and lifetime

For g grids the regular readers receive 254g + 2
groups of four strips. The regular writers take an
additional 4g such groups, one every 64 iterations
during the first 256g visits. Each group uses its
own page outside the regular ring. All 64 regular
writers keep their respective weight columns. The
remaining 24g − 8 strips go through two alternating
slots, eight steps per strip, as before.

| Role at 32 grids | Blocks | Visits per block |
|---|---:|---:|
| Regular L3 | 64 | 8258 |
| Paired L3 | 2 | 6080 |
| Regular L4 | 64 | 8130 |
| Paired L4 | 2 | 6080 + 2048 |
| Additional L4 | 2 | 2048 |

Each layer still handles 540672 tiles. The two
projection pairs divide the 512 diverted strips
by column, four visits per pair per strip. The
first takes columns 0 through 7 and the second
takes 8 through 15. Each uses the corresponding
projection weights and writes the original
output rows. No publisher waits for either
pair to return a diverted strip.

Three full pages rotate on the ordinary path.
The last copy receipt at step 14 precedes
each reader's release, and the next writer
waits for all sixteen returns before signalling
its final stage. Per-strip publication counts
are 48, or six for the alternating slots. The
two pairs can consume the diverted strips in
either order. The peak allocation for the
exchange rises from 9 to 396 MiB. Both streams
join the main stream before reuse.

The last two blocks on the side stream observe
the 132 original admissions without adding votes.
If an early launch prevents admission, the
bounded cancellation and existing replay still
apply. The two additional blocks have no entry in
the six-role table. They select their function
before indexing that table.

## Checks

I compiled the role dispatch for both toolkit
branches on the CPU. I checked all 720 side
permutations and all 5040 main permutations
independently, including both success and
cancellation. Each version handled 614880 cases
per outcome. The admission model covered 110592
cases. The paired return check covered 202752
thread cases and detected five injected faults.

With bounds and undefined behavior checks, the
layout replay across all 32 grid counts covered
8921088 tiles per layer and 285474816 panel
positions per layer. It checked the different
reader and writer orders, addresses, retained
panels, both bias banks and projection columns.
It detected twelve injected errors.

The closing dependency model forces the second
projection pair to start after every original
block has finished. The graphs for 1, 8 and 32
grids drained with the expected publication and
return counts on both issuer routes. At 32 grids
the graph has 424991233 nodes and 727192422
edges and checks 1564932 ordered uses. All
twelve one-grid faults caused a count failure
or a cycle. These CPU models cannot establish
actual scheduling or cache costs on H100.

I discarded versions that combined production
and projection inside the same block because
the compiler reserved stack space. The submitted
version keeps the two functions on distinct
blocks. The three changed kernel bodies have no
local or stack bytes on either compiler. The
other 54 match PR 915 byte for byte.

| Compiler | Registers for 4×4, 4×2, 1×2 | Instruction slots in the same order |
|---|---|---|
| CUDA 13.4.92 | 165, 154, 163 | 3328, 2240, 5040 |
| CUDA 12.8.93 | 168, 160, 168 | 3200, 1680, 3648 |

Both CPU reference runs matched 512 digests,
eight standard inputs, six intermediate prefixes
and three additional Rust digests.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
