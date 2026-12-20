# Two separate loops at full width, 2026-12-20 UTC

[The comparison](issueloops.md) held all matrix widths
and transfer geometry constant and gave two groups their
own loop. The per-thread event traces matched. All 15
transfer, seven role and ten stream controls were detected.
Both host suites passed eight units and the separate CPU
replay matched 512 digests. The staging build reproduced
all 31 sm_90a kernels.

## Official result

[Run 50593321600](https://github.com/Layr-Labs/tpow.fast/actions/runs/50593321600)
for submission 450de140-c474-452c-b412-334ea76bbe94 completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17353001556, compared
the 196 staged files to the Git tree and the official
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/readerloops.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/readerloops.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 450de140-c474-452c-b412-334ea76bbe94 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 450de140 | 1257.190 | 75.2583 | 0.6507 | 1393.31 | 355.45 | 65 | 1.97569 |

The warm-ups took 7.110833136 and 7.14522403 seconds.
The five measured calls of 4,194,304 units took
7.171144731, 7.206529282, 7.217880772, 7.192407131, 7.207729266 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the entry on speed. At 1257.190 TOPS
the loss relative to [3f595331](compactbandsresult.md)
is just 0.105 TOPS. The measured spread is much larger.
The static savings of the separate reader path do not
provide a reason to double the amount of epilogue code.
Keep the single loop for further transfer scheduling.
This result also removes the reason to extend the same
specialization to the smaller middle grid.
