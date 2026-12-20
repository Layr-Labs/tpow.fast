# Timing a single early bias vector, 2026-12-20 UTC

The [bias and register study](earlybias.md) shortened the path
to the first conversion in each of the three full ordinary
kernels. The four-row middle grid also grew by 22 instructions
per unrolled group. The tests compared all 1535115264 bytes of
the full-grid output paths with a coordinate calculation and
traced relative offsets and reset registers in both builds.
All 223 files matched the public submission. There is no
local GPU timing.

## Official result

[Run 50616053135](https://github.com/Layr-Labs/tpow.fast/actions/runs/50616053135)
for submission fa9c4af0-9bc1-4692-8ed7-a87db48c2e94 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17362256029 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/biasstart.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/biasstart.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait fa9c4af0-9bc1-4692-8ed7-a87db48c2e94 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| fa9c4af0 | 1260.799 | 75.4743 | 0.6879 | 1393.33 | 354.42 | 65 | 1.97446 |

The warm-ups took 7.097638782 and 7.123803875 seconds.
The five measured calls of 4,194,304 units took
7.150148783, 7.186341653, 7.199426713, 7.177445649, 7.185901794 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the 1260.799 TOPS median. The warm-up of
7.097638782 seconds would have crossed the promotion threshold
by itself. The fastest measured call took 7.150148783 seconds,
48.060 ms slower than needed. The 0.266 TOPS difference from
the f135229d control is much smaller than the spread, and
the grid might have gained or lost time elsewhere. Keep
the control for the next experiment.
