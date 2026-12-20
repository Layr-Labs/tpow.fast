# Alternating the operand at each step, 2026-12-20 UTC

The [design and checks](alternatingroles.md) compared 120
pairs of ordinary and projection kernels. The selected
two kernels alternate X and W on each rank. Across a main
grid they keep the same byte count with 34.77 percent
fewer multicasts and 43.74 percent fewer remote notifications
than f135229d. The other 32 kernel bodies matched that worker
under CUDA 12.8.93 and 13.4.92. All 218 files in the staged
solver were checked. There was no local GPU.

## Official result

[Run 50611138382](https://github.com/Layr-Labs/tpow.fast/actions/runs/50611138382)
for submission 4fd7dbff-1f8b-4934-8028-e1ba07b0e335 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17359837896 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/swappingroles.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/swappingroles.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 4fd7dbff-1f8b-4934-8028-e1ba07b0e335 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 4fd7dbff | 1252.877 | 75.0001 | 0.8994 | 1388.89 | 354.81 | 64 | 1.97461 |

The warm-ups took 7.122429297 and 7.151627304 seconds.
The five measured calls of 4,194,304 units took
7.185947252, 7.21661737, 7.231335324, 7.249906928, 7.250749062 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run for speed. The score was 8.188 TOPS
below the 1261.065 alternating-weight control. The median
of 7.231335324 seconds was 129.247 ms above the promotion
threshold. The static checkerboard ca4edc28 scored 1252.872.
Evening up the sender volume and shortening the compiled loop
did not produce a meaningful advantage over that result.
The measured calls slowed successively, so the results do not
isolate the cause. Return to the alternating pairs for the
next test.
