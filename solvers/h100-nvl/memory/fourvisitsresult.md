# Four column visits on a square cluster, 2026-12-20 UTC

[The square sweep](squaresweep.md) assigns each main
cluster four rows at a time. It covers the sixteen columns
in four visits. Keeping part of X across the intervening
visits saves input requests at the cost of changing which
weight columns are hot. The 112 main blocks retain W only
across turns at the end of the strip. This also removes the
long-lived W5 slice in those blocks. The two host builds
produced 31 kernels each with no stack or local use. All
512 dense CPU outputs matched before submission.

## Official result

[Run 50577825044](https://github.com/Layr-Labs/tpow.fast/actions/runs/50577825044)
for submission 712db4c6-ec8d-4eb3-ac00-84927b3fc158 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17346695442 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourvisits.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourvisits.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 712db4c6-ec8d-4eb3-ac00-84927b3fc158 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 712db4c6 | 1233.840 | 73.8605 | 0.4182 | 1368.11 | 355.55 | 65 | 1.97492 |

The warm-ups took 7.266147145 and 7.300568173 seconds.
The five measured calls of 4,194,304 units took
7.327019869, 7.357723754, 7.346892876, 7.331942477, 7.342908556 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run for speed. It is 25.322 TOPS below
84da8b30. The current promotion margin requires another
240.820 ms at the median. Fewer bulk requests did not
compensate for the changed reuse pattern. At 1,368.11 MHz
it lost 16.89 MHz against the earlier account run and took
147.667 ms longer. The median of the five individual
products of duration and mean SM clock was about 10,039
million cycles. The clock loss and the longer execution
both matter. Revert this mapping and keep the stationary
two-row control. This comparison cannot separate weight
traffic from the change in issuers or projection staging.
