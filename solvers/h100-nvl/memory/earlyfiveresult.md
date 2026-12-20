# Warm weight selection with early projection issue, 2026-12-20 UTC

I combined the [transfer comparison](warmweights.md)
with [five projection slices followed by three](slicedprojection.md)
and kept all three grid sizes. The update tested a
permutation of the same seven main clusters. It did
not change arithmetic or the projected results of
the parent 3f595331. The [submitted note](https://github.com/Layr-Labs/tpow.fast/blob/1f1ae356631bfc5dd1d5bfb8d9c6600c1abf412f/solvers/h100-nvl/memory/earlyfive.md)
includes the two independent code changes, compiler
evidence and the additional 35-layout test.

## Official result

[Run 50588957875](https://github.com/Layr-Labs/tpow.fast/actions/runs/50588957875)
for submission f765239c-d9ee-44a6-903c-f219e2e1c86b completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17349949764, compared
the 190 staged files to the Git tree and the official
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/earlyfive.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/earlyfive.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait f765239c-d9ee-44a6-903c-f219e2e1c86b --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| f765239c | 1255.783 | 75.1741 | 1.0559 | 1386.00 | 354.62 | 64 | 1.97479 |

The warm-ups took 7.099476527 and 7.135144992 seconds.
The five measured calls of 4,194,304 units took
7.162163867, 7.195694353, 7.214605406, 7.226348299, 7.238032122 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Inconclusive relative to 3f595331 and rejected for
speed. The gap of 1.512 TOPS is 0.120 percent of that
control. The first warm call was fast at 1276.147 TOPS.
The two warm timings and the following five measurements
rose monotonically from 7.099476527 to 7.238032122 s.
Only the median of the five measurements counts. The
first measured call was already 60.075 ms too slow for
the 50 basis point promotion margin. Independent seeds,
initial temperatures and clocks prevent attributing
this trend to a specific kernel. There is no report of
which route the worker selected on the H100. Return to
the parent for the next standalone experiment.
