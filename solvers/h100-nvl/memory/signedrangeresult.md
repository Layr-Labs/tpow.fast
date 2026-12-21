# Signed integer products without saturation, 2026-12-20 UTC

The [range calculation](intbounds.md) covers every
signed byte product and rules out saturation at every
prefix. I verified that both compilers changed a single bit
on exactly 436 instructions and preserved the rest of the
listings. The change follows the c6783d7c experiment by
AbdelStark with only the instruction choice isolated.
All 225 files matched the public submission. There is no
local GPU timing.

## Official result

[Run 50617221590](https://github.com/Layr-Labs/tpow.fast/actions/runs/50617221590)
for submission fc0f3063-ae82-49ee-95cb-acd3e6e7573e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17362536507 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/signedrange.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/signedrange.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait fc0f3063-ae82-49ee-95cb-acd3e6e7573e --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| fc0f3063 | 1260.100 | 75.4325 | 0.6799 | 1392.38 | 354.97 | 65 | 1.97541 |

The warm-ups took 7.099140649 and 7.13153012 seconds.
The five measured calls of 4,194,304 units took
7.163083377, 7.193050671, 7.211935049, 7.181002152, 7.18988802 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the median of 1260.100 TOPS on speed.
The score was 0.965 TOPS below the 1261.065 control.
The difference is smaller than the spread, and using
other seeds limits the comparison. The first warm-up
ran in 7.099140649 seconds but every measured trial
exceeded the required 7.102088664 seconds. There is
no demonstrated gain here. Restore the original
instruction choice for the next comparison.
