# Four-page sweeps in the first three hidden products, 2026-12-20 UTC

The [longer grid study](longordinary.md) changes the scheduling
of the 1261.065 TOPS worker f135229d. Process up to four pages
of 12672 units each per ordinary launch while keeping one page
per projection. Sweep three layers over the grouped activation
ring, then address each page separately in projection. The
hypothesis was that fewer grid launches, drains and initial
requests would shorten a full batch.

The two- and four-page variants passed scheduling checks. The
four-page arithmetic tests included 207618048 output addresses
and 544874496 transfer requests. I checked the compiled host
calls, deferred returns, stream order, descriptors, selector,
projection bytes and public vectors. The final header fix
made the new size assertion independent of include order.
Both compiler versions reproduced all 34 device bodies of
the four-page prototype, and 30 of those matched f135229d.
All 210 files and the score were checked against the archive.

## Official result

[Run 50604714582](https://github.com/Layr-Labs/tpow.fast/actions/runs/50604714582)
for submission a1f95210-c46c-4856-8a0e-8f228e889ca1 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17357690286 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourpages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourpages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a1f95210-c46c-4856-8a0e-8f228e889ca1 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| a1f95210 | 1253.326 | 75.0270 | 0.6573 | 1384.26 | 354.61 | 64 | 1.97508 |

The warm-ups took 7.147669187 and 7.152421508 seconds.
The five measured calls of 4,194,304 units took
7.203963933, 7.2257218850000005, 7.228744635, 7.251461216, 7.250330444 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Revert. The longer sweeps reached 1253.326 TOPS,
7.739 below f135229d. The lower launch count did not
produce a measured advantage. The median sampled clock
was about 10 MHz lower and the 0.6573 percent spread
is comparable to the gap. This does not distinguish an
effect of launch length from run variability or establish
whether two pages would perform differently. Return to the
smaller allocation and 128 visits for all products.
