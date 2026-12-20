# Holding the two projection panels in registers, 2026-12-20 UTC

In the [panel experiment](twopanels.md) the two later
groups each load 4096 bytes of W5 per block before the
visit loop. They write those words to the high X panels
after the last read by their own group. All three groups
wait before consumption. The target was 0.1 to 0.45
percent on the worker. Both CUDA builds were spill-free
and 32 of 34 functions matched the parent. Alongside
the placement and ordering tests, a separate CPU reference
run matched 512 digests.

## Official result

[Run 50608207521](https://github.com/Layr-Labs/tpow.fast/actions/runs/50608207521)
for submission 2f153e1a-ab56-4fbe-8959-16078536c18c completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17359255729 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/carriedpanels.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/carriedpanels.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2f153e1a-ab56-4fbe-8959-16078536c18c --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 2f153e1a | 1258.175 | 75.3173 | 0.4481 | 1390.31 | 355.74 | 66 | 1.97474 |

The warm-ups took 7.118272496 and 7.152330166 seconds.
The five measured calls of 4,194,304 units took
7.180826769, 7.213057179, 7.211064769, 7.191578792, 7.200885059 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

The result is 2.890 TOPS below the 1261.065 TOPS
[alternating-pair run](slottedweightsresult.md). The median
call was 16.498 ms longer and the median of the measured mean
SM clocks was 3.75 MHz lower. There is no evidence for a
sustained speedup from removing the repeated load requests.
The available timing cannot attribute the difference to
caching, the publication wait or variation in the device.
Yukon rejected the run on speed. At 1275.677655 TOPS the
required median was 7.102088664 s, about 98.796 ms faster.
Continue with the original asynchronous L1 loads.
