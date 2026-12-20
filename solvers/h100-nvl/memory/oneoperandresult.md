# One half panel per active sender, 2026-12-20 UTC

[The design and checks](lastread.md) resolve the
previously missing phase order when a weight is retained.
All 25 transfer controls were detected. Both full paths
halved the number of multicast requests. The two host
suites and the 512-unit CPU replay passed, and the staging
build reproduced all 31 sm_90a kernels.

## Official result

[Run 50592003636](https://github.com/Layr-Labs/tpow.fast/actions/runs/50592003636)
for submission ca4edc28-13e5-4e74-81fc-c563870ed265 completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17352401155, compared
the 194 staged files to the Git tree and the official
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/oneoperand.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/oneoperand.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ca4edc28-13e5-4e74-81fc-c563870ed265 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| ca4edc28 | 1252.872 | 74.9998 | 0.8099 | 1387.41 | 354.62 | 65 | 1.97582 |

The warm-ups took 7.129521387 and 7.163325879 seconds.
The five measured calls of 4,194,304 units took
7.19601518, 7.227375617, 7.231363164, 7.254481417, 7.246988098 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the entry on speed. At 1252.872 TOPS
the loss relative to [3f595331](compactbandsresult.md)
is 0.352 percent. The measured spread is wider than that
difference. Using median frequency times median duration
as a rough diagnostic yields about 10033 million cycles,
close to the 10042 million in the parent. There is no
clear measured gain from cutting the remote returns.
Keep the simpler transfer path for the next comparisons.
A narrower transfer or different issuing warp could still
change the result.
