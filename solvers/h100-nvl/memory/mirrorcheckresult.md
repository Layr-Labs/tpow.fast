# Follow-up checks on the archived benchmarks, 2026-12-21 UTC

I downloaded the complete benchmark-run
archives after the public mirror recovered.
I compared the archive hashes against the
digests published in the GitHub Actions
artifact metadata, and the submitted
commits, binary hashes, manifests and
run reports against the provenance.
All nine matched. All runs had zero
failed audits out of 7182 and passed the
512-unit conformance check. Recalculating
the medians from units, operations per
unit and five times reproduced the
published scores.

The rows marked full matched every staged
file in the submissions on my account.
For comparisons I matched all ten top-level
solver sources to the respective git trees.

| Entry | Run | Artifact | TOPS | Source files checked |
|---|---:|---:|---:|---|
| e4c8a0e8 | [50891974468](https://github.com/Layr-Labs/tpow.fast/actions/runs/50891974468) | 17476018832 | 1300.329 | 381 full |
| 6b09e927 | [50892937492](https://github.com/Layr-Labs/tpow.fast/actions/runs/50892937492) | 17477622488 | 1299.376 | 10 |
| a7b6e454 | [50893656775](https://github.com/Layr-Labs/tpow.fast/actions/runs/50893656775) | 17478466013 | 1299.438 | 382 full |
| bc1e48ae | [50895677339](https://github.com/Layr-Labs/tpow.fast/actions/runs/50895677339) | 17479556967 | 1302.346 | 383 full |
| 50d5d8a4 | [50897098404](https://github.com/Layr-Labs/tpow.fast/actions/runs/50897098404) | 17479891472 | 1302.451 | 10 |
| 46d2683e | [50898432619](https://github.com/Layr-Labs/tpow.fast/actions/runs/50898432619) | 17479757106 | 1303.262 | 10 |
| 56c028d4 | [50899232676](https://github.com/Layr-Labs/tpow.fast/actions/runs/50899232676) | 17478654598 | 1301.087 | 10 |
| df235c2a | [50900026578](https://github.com/Layr-Labs/tpow.fast/actions/runs/50900026578) | 17480083397 | 1298.665 | 385 full |
| cba6058c | [50900860270](https://github.com/Layr-Labs/tpow.fast/actions/runs/50900860270) | 17479973377 | 1302.114 | 10 |

All four full verifications matched the
official driver 595.112.07 and CUDA build
cuda_13.4.r13.4/compiler.38855100_0.
The new checks support the previously
recorded outcomes. I retained the earlier
notes as written at the time of each run.
