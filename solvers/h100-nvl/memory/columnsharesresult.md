# Splitting each column in proportion to the activation load, 2026-12-20 UTC

[The transfer study](weightedrequests.md) and
submission notes on Yukon document the design. Eight
ranks per full main cluster supply a 24 KiB activation share
and 2304 bytes per cold weight step. Their partners send the
remaining 30464 weight bytes. Over a visit with two retained
panels each pair differs by 1 KiB of total transfer volume.
The middle grid and side grids retain their original schedules.
I compared all 198 submitted files to the public tree.

## Official result

[Run 50594397613](https://github.com/Layr-Labs/tpow.fast/actions/runs/50594397613)
for submission 0be6f714-8647-42b5-bb41-4d42bd557e1c completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17352664600, compared
the 198 staged files to the Git tree and the official
manifest, and matched the run report and binary hashes
to the recorded provenance. The runner reported CUDA
build cuda_13.4.r13.4/compiler.38855100_0.
The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/columnshares.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/columnshares.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 0be6f714-8647-42b5-bb41-4d42bd557e1c --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 0be6f714 | 1253.398 | 75.0313 | 1.1252 | 1387.59 | 354.40 | 65 | 1.97569 |

The warm-ups took 7.117191176 and 7.1478781399999995 seconds.
The five measured calls of 4,194,304 units took
7.177803813, 7.212688222, 7.228331159, 7.239303871, 7.258909831 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. At 1253.398 TOPS the new
split lost 0.310% against 3f595331 (1257.295). The 1.125%
within-run spread makes the precise size uncertain. Equalizing
the bytes and reducing returns did not deliver the needed gain.
Keep the simpler four-row parent for subsequent experiments.
