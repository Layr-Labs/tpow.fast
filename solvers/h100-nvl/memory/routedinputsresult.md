# Fixed publishers and a four-cycle of activation sources, 2026-12-20 UTC

The [input routing experiment](inputcycle.md) covers 1,728 assignments and 65,536 periodic variants of the disjoint case. This trial uses four X routes across rows per column and gives all W transfers to rows zero and one. The final ordinary step returns its slots without a branch because all deliveries are direct. Both CPU event graphs and 45,097,156,608 signed multiply pairs passed. I checked the 233 files against the public commit. There was no local GPU test.

## Official result

[Run 50622703523](https://github.com/Layr-Labs/tpow.fast/actions/runs/50622703523)
for submission c77d3a7c-13a5-4d81-b986-4ff13521aa0f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17364891832 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/routedinputs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/routedinputs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c77d3a7c-13a5-4d81-b986-4ff13521aa0f --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| c77d3a7c | 1258.635 | 75.3448 | 0.5830 | 1390.19 | 355.38 | 65 | 1.97532 |

The warm-ups took 7.097258165 and 7.135033303 seconds.
The five measured calls of 4,194,304 units took
7.170317385, 7.198253561, 7.212198214, 7.183634309, 7.198585334 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. The result was 2.430 TOPS below f135229d. The new roles save instructions but increase the difference in bytes requested by different publishers. Each X payload has an extra nonlocal destination. The measurement does not distinguish these effects. Revert to the balanced publishers as a reference. The first warm-up exceeded 1275.678, but none of the five measured trials reached that threshold.
