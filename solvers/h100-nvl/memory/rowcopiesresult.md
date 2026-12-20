# Half-page opening with linear weight copies, 2026-12-20 UTC

The [revised cooperative opening](directrows.md) after the
[earlier startup failure](halfpageresult.md) brings W0 into
four producer blocks with explicit asynchronous vector
copies and defers upload of that bundle graph to its first
use. The [partition and buffer tests](halfinput.md) cover
the 128 readers and two rotating bands. I verified the 206
files from the Git tree and official archive. There was no
local GPU timing.

## Official result

[Run 50600048870](https://github.com/Layr-Labs/tpow.fast/actions/runs/50600048870)
for submission 70d0887d-a083-40da-83c6-a2a6867a5b1d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17355087732 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowcopies.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowcopies.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 70d0887d-a083-40da-83c6-a2a6867a5b1d --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 70d0887d | 1211.664 | 72.5330 | 0.7715 | 1421.20 | 357.23 | 66 | 1.97540 |

The warm-ups took 7.421057642 and 7.422907671 seconds.
The five measured calls of 4,194,304 units took
7.435063328, 7.480553114, 7.492541257, 7.476984285, 7.477300637 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. The result is
49.401 TOPS below the [f135229d reference](slottedweightsresult.md).
Every measured call in this run was slower than every measured
call in the reference. The shorter activation footprint did
not produce a faster complete call, even with a higher median
clock. No local counters identify the split between generating
inputs, waiting for the two bands and main-grid progress.
This result cannot distinguish the two changes at initialization
or prove what caused the earlier failure. Revert the combined
change and continue from f135229d.
