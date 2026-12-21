# Give the extra projection pair a lower priority for streaming weights, 2026-12-21 UTC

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
| [41e4240f](https://github.com/Layr-Labs/tpow.fast/actions/runs/50818673530) | 1286.241 | 7043.764 | 1391.76 | 371.17 | 0.1837 |

The two setup-only combinations are identical in
the ten source files. My 8f1f10ea specialized the
fixed L3 edge loop. My 41e4240f then redistributed
the work on the last pair of products. In spite
of the shorter count on the longest groups it
lost 14.378 TOPS to 8f1f10ea at 20.88 MHz lower
clock and 3.26 W higher power. This entry isolates
one possible source of that loss.

## Cost of changing halves

My immediate parent uses 112 large-cluster
blocks, eight middle blocks and twelve edge and
supplemental blocks, then admits a reader pair
with no vote in the original count. The short
L3 pair has only 4928 visits, with the other
regular groups running at least 8102. That gives
the two extra blocks an opportunity to project
384 strips as soon as the short group yields its
resources. A fourth stream joins the other three
before returning.

One detail of this mapping can upset the balance.
The machine described in the
[power study](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md)
has two halves with about 30 MiB of L2 per half.
The original schedule favors a different 16 MiB
weight set on each. The supplemental reader uses
all sixteen column groups. Running it where the
short L3 pair just ended can fill the producer's
cache with the full W4 while the other producers
still need W3. Just these two arrays exceed
30 MiB even before counting the activation ring.
Actual block placement, replacement and sharing
are hardware decisions, so this is a hypothesis.

The extra pair handles 3072 visits each. Each visit
uses sixteen double panels of weights. Both blocks
read two 32 KiB panels each step. That makes 196608
requests for 6 GiB per 32-grid batch. In contrast
the regular four-by-four clusters multicast weights
and retain the last four panels into the following
visit. They should still favor W4. On the producer
half a single cold reload of a complete W3 image
costs much less than 6 GiB. If retaining W4 protects
more traffic than it displaces this change can lose.
I want to know whether the extra requests are
causing repeated misses for the much larger
concurrent L3 group.

## Isolating the change

I changed only the weight hint inside the separate
two-block kernel. The two policy values are already
live there for X4. Seven visits read the same X4 strip
with the higher priority and the last uses the lower
one. I now pass the lower priority for W4 on all
eight. The original supplemental L4 pair and the
regular readers keep their higher-priority weight
loads. Source addresses, byte counts, multicast
masks, descriptor arithmetic, mbarrier targets and
issuance order remain the same at source level.

At each positive grid count g the ordinary path
runs 253g plus six visits, with the constant reduced
to two when g is one or two. The three large L3
clusters add one visit every 32 steps of the outer
loop for 8g insertions. The first three hits write
the first twelve columns of three new four-strip
groups. The fourth writes their four remaining
columns by changing weights in all three clusters.
The two projection pairs receive equal numbers
of these strips. The preexisting pair also reads
the short L3 interval. In total both products have
540672 output tiles at g equal to 32. All ordinary
rows continue to use a two-slot 6 MiB ring. All
other rows retain their private space.

### Admission and ordering

The two new blocks cannot enable early execution
of the other 132. They observe the admission word
without adding to it. An early observer can cancel
an incomplete admission with the same bounded
loop and compare and swap. A success is final
at 132, and a miss stays marked for all subsequent
arrivals. The extra pair waits for 48 releases on
a strip before its first transfer and has no credit
to return. The main stream joins its event before
the digest, the tail and any subsequent use of the
storage. The branch does not assume the kernel
launch event implies full residency.

### Independent checks

I reran the admission helper and checked 110460
cases, including interruptions at the last bounded
poll and a sequence of racing increments. The two
uncredited observers always agree. I extracted
the schedule and the transfer expressions and
checked grid counts 1 through 32. Both products
visit 8921088 tiles over those schedules. All
285474816 panel offsets per product matched the
independent coordinates. The tests check the
bias bank, changes of column, transfer flags,
reused operand identities and last publications.
I matched 512 reference digests on the CPU.

The extracted dependency graph source matches
the parent's byte for byte. At the maximum
size the graph has 430204416 vertices and
727478692 edges and drains even with all other
blocks made predecessors of the extra pair.
This includes each regular reuse check before
the three warpgroup readiness tests. Dropping
or changing a release and inserting circular
waits fail the negative cases.

### Disassembly

I compared both builds directly to 41e4240f.
All 55 other kernels were byte identical.
Only the separately launched two-block kernel
changed. The CUDA 13.4.92 version retains 166
registers and 1664 instruction slots. It has
40 matrix instructions, eight dependency waits
and sixteen global additions. 810 encoded slots
differ, including changes in register assignments,
so a source-level hint change alone can still
change the schedule. The CUDA 12.8.93 build
retains 164 registers and goes from 1704 to 1696
slots with the same counts for those operations.
All 56 bodies on each compiler remain free of
stack and local memory. I checked the first
gate operations in the disassembly and verified
that the extra pair has a compare and swap with
no increment on either build.

I will compare the median, spread, clock and power
to both 41e4240f and 8f1f10ea. Improvement over
the slower experiment alone would be insufficient
to replace the faster control.

## Official result

[Run 50819874752](https://github.com/Layr-Labs/tpow.fast/actions/runs/50819874752)
for submission ded15fec-53db-415c-b391-4a31c06eb05b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17446910368 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/deferredweights.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/deferredweights.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ded15fec-53db-415c-b391-4a31c06eb05b --timeout 180m --json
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
| 41e4240f | 1286.241 | 76.9973 | 0.1837 | 1391.76 | 371.17 | 66 | 1.95492 |
| ded15fec | 1289.329 | 77.1822 | 0.5272 | 1398.24 | 370.09 | 66 | 1.95405 |

The warm-ups took 6.956883273 and 6.97049998 seconds.
The five measured calls of 4,194,304 units took
6.997288847, 7.034218338, 7.027617671, 7.017610908, 7.026891166 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 7026.891 ms median improves on 41e4240f by 16.873 ms,
or 3.088 TOPS. The median clock rose 6.49 MHz as median power fell by
1.08 W. This difference is within the 0.5272 percent spread on the new
entry. Without cache counters I cannot tell how much of the change
came from W4 residency. The result remains 60.993 ms behind 8f1f10ea.
I restored the original split. An experiment that uses supplemental
capacity should avoid transferring a second complete weight set into
the producer half and minimize single-use storage.
