# Delaying the last weight acknowledgements, 2026-12-20 UTC

The [separate return study](lastweights.md) allocated two
barriers in unused shared memory for X transfers when W
remains live across the visit boundary. The hypothesis
was a 0.1 to 0.5 percent gain from fewer arrivals and
shorter waits. Two kernels changed, the 34 staged
kernel bodies matched and the CPU replay matched 512
reference outputs. The two event graphs and an address
replay verified the last reader and reuse orders.

## Official result

[Run 50609653109](https://github.com/Layr-Labs/tpow.fast/actions/runs/50609653109)
for submission ce76fd98-5c45-42e0-9637-20cf2ed3a7c6 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17359332708 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/activationreturn.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/activationreturn.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ce76fd98-5c45-42e0-9637-20cf2ed3a7c6 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| ce76fd98 | 1255.690 | 75.1685 | 0.0913 | 1391.48 | 354.12 | 66 | 1.97463 |

The warm-ups took 7.18954235 and 7.227143472 seconds.
The five measured calls of 4,194,304 units took
7.215438028, 7.211466008, 7.212088823, 7.215137731, 7.218053716 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1255.690 TOPS it is
5.375 TOPS below the [parent](slottedweightsresult.md).
Within this run the measured range was only 6.588 ms.
The median was 30.751 ms longer than the parent and
113.049 ms over the 7.102088664 s promotion time.
The small spread does not control for differences
between submissions. There is no evidence for adopting
this split. Compare fewer payload requests in addition
to fewer returns on the next change.
