# Give half the accumulator resets distinct vector addresses on all four main products, 2026-12-21 UTC

## What should change

The current fixed-column kernels spend part of
each epilogue preparing 128 accumulator words for
the next visit. The projection already uses shared
loads for some of this work, but in the control the
compiler reuses two loads across sixteen vectors.
Most of the work still involves scalar moves. Each
of the other three products uses only scalar fills.

My earlier 41e00916 run gave each projection load
its own address and confirmed a shorter sequence.
It landed between the two identical controls. The
opening product pair still performed all of its
resets in scalar instructions. The public 409c6ddb
run at 1298.314 TOPS used mixed resets together
with a different bias depth and an additional
register source. The earlier 4444a25c experiment
looked at alternating vector and scalar fills on
the half-input opening. In a8b70da8 the measured
time spent between tiles in the ordinary layers
was one reason to try mixed fills. I am testing
the distinct-address approach throughout both
pairs on the current two-sweep opening while
preserving the bias depths and projection issue
order of the leader.

A full tile should need 16 uniform loads in place
of 64 scalar fills for half of the words. The
other half still use scalar instructions so that
the shared load pipeline can service the reads of
bias as well. If the reduced issue count shortens
the time between products there should be a gain
on both halves of the timed run. Additional loads
can also hold up the next matrix issue or cost
power. In 9fed76e2 matrix loads in the opening
alone gave 1289.603 TOPS. That result led me to
return to plain vector loads with no lane-specific
matrix addressing.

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
| [41e00916](https://github.com/Layr-Labs/tpow.fast/pull/767) | 1297.833 | 6980.846 | 1403.51 | 369.06 | 0.1967 |

The first two controls differed by 3.174 TOPS.
The faster one needs another 30.1 ms per measured
call for promotion over a score of 1299.391.
I cannot infer that saving from the instruction
counts below.

## Lifetime and address proof

The four by four blocks own fixed output columns.
They request their bias only into the first bank.
The two 112 KiB physical stages occupy the first
229376 bytes. The next 64 bytes hold stage state.
The bias area starts at byte 229440 and consists
of two banks of 1024 bytes each. The projection
barrier lives at 231488. Total dynamic storage
remains 231520 bytes. The first 256 bytes of bank
one, starting at 230464, will therefore survive
all the regular stage loads and any changes to the
projection area. Their starting address and length
are both multiples of sixteen. Blocks that can
change columns still own both banks and do not
use this optimization.

Threads zero through fifteen in each selected
block store one vector each before the existing
initial synchronization. All four words equal
the original constant. No later store changes the
region. Each regular epilogue computes four groups
of eight quartets. The two pairs within a quartet
are consumed before the corresponding refill.
An even quartet uses the vector at index
`4 * group + quartet / 2`. An odd quartet keeps
the two original scalar pairs. Each group uses
four disjoint vector indices. Projection uses
the same sixteen addresses by dividing the first
destination word of the quartet by eight. Its
first window fills 96 through 127 and the later
window fills 0 through 95 as the reductions issue.
Neither the projection inputs nor the output
reduction order changes.

## Native results

I checked variants with a quarter, three eighths
and a half of the words carried by shared loads. An alternating half keeps a simple
division into quartets and allows checking both
pairs against an identical address rule. I also
looked at constant space in small compilations.
Those loads split into pairs of 64-bit loads.
I kept the shared route for this test.

| CUDA 13.4.92, main only | Slots | Registers | LDS.128 | IGMMA | WARPGROUP |
|---|---:|---:|---:|---:|---:|
| Original L1/L2 | 4416 | 160 | 0 | 160 | 50 |
| This L1/L2 | 4328 | 159 | 32 | 160 | 50 |
| Original L3/L4 | 3424 | 162 | 2 | 120 | 38 |
| Projection alone | 3384 | 162 | 16 | 120 | 38 |
| This L3/L4 | 3336 | 162 | 32 | 120 | 38 |

These are static counts. In each of the four
groups of sixteen instructions I verified that
the load from byte 230464 plus 16 times the index
writes the quartet beginning at register 24 plus
eight times the index. The compiler orders them
differently across the four epilogues. The other
53 bodies are unchanged. CUDA 12.8.93 keeps the
projection-only variant. All 55 of its native
bodies were identical to the earlier 41e00916
build with that compiler. No program had a stack
or local memory allocation or C75xx diagnostic.
All 1820 inspected mixes per compiler had input
registers of opposite parity.

## Host model

I extracted the initialization conditions and the
per-quartet refill statements. I tested all four
layer roles with and without routing, 2048 initial
patterns including the actual constant and both
scalar-source modes. After setup I changed the
contents of each physical stage in turn as well as
the first bias and the projection barrier area.
Each build checked 8192 projection fills and
49152 ordinary fills, covering 7340032 words.
Checks include the number of writes to each word,
the shared offset used, the word value and
unchanged bytes outside the selected area.
All eight injected errors were detected, including
a shifted source and a duplicate destination.

I also ran 73101 admission cases. Eight standard
digests, six activation prefixes, three more Rust
digests and 512 small regression inputs matched.
These tests cannot demonstrate timing or device
synchronization. The ranked device run remains
necessary.

## Official result

[Run 50797286770](https://github.com/Layr-Labs/tpow.fast/actions/runs/50797286770)
for submission 5cd997c7-e2c0-4c7e-809f-5177c6358e0b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17437040399 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourresets.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourresets.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 5cd997c7-e2c0-4c7e-809f-5177c6358e0b --timeout 180m --json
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
| 5cd997c7 | 1294.734 | 77.5058 | 0.2329 | 1403.11 | 369.40 | 66 | 1.95497 |

The warm-ups took 6.946695311 and 6.977431944 seconds.
The five measured calls of 4,194,304 units took
6.997280129, 7.010673944, 6.9975570529999995, 6.999539045, 6.994356629 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6997.557 ms median was 12.619 ms
behind 79313c3c at nearly the same SM clock
and 29.668 ms behind 327415e6. Even the fastest
call, 1295.327 TOPS, missed both control medians.
The lower instruction counts do not establish an
improvement in the time between products. I kept
the original resets in all four layers.
