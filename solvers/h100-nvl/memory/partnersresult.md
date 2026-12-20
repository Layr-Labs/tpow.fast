# Direct transfers between partners on the side grid, 2026-12-20 UTC

The [specialized side grid](sidetransfers.md) of c4523
kept the 32 other kernel bodies identical to f135229d
with CUDA 12.8.93 and 13.4.92. A notification now goes
to just one partner, with each partner receiving the
other activation half on every step. An ordinary four-step
loop took 480 instructions in place of 574. The delivery
and ordering checks, compiler study of 108 pairs and
CPU replay completed before submission. There was no
local GPU. The first submit connection reset before
the reply. Reusing the idempotency key recovered the
original receipt for the same archive with 221 files.

## Official result

[Run 50613709983](https://github.com/Layr-Labs/tpow.fast/actions/runs/50613709983)
for submission ca0f92e9-3abd-4f60-a790-8867c281dde7 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17361326758 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/partners.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/partners.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ca0f92e9-3abd-4f60-a790-8867c281dde7 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| ca0f92e9 | 1258.851 | 75.3577 | 0.9115 | 1388.70 | 353.87 | 65 | 1.97624 |

The warm-ups took 7.102135092 and 7.121512086 seconds.
The five measured calls of 4,194,304 units took
7.15851239, 7.185362152, 7.19702221, 7.224009483, 7.220185335 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. At 1258.851 TOPS
the score trailed f135229d by 2.214 TOPS or 0.176
percent, less than the spread of either run. The first
warm-up took 7.102135092 seconds, within 47 microseconds
of the 7.102088664 second promotion threshold. Warm-ups
are excluded from the score. The measured median of
7.197022210 seconds was 94.934 ms too slow. The compressed
issue path might have helped the side group, but the
overall time gives no clear advantage. Keep f135229d
as the control and do not assume any saving here.
