# Rotating the destination of projection reductions, 2026-12-20 UTC

Test whether spreading stores to the same 8 KiB reduction
area can reduce serialization at the end of the last product.
The [placement search](projectedslices.md) reduces equal pairs
for a single physical group from 120 to 35, at constant bytes.
I estimated a 0.12 to 0.5 percent improvement if aligned issuers
were limiting performance. Two of 34 kernels changed, and the
two CUDA compilers reported no spills. The CPU test compared
207618048 shuffled contributions to reference sums, with
separate lifetime and descriptor checks.

## Official result

[Run 50606475165](https://github.com/Layr-Labs/tpow.fast/actions/runs/50606475165)
for submission b2bb5682-8a66-4c94-a64b-09e63be3f13f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17358425645 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rotatedsums.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rotatedsums.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b2bb5682-8a66-4c94-a64b-09e63be3f13f --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| b2bb5682 | 1258.178 | 75.3174 | 0.3004 | 1394.63 | 353.82 | 66 | 1.97585 |

The warm-ups took 7.14028127 and 7.182785137 seconds.
The five measured calls of 4,194,304 units took
7.213480707, 7.197885469, 7.19183698, 7.201410778, 7.200871942 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the result on speed. At 1258.178 TOPS the
rotation fell 2.887 TOPS below the [parent](slottedweightsresult.md).
Its median was 16.485 ms longer, with a similar reported clock.
The final measured call was the median. The promotion cutoff at
submission was 1275.677655 TOPS or 7.102088664 s. The measured
gap was 98.783 ms. There is no reliable improvement, and the run
does not determine whether the 16 issuers overlapped in time.
Retain the fixed ownership schedule for subsequent work.
