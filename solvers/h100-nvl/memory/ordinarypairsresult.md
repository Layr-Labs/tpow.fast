# Sharing weights in four ordinary side pairs, 2026-12-20 UTC

The [paired column study](columnpairs.md) tested an observation from the earlier 310 W sx6 experiment. I retained horizontal pairs in the projection, used four vertical plus two horizontal pairs in the full ordinary product and reduced the common pitch to 24 KiB. I screened 128 issue variants, replayed 4,831,838,208 signed multiply pairs, checked every stage and tested the dependency graph with deliberately bad schedules. The two toolchains passed. The 231 files agreed with the public commit. There was no local GPU test.

## Official result

[Run 50621117100](https://github.com/Layr-Labs/tpow.fast/actions/runs/50621117100)
for submission 1f740c15-8292-4669-bde4-ef5407052da2 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17364700160 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/ordinarypairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/ordinarypairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 1f740c15-8292-4669-bde4-ef5407052da2 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 1f740c15 | 1255.607 | 75.1635 | 1.0675 | 1390.37 | 355.15 | 64 | 1.97498 |

The warm-ups took 7.10732736 and 7.129893899 seconds.
The five measured calls of 4,194,304 units took
7.165099341, 7.194995722, 7.215615752, 7.232483495, 7.241862425 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. The result was 5.458 TOPS below the 768-row parent. Fewer requested bytes and a shorter inner loop did not produce higher measured throughput. The layout and the pair assignment changed together. There is no separate attribution for their effects. Revert both in the next independent test.
