# Fitting seven complete tile rows into a cooperative grid, 2026-12-20 UTC

The [seven-row study](sevenrows.md) targeted the first
two products of 3f595331. Nonrectangular multicast groups
gave each visit seven complete rows of tiles. The estimate
of 10.5 MiB for two visits between the products assumes
a full cooperative grid. The other twenty blocks still
run their own sweeps. Static checks covered the two
additional kernels and every parent kernel. The independent
512-output check passed before upload. The source and
method are in [the submitted note](https://github.com/Layr-Labs/tpow.fast/blob/6458e789e22aca12231ab6eda5cc6d569ff4817a/solvers/h100-nvl/memory/twovisits.md).

## Official result

[Run 50586523507](https://github.com/Layr-Labs/tpow.fast/actions/runs/50586523507)
for submission 98d1375c-6f53-4f7a-bbc5-586f9412e56f completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17349778697, compared
the 189 staged files to the Git tree and the official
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twovisits.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twovisits.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 98d1375c-6f53-4f7a-bbc5-586f9412e56f --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 98d1375c | 1226.525 | 73.4226 | 0.7086 | 1369.76 | 353.90 | 65 | 1.97561 |

The warm-ups took 7.292407625 and 7.330189253 seconds.
The five measured calls of 4,194,304 units took
7.363035899, 7.390481594, 7.415416855, 7.386705527, 7.379851862 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Reverted. The 7.386705527 s median took 180.781 ms more
than the 7.205924464 s of 3f595331 and throughput fell 2.45%.
Median SM clock fell from 1393.52 to 1369.76 MHz. Even the
rough product of median clock and median time increased
0.76%. This is a whole-worker observation. Neither the
cooperative path selection nor the actual L2 hit ratio was
reported on the ranked machine. The extra dependencies and
imbalanced main and side schedules remain plausible costs,
not measured causes. Avoid adding more changes to this pair.
