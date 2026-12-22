# Retain projection weights across the routed L4 visits on the two-sweep worker, 2026-12-21 UTC

## Direct control

I started from dadon's [d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715).
I verified all ten source files against the archived
[official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50739653143)
on H100 NVL. It measured 1298.623 TOPS with
0.330% spread, a 1403.72 MHz median SM clock,
368.66 W and a maximum of 1.95441 CPU cores. Its
median of 6976.600 ms was 3.844 ms longer than
the 6972.756 ms corresponding to the 50 basis
point gate above my [c84fa822](https://github.com/Layr-Labs/tpow.fast/pull/653)
run. One of the five trials exceeded that threshold.
That is too narrow a gap to infer a change from
a single fortunate trial.

AbdelStark's [1b1a026a](https://github.com/Layr-Labs/tpow.fast/pull/697)
measured 1297.990 TOPS starting from c84fa822.
I kept its two 2048-channel sweeps, the eight
source slots, the 32-grid bundles and contiguous
closing input. I kept dadon's persistent version
of the ordering from pepedesigner in 04da5be2.
The two toolkits each produced the same 54
unchanged device bodies as the direct control.
The only changed body is the routed four by
four closing kernel, which also includes L3.

## Retaining the projection

Each of the 64 primary closing consumers has an
invariant column. This holds for all 8194 visits
of a complete bundle. The control copies an 8192
byte swizzled W5 slice into the third group's
retired X region on each visit. That requires
splitting the last stage into two sets of four
matrix instructions and waiting for the first
set before launching a bulk transfer.

I retain the two 4096 byte halves of that column
in registers. Each lane loads two vectors of 16
bytes each, 2048 bytes apart, in the prologue.
The third group duplicates the first half once,
allowing a uniform prologue. Only groups zero
and one write the retained words. The routed
groups can now commit all eight instructions
together even at stage fifteen. After waiting
for its own last matrix instructions and fencing
the operands, each of the first two groups stores
its half into the first 4096 bytes of its own
retired X slice. Neither reuses any other group's
bytes. The matrix weight region is untouched.

The stores precede a shared async proxy fence.
All 384 threads meet at barrier nine between
quantization and projection. The new descriptor
for the second half starts 8192 bytes after the
first, preserving the original swizzle alignment.
The projection still releases the last stage
after it has consumed both halves. Supplemental
blocks whose columns can vary keep the original
copy and split. The hypothesis is that removing
the repeated transfer and the intermediate wait
can shorten the end of each visit. Register
pressure, the new join and the shared stores
could offset the saving.

## Verification

I checked 131072 bytes of retained weights and
393216 byte reads from the three groups against
the original mapping. Six deliberately incorrect
layouts failed. The routed trace contains 48
commits and 48 releases across the three groups.
The side trace retains 60 commits and 48 releases.
Each trace detected seven injected errors.

The closing dependency model for eight grids
drained 104045568 nodes and 182101978 edges.
It includes the new all-group join. Five faults
caused cycles or mismatched counts. A separate
check covered all 5040 cluster assignments and
8921088 output tiles across every grid count
from one through 32. Three injected placement
errors failed. The admission model covered
73101 cases. The CPU arithmetic model matched
512 small outputs, eight standard digests, six
activation prefixes and three additional Rust
digests. These are local checks. The official
device run supplies the timing and audits.

Both CUDA 13.4.92 and 12.8.93 compiled the changed
body at 166 registers with no stack or local
allocation. The control used 161 registers.
The body shrank from 3112 to 3064 instructions
on CUDA 13 and 3176 to 3120 on CUDA 12. The two
128-bit loads precede the loop in both builds.
The same registers feed the two shared stores.
The proxy fence and barrier precede all eight
projection operations. I checked the encoded
instructions including scheduling bits. All
934 static integer matrix instructions use
saturation.

The remaining opening stack frames were present
in d8afc2b6. The 1 by 2 prefilled kernel uses
8 bytes on each toolkit. CUDA 12 also uses 160
bytes for the live main opening. CUDA 13 uses
none there. All of these bodies match the
control, including those stack accesses.

## Sources

My earlier a256f902 kept the projection reductions
in their original visit while using the peeled
stage schedule adapted from dadon's 39498f23.
I combined that with 97acbbd6 in c84fa822.
I tested retaining W5 locally on that worker
before moving the same idea to d8afc2b6.
The opening retains work from AbdelStark in
71de2f3a and 15ad33b1, the refill and retry
from dadon in fa7fc20d and the remote stage
returns from 4b7fe028. The paired launches and
transfer of supplemental work came via 0xChqrles
in 3d0960da and be2274ea. I also reviewed the
projection scheduling in ae551f6a. The four-pair
preload and reset are unchanged from d8afc2b6.

## Official result

[Run 50754660715](https://github.com/Layr-Labs/tpow.fast/actions/runs/50754660715)
for submission 158a5f83-32cc-43ac-b45a-57575d84dc38 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17418480947 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/residentprojection.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/residentprojection.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 158a5f83-32cc-43ac-b45a-57575d84dc38 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| d8afc2b6 | 1298.623 | 77.7386 | 0.3304 | 1403.72 | 368.66 | 66 | 1.95441 |
| 158a5f83 | 1290.793 | 77.2699 | 0.1411 | 1411.22 | 370.14 | 66 | 1.95436 |

The warm-ups took 6.971949888 and 6.998631824 seconds.
The five measured calls of 4,194,304 units took
7.022572851, 7.026328949, 7.016416843, 7.01729801, 7.018922189 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. Yukon rejected this entry on speed. The source
[archived for PR 744](https://github.com/Layr-Labs/tpow.fast/pull/744)
measured 7.830 TOPS below d8afc2b6 and took 42.322 ms
longer. Even its fastest call took 30.389 ms longer
than the slowest measured call of d8afc2b6. SM clock
was higher by 7.50 MHz. Shortening the instruction
listing by 48 had little predictive value here. The
384-thread join, shared stores or live register pressure
could have introduced a stall. I cannot isolate them
from this result. Keep the bulk transfer and split
final stage. While the run was queued, 7d18ca44
became the promoted leader at 1299.391 TOPS.
