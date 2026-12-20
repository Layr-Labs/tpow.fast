# Concurrent input order with four input slots and paired resets, 2026-12-20 UTC

The first change from 78c996c2 is the simultaneous W0
and square weight order searches on separate streams in
[orderstreams.md](orderstreams.md). The W0 order uses all
64 bytes. Four input slots and remote byte completion replace
the repeated cluster barrier in [inputbuffers.md](inputbuffers.md).
In the ordinary 2 by 8 topology only, the candidate also uses
an exact FP64 fused multiply-add to assign two integer offset
words in one instruction, as in [pairreset.md](pairreset.md).

The separate order graph and paired assignment workers
both passed the end-to-end CPU replays. The combined
worker matched all 512 public outputs, six prefixes and
three extra cases. Both CUDA versions had zero stack
and local usage and the sandbox build on 12.8.93 reproduced
all 31 device kernels. The FP64 change only affected two.
A separate replay exercised all 811,008 dispatch schedules
and detected the ten broken controls.

## Official result

[Run 50572888954](https://github.com/Layr-Labs/tpow.fast/actions/runs/50572888954)
for submission 2703059b-3d34-4b4c-9b5d-3c816dc4ca6f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17343574719 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputstages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputstages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2703059b-3d34-4b4c-9b5d-3c816dc4ca6f --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 2703059b | 1249.415 | 74.7929 | 0.5765 | 1391.67 | 355.01 | 65 | 1.97527 |

The warm-ups took 7.159125784 and 7.191874233 seconds.
The five measured calls of 4,194,304 units took
7.222910929, 7.255834823, 7.264628128, 7.24964724, 7.251376006 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected this worker for speed. It is 7.338 TOPS below
the direct parent 78c996c2 and 9.747 below 84da8b30. Reaching
the promotion boundary requires another 149.287 ms at the
median. It started more slowly than the parent and did not
recover on the five timed calls. The reported SM clock increased
by 4.07 MHz over 78c996c2. The product of median clock and
median time increased, too. The data are consistent with
longer execution at a slightly higher clock. The run changes
several things at once. There is no basis to assign a precise
cost to the FP64 instructions or a gain to the four-slot
projection. Keep integer resets for the next comparisons.
