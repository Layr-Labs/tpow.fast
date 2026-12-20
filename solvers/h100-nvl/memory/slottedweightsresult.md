# Alternating senders with a warm activation comparison, 2026-12-20 UTC

This worker tests the [alternating weight pairs](alternatingpairs.md)
in full main grids and uses 35 warm activation layouts
for placement. It frees register space by returning to
the prefetch and four asynchronous loads for W5.
I matched all 200 files to the submitted tree and
archive. The effect of each change remains uncertain.

## Official result

[Run 50596362507](https://github.com/Layr-Labs/tpow.fast/actions/runs/50596362507)
for submission f135229d-a0d3-42db-83bf-6ad2c69f01e4 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17353359501 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/slottedweights.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/slottedweights.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait f135229d-a0d3-42db-83bf-6ad2c69f01e4 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| f135229d | 1261.065 | 75.4902 | 0.6056 | 1394.06 | 355.64 | 65 | 1.97479 |

The warm-ups took 7.09828147 and 7.125037738 seconds.
The five measured calls of 4,194,304 units took
7.160257426, 7.184386756, 7.203733956, 7.177466598, 7.190034571 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. At 1261.065 TOPS,
this is 3.770 above 3f595331 and 1.660 above 68bb7c5c.
The changes are smaller than the within-run spread.
The first warmup exceeded the threshold but does not
enter the score. The measured median would have to
drop another 82.30 ms to reach 1275.678. Keep this
as a control for the next series.
