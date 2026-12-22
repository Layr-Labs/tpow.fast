# Give the last L3 arrival a separate dependency on twelve shared bands, 2026-12-21 UTC

## Question

How much of the benefit of a smaller L3 output
survives on a worker with normal caching of the
regular intermediate and the original setup
for all four epilogues? I started with
[8f1f10ea](regularproducerresult.md). I changed
the L3-to-L4 buffer and the points at which
its readers and writers grant permission to
reuse it. The allocation remains six MiB. The
regular closing access set shrinks to 3.75 MiB.
This can reduce dirty evictions where two weight
matrices and several activation streams compete.
It cannot reduce the useful intermediate traffic.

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

I checked all ten top-level files for
[PR 834](https://github.com/Layr-Labs/tpow.fast/pull/834)
against its archived manifest. I took its
twelve-band geometry, cumulative epochs and
late arrival. The earlier [eight-band test](commonbandsresult.md)
had 4.5 MiB of regular output, returned credit
at step seven and checked it on the next visit
at step thirteen. It measured 1298.614 TOPS.

In [f162c91b](sharedpairsresult.md) I tested the
regular pair loop with the 38-grid worker and
the other changes from PR 834. That version
measured 1296.015 TOPS. The separate
[38-grid test](widerbundleresult.md) measured
1297.022 TOPS. Here the opening, bias timing,
transfer masks, epilogues and host all come from
the 32-grid 8f1f10ea. I keep both the producer's
normal caching hint and the regular main reader's
plain copies. The supplemental
groups still use the original timing.

The two identical controls differ by 3.174 TOPS.
The strongest prior median in the table would
have to fall by about 28.1 ms to clear 50 basis
points above 1299.391 TOPS. If the closing
pair alone improves that would take about 0.81
percent there. An extra wait can consume all the
benefit even when the working set is smaller.

The timing of the handoff matters. While screening
this change I reviewed the public sources of
[PR 870](https://github.com/Layr-Labs/tpow.fast/pull/870),
[PR 850](https://github.com/Layr-Labs/tpow.fast/pull/850)
and [PR 864](https://github.com/Layr-Labs/tpow.fast/pull/864).
PR 870 used the same footprint and scored
1231.542 TOPS at 1485.18 MHz and 355.26 W.
Its reader returns in step eleven. Both
regular waits are in step thirteen. PRs 850
and 864 scored 1298.799 and 1299.881 TOPS
with the return in step ten and the regular
waits in step fourteen, as here. Other differences
prevent attributing the gap to one instruction.

## Where the visits intersect

One 48 KiB panel contains 384 rows of 128 bytes.
Each of the two row pairs gets a strip of forty
panels. Within that strip the even visit writes
panels zero through 31 and the odd visit writes
eight through 39. The panel address includes
the strip number times forty and eight times
the low bit of the visit. The tile row within
the strip is just the low bit of the group.
The intersection in either direction is
physical panels eight through 31.

L4 reads two panels in each step. On an even
turn it reads bands 15 down through zero. On
an odd turn it reads 1, 0, 3, 2 and so on through
15, 14. The first twelve steps therefore cover
exactly that intersection in either order. The
other four steps address the end of the strip
that the following visit cannot touch. The
supplemental region stays after the original
six MiB reservation and uses the old protocol.

## Ordering the last arrival

Each row group owns one counter aligned at a
128-byte spacing. All four start at zero. Visit
i starts at 64 times i. Sixteen blocks each
publish from three warpgroups with GPU-scope
release semantics. Regular L3 publishes the
previous visit after the first commit in step
zero, or at the drain. The reader waits for the
count to reach at least 48 above the starting
value, acquires the writes, fences the async
proxy and starts the next set of transfers.
A reader may already see another reader's
return. This is why equality is insufficient.

The elected L4 thread waits for step eleven's
transfer in step ten. Its single return after
this wait says the entire common part is in
shared memory. The read itself is protected by
the ordinary local and cluster state. The sixteen
returns bring the count to the next multiple
of 64. A writer can neither overwrite a common
panel nor make a new contribution until all
readers have returned. The highest regular
epoch at 32 grids is 64 times 8194, or 524416.

Step fifteen of regular L3 declares its expected
byte count when the shared slot becomes free.
It leaves one arrival pending. In step fourteen,
after checking the prior return count, the
issuer supplies the arrival with CTA release
semantics. The first visit supplies it
unconditionally. The last multiply of every
group depends on completion of both conditions.
This allows data movement to run ahead while
keeping all stores behind the wait.

The elected thread in regular L4 still waits for
the last transfer at step fourteen, before polling
for the next visit. That final transfer addresses
private panels. Keeping its wait matters because
this same lane skips the regular readiness test
in step fifteen to request the next visit. Other
threads wait in step fifteen. This applies to
both regular and supplemental L4. The supplemental
reader polls at step thirteen on the last visit
of each group of eight with a successor. An early draft
skipped one of these checks on the regular path.
I rejected it before any device run, restored
the check and made the source extraction require
both paths.

## Verification

I compared both physical layouts to the linear
384-row formula and checked the exact overlap
against the transfer order. For all grid counts
from one through 32 the model exercised 540928
row visits, 25964544 publications and 8654848
returns. It delayed 4598064 private read sets
until after the following stores. All 830865408
word-group comparisons passed. Eight separate
faults including an early return, a wrong page
and a missing publication failed the checks.

A second extraction covered all 720 assignments
of the six pairs. I checked 21569536 L3 steps
and 367680 descriptor pairs, including the
direct and incremental forms for the main
groups. Ten injected errors were detected.

I modeled the live opening and closing graphs
at one, eight and 32 grids. The largest closing
graph had 415472640 events and 727808346 edges.
For 526380 reuse checks I verified a path to the
last readiness test for each warpgroup. There
was no cycle or missing credit. Fifteen injected
graph faults produced a cycle or count mismatch.
This tests dependencies under the modeled order.
Actual scheduling remains a device question.

## Device code

In the earlier draft with CUDA 12.8.93,
carrying both descriptors
in the main L3 loop used a 32-byte frame, with
thirteen local stores and fourteen local loads.
I restored the direct descriptor calculation
there on the older compiler. The L4 descriptors
stay incremental. The CUDA 13.4.92 main body
retains 112 saturated hidden products and eight
saturated projection instructions. Its register
count grows from 162 to 166 while the encoded
length grows from 3424 to 3440 slots.
The regular side kernel grows from 5032 to
5048 slots with 160 registers. The intermediate
group keeps 154 registers and 2200 slots.

Both finished builds had zero local and stack
bytes. On each toolchain 52 of 55 bodies were
identical to 8f1f10ea, with only the three
closing bodies changed. I counted 1948 mixes
with distinct operand parity on CUDA 13 and
1820 on CUDA 12. The separate admission model
passed 73101 cases. Eight standard digests,
six activation prefixes, three more Rust
digests and 512 small regression inputs matched.

## Official result

[Run 50833715009](https://github.com/Layr-Labs/tpow.fast/actions/runs/50833715009)
for submission 6d1f9bf4-ed60-457c-947d-b9a3ecc8bd05 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17450469761 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twelvebands.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twelvebands.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 6d1f9bf4-ed60-457c-947d-b9a3ecc8bd05 --timeout 180m --json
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
| c1e12310 | 1298.614 | 77.7381 | 0.2579 | 1407.57 | 368.62 | 66 | 1.95568 |
| d39d7db9 | 1300.214 | 77.8338 | 0.5138 | 1411.01 | 367.86 | 66 | 1.90854 |
| f162c91b | 1296.015 | 77.5825 | 0.4640 | 1397.84 | 368.92 | 66 | 1.90827 |
| 6d1f9bf4 | 1298.386 | 77.7244 | 0.1832 | 1404.73 | 368.32 | 66 | 1.95532 |

The warm-ups took 6.930962378 and 6.958060342 seconds.
The five measured calls of 4,194,304 units took
6.974425893, 6.987217726, 6.975829467, 6.9778769480000005, 6.978699122 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6977.877 ms median is 11.979 ms
slower than 8f1f10ea. This trial also trails
the smaller change to eight shared bands by
0.228 TOPS. That difference is below the
observed variation. The best of the five
measured trials reached 1299.028 TOPS, still
below the published score. The footprint is
smaller, but these timings do not establish
a speed advantage. I restored the original
two slots and per-visit counts.
