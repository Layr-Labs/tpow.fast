# Paired integer resets on all six complete grids, 2026-12-20 UTC

The [integer pair study](integerpairs.md) replaces the
recurring accumulator initialization of f135229d on all six
full grid paths. The original seed is replicated in the low
and high words of one 64-bit addend. Multiplying the zero y
coordinate of the thread by distinct odd immediate factors
keeps one IMAD.WIDE per pair. All bias values and the
first assignment of all accumulators stay the same.

I compiled 68 ordinary variants, 32 dual variants and eight
more middle-grid variants first. Both complete builds
matched 28 of 34 parent device functions. The static
comparison verified all 128 words from each sequence
including the indirect writes in the middle product.
The independent CPU arithmetic, compiled host launch checks,
schedule and event tests, layout selector, staged projection
and 512-output reference also passed. All 208 submitted files
matched. The separate Antigravity run 0217c124 on this
account used other changes and scored 1257.536. I verified
the run archive and its eleven top-level files. It does
not isolate any one change.

## Official result

[Run 50603666198](https://github.com/Layr-Labs/tpow.fast/actions/runs/50603666198)
for submission 2d229a97-0f1e-48ea-8546-da0913e65973 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17357206529 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/exactresets.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/exactresets.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2d229a97-0f1e-48ea-8546-da0913e65973 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 2d229a97 | 1244.687 | 74.5098 | 0.4420 | 1395.19 | 355.63 | 65 | 1.97460 |

The warm-ups took 7.20124009 and 7.228699308 seconds.
The five measured calls of 4,194,304 units took
7.262230047, 7.278921051, 7.294394494, 7.277250754, 7.27981212 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Revert. The result is 16.378 TOPS below the 1261.065 TOPS
parent. Even the faster of its two warm-ups at 1258.113
was below the measured parent median. The sampled clock was
slightly higher and the board power almost the same as in
the parent. The decline in throughput persists at similar
telemetry. Fewer static instructions did not make this
assignment faster. The trace has no register, pipe or stall
counters that would distinguish costs of the wide arithmetic
from changes in scheduling. Leave the scalar resets in place.
