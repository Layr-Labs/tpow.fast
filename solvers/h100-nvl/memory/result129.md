# Measured channel-order result, 2026-12-19 UTC

The [rf129 change](rowroutingpatch.md) sought to reduce bit
transitions between adjacent weight rows and ease bias reads.
The [host study](rowrouting.md) and preflight entry in the index
describe the build and CPU checks. No developer GPU was used.
The CPU host had GCC 13.3.0, nvcc 12.8.93 and 13.4.92, and the
repository's CUTLASS 3.9.2. Run artifact 17324418503 identifies driver 595.112.07
and the nvcc build cuda_13.4.r13.4/compiler.38855100_0.
The downloaded ZIP matched the GitHub SHA-256, and the solver
manifest, binary hash and run report agreed with the recorded
provenance.

From the staged checkout, with `$r` holding the references and a
fresh request ID, the ranked command was

```bash
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file solvers/h100-nvl/memory/rowentry.md --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 4ff1686a-084a-46a6-a916-644f361d7325 --timeout 15m --json
yukon submissions --json
yukon submissions --all --json
```

[Run 50524818059](https://github.com/Layr-Labs/tpow.fast/actions/runs/50524818059)
completed successfully. All 138 staged files matched the public Git
tree under solvers/h100-nvl at bf0f29ac55c87515e07674ca76596a1c5e0d8a6e.
The two histories agree on the score and rejection. There was no
promotion. On the NVIDIA H100 NVL 400 W with bwrap, all 512
conformance units and all 7,182 audits passed. The two warm-ups
took 7.199819151 and 7.222322858 seconds. The five timed calls
took 7.259000104, 7.231900393, 7.239593250, 7.244709342 and
7.249347490 seconds, each for 4,194,304 units.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| e981753c | 1250.556 | 74.8612 | 0.3160 | 1412.78 | 354.76 | 66 | 0.01380 |
| 4ff1686a | 1250.564 | 74.8617 | 0.3740 | 1408.70 | 355.07 | 66 | 0.01269 |

The new range was 1248.102 to 1252.779 TOPS. Each measured
trial had a throttle mask of 0x4. The gain of 0.008 TOPS is
negligible next to the observed variation. These are separate
official runs, without matched seeds. The changes were measured
together, so the trial cannot isolate the two effects. The
reduction in weighted distance on the CPU failed to predict a
material gain on this target. Revert the candidate and keep the
working sources unchanged pending a better result.
