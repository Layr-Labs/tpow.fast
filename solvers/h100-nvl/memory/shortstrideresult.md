# Two 192-row activation tiles per band, 2026-12-20 UTC

The [panel mapping study](panelpitch.md) halved the pitch on f135229d (1261.065 TOPS) without changing the number of transfers. I checked all 51,904,512 vector addresses in a page and the inverse mapping under both new and old layouts, exercised the 35 timing routes and rebuilt all workers using two toolchains. All 229 files matched the public commit. There was no local GPU test.

## Official result

[Run 50619166185](https://github.com/Layr-Labs/tpow.fast/actions/runs/50619166185)
for submission 2739be7a-c8e8-4402-91bd-96b4118fe81f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17363042423 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/shortstride.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/shortstride.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2739be7a-c8e8-4402-91bd-96b4118fe81f --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 2739be7a | 1259.592 | 75.4021 | 0.8414 | 1393.89 | 354.53 | 65 | 1.97559 |

The warm-ups took 7.102323175 and 7.131064658 seconds.
The five measured calls of 4,194,304 units took
7.165290314, 7.191434401, 7.20610941, 7.225858314, 7.192785339 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. The median was 1.473 TOPS below the 768-row parent. All seven trials use the same stride. The first warm-up of 7.102323175 seconds was itself outside the promotion time and the measured calls ran slower. Use the original band height as the reference for other independent changes. This single run cannot rule out a benefit under a different consumer schedule.
