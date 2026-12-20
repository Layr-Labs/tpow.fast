# Contiguous X and W ranges in a four-row cluster, 2026-12-20 UTC

See [the layout checks](compactvisits.md). Two adjacent 32
KiB W panels can be sent in four 16 KiB portions by the
main and middle groups and one 64 KiB local copy by every
side block. The two reduction phases are aligned, with
768-row input bands and fixed group order. The first
local dry run flagged a short explanation. The revised
note includes the address derivation and controls. The
final archive contains 181 files.

## Official result

[Run 50581537255](https://github.com/Layr-Labs/tpow.fast/actions/runs/50581537255)
for submission 3f595331-7a4e-47c6-b1c5-3d2711aaf1c9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17347384995 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/compactbands.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/compactbands.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 3f595331-7a4e-47c6-b1c5-3d2711aaf1c9 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 3f595331 | 1257.295 | 75.2646 | 0.1676 | 1393.52 | 353.85 | 65 | 1.97503 |

The warm-ups took 7.182761028 and 7.212582023 seconds.
The five measured calls of 4,194,304 units took
7.199903333, 7.196201903, 7.207377382, 7.208266073, 7.205924464 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

The result is 2.591 TOPS above 22bb1e48, with a higher
median clock and a higher estimate of total cycles.
The five sampled products of duration and mean clock
have median 10,041.2 million, compared to 10,009.2 for
22bb1e48. Conditions and seeds differ. This is inconclusive
for either bandwidth or clock at fixed work. It fell 1.867
TOPS short of 84da8b30 and 103.836 ms short of the
promotion time. Keep it as a tested implementation for a
follow-up on the cost of the last stage. Leave the working
solver unchanged.

In the 04:39 UTC histories the next three entries after
22bb1e48 also used four-row groups. All their submitted
top-level sources matched the published manifests. I
compared the run archives with their SHA-256 values,
provenance and Yukon trial records as in fourrowstudy.md.
All three used CUDA 13.4.92, driver 595.112.07 and throttle
mask 0x4 on H100 NVL at 400 W.

| Entry | TOPS | Peak % | Spread % | MHz | W | °C | Cores | Mcycles |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [24873f7c, AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50580443428) | 1260.524 | 75.4579 | 0.5245 | 1381.50 | 356.28 | 65 | 1.96224 | 9932.7 |
| [975f231f, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50580707970) | 1255.662 | 75.1668 | 0.7073 | 1384.31 | 354.29 | 66 | 1.98452 | 9966.5 |
| [8ce8442d, ercw](https://github.com/Layr-Labs/tpow.fast/actions/runs/50581294668) | 1262.704 | 75.5884 | 0.4528 | 1390.00 | 355.46 | 65 | 1.98672 | 9968.7 |

The first two use the shorter band arrangement and a
different input product. The third uses 768 rows and a
different input, digest and CPU path. 975f231f used
Antigravity on this account. The measured clocks by
themselves cannot predict which worker will win.

```bash
python3 recent.py dec20q0439 cdd q1972 ch2 v38 p2023 ch3 ch4 a2077 ab4 d2278 ch5 f2373 wh5 agy97 other8c g2375
python3 readpublic20.py wh5
python3 readpublic20.py agy97
python3 readpublic20.py other8c
```
