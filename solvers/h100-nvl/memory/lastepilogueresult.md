# Completing half of the ordinary output before the last wait, 2026-12-20 UTC

This run changes only the ordinary full 4 by 4 and 4 by 2
kernels of 3f595331. Groups zero and one split the final
256-column product into two 128-column groups. Both host
toolchains emitted the first four stores before waiting for
the second group, with all 64 conversions for the first
128 columns complete. Group two retains the original final
product. See [earlycolumns.md](earlycolumns.md) for all
the queue, placement, cycle, register and differential
checks, including the corrected graph location of W5.
The 512 public outputs matched in the CPU replay.

## Official result

[Run 50582871527](https://github.com/Layr-Labs/tpow.fast/actions/runs/50582871527)
for submission 652fef87-50e3-419a-8c71-58d9ae2a715e completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17348880116, compared
the 183 staged files to the Git tree and the official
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastepilogue.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastepilogue.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 652fef87-50e3-419a-8c71-58d9ae2a715e --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 652fef87 | 1250.863 | 74.8796 | 0.6743 | 1393.89 | 355.60 | 65 | 1.97591 |

The warm-ups took 7.148922253 and 7.179381522 seconds.
The five measured calls of 4,194,304 units took
7.214388642, 7.236740359, 7.263170302, 7.262483437, 7.242977594 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

The runner reported a speed rejection. The measured median of
7.242977594 s was about 37 ms slower than the parent, a loss
of 6.432 TOPS. The average clock samples at the median of
the five calls were within 1 MHz of the parent. There is no
evidence of a whole-request improvement. Branching to the
separate N128 products, issue overhead and a longer tail
for group two are possible causes. There are no per-kernel
counters here to identify one. Drop this path and keep
3f595331 as the four-row parent for input tests.
