# Finishing one tail row in four visits, 2026-12-20 UTC

The [cache and scheduling study](tailrows.md) kept each
of the last 32 complete rows active for four consecutive
visits. This changed two kernels. CPU tests used three
samples from each of the 32 rows in dense products and
matched all 3072 projected sums. All 227 files matched
the public submission. There is no local GPU timing.

## Official result

[Run 50618308204](https://github.com/Layr-Labs/tpow.fast/actions/runs/50618308204)
for submission 7ed2eda3-740f-4d11-9d1b-8ffdeb1d9c53 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17362871764 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/columntour.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/columntour.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7ed2eda3-740f-4d11-9d1b-8ffdeb1d9c53 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 7ed2eda3 | 1260.522 | 75.4578 | 0.9348 | 1392.94 | 355.10 | 65 | 1.97452 |

The warm-ups took 7.098229464 and 7.125773275 seconds.
The five measured calls of 4,194,304 units took
7.155758242, 7.186544846, 7.193513236, 7.222980801, 7.187477596 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the median of 1260.522 TOPS on speed,
0.543 TOPS below the 1261.065 control. The difference
is within the spread. One warm-up reached 1276.371 TOPS
but every measured call exceeded 7.102088664 seconds.
The traffic estimate cannot determine actual L2 hits,
and more frequent 64 KiB weight requests could have
offset a saving. Restore the original 32-row phases.
