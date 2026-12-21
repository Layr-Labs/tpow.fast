# Two short groups with a center spanning two planes, 2026-12-20 UTC

This input-only change to 3f595331 combined a 64, 128,
64 grouping and a four-lane sum for the unsigned input
correction. The 29 other kernel bodies matched. See
[inputquarters.md](inputquarters.md) for all 49 short
builds, the corrected storage address, the extreme
coefficient checks and full reference replay. Both
CUDA 12.8.93 builds agreed on all 31 kernel bodies.

## Official result

[Run 50584361452](https://github.com/Layr-Labs/tpow.fast/actions/runs/50584361452)
for submission daebd149-4c66-4a63-a6a3-953343b877a3 completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17349136713, compared
the 185 staged files to the Git tree and the official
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlerange.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlerange.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait daebd149-4c66-4a63-a6a3-953343b877a3 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| daebd149 | 1255.924 | 75.1825 | 1.0248 | 1389.07 | 354.02 | 64 | 1.97538 |

The warm-ups took 7.103854681 and 7.133192078 seconds.
The five measured calls of 4,194,304 units took
7.168863852, 7.203819854, 7.213791868, 7.230879125, 7.242620553 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the median on speed. At 7.213791868 s
it took 7.867 ms longer than the 7.205924464 s of the
parent. That difference of 1.371 TOPS is small against
the spread across the five measured calls. The fastest
warm-up was already close to 7.1021 s but is excluded
from ranking. The result gives no basis to carry this
extra conversion logic forward. Keep the two 128-column
signed products for the next comparisons.
