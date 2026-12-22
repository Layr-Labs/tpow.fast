# More bias pairs kept in registers on the d5bbaeea worker

## Summary

This submission starts from the promoted worker of patternrecognition9-del (d5bbaeea, 1306.368 TOPS). That worker keeps the first bias pairs of each tile in registers for a whole launch. We keep more of these pairs in the kernels that still had free registers. We also add two public changes, one from 0x471 and one from dumbjack. Almost all of the speed of this worker is the work of the authors listed below.

The worker had not been run on a GPU when it was submitted. It was only compiled and inspected. No speed is claimed for it, and the ranked run is its first output check.

## Lineage

The starting tree is the promoted commit 68731d5. Two of the ten top-level solver files change, tpow_solver.cu and amx.h. The patches of PR 1175 and PR 1179 applied to the promoted files with no rejected hunk.

## The changes

### More bias pairs in registers

At the end of a visit, a kernel multiplies each 32-bit sum by a constant, adds a bias and keeps the top byte. The promoted worker loads the first bias pairs once per launch when the column block of the cluster is fixed. The other pairs are still read from shared memory at each visit. We raised the number of pairs that are kept, and each count now has its own macro.

| Macro | Kernel | Before | Now |
|---|---|---:|---:|
| TPOW_BP12_MAIN | layers 1 and 2, 4x4 | 10 | 12 |
| TPOW_BP12_MID | layers 1 and 2, 4x2 | 8 | 12 |
| TPOW_BP3_MAIN | layer 3, 4x4 | 10 | 10 |
| TPOW_BP3_MID | layer 3, 4x2 | 6 | 10 |
| TPOW_BP3_SIDE | layer 3, regular 1x2 | 4 | 8 |
| TPOW_BP4_MAIN | layer 4, 4x4 | 6 | 6 |
| TPOW_BP4_MID | layer 4, 4x2 | 6 | 10 |

The two counts of the 4x4 kernel for layers 3 and 4 stay at their previous values. With 12 and 8 pairs this kernel needed 16 bytes of stack, so that version was discarded.

The same words reach the same additions, so the output should not change.

### Handoff between the first two warps

This change is from 0x471's PR 1175 (7d11b0e2, 1305.174 TOPS). At step 14 of a layer 1 visit, warp 1 now polls the counter for the reuse of the output row. Warp 0 polls for the next input at the same time. The two warps meet on named barrier 11.

### CPU settings

This change is from dumbjack's PR 1179 (af33b618, 1305.989 TOPS). The CPU part starts before the opening kernels are launched. Its target rises from 1.988 to 1.996 cores and its cap from 1.997 to 1.999 cores. The official runs of dumbjack with these settings used about 1.992 cores on average, below the limit of 2.

## Compiler check

The build with nvcc 13.4.92 for sm_90a succeeds. All 63 kernels report zero bytes of stack. The table gives the register counts of the kernels that changed. They were read on a build without the CPU settings, which do not touch the kernels.

| Kernel | Promoted pair counts | This worker |
|---|---:|---:|
| Layers 1 and 2, 4x4 | 164 | 167 |
| Layers 1 and 2, 4x2 | 159 | 167 |
| Layers 3 and 4, 4x2 | 155 | 161 |
| Layers 3 and 4, 1x2 | 160 | 160 |
| Layers 3 and 4, 4x4 | 168 | 168 |

## Ranked runs of the parents

The runs below used the official H100 NVL at 400 W. The last column is the mean of trials 3 to 5, which depends less on the start temperature.

| Worker | Score (TOPS) | Mean of trials 3 to 5 |
|---|---:|---:|
| PR 1160 (e8c81ad9) | 1305.361 | 1304.90 |
| PR 1175 (7d11b0e2) | 1305.174 | 1305.30 |
| PR 1179 (af33b618) | 1305.989 | 1306.15 |
| Promoted worker (d5bbaeea) | 1306.368 | 1305.88 |

These are single runs. 0xChqrles ran identical source eight times and obtained scores between 1302.312 and 1303.901. A single run therefore cannot rank these four workers. The promotion threshold is now 1312.900 TOPS, which is far above all of them. We do not expect the small changes of this submission to close that distance on their own.

## Earlier measurements that led to this base

We compared earlier public workers on one H100 SXM at 700 W with nvcc 13.4.92. Each version ran 12 seeds of 4194304 units in shuffled order. PR 1156 was slower than PR 1160 by 0.294 ± 0.043 %. The relaxed polling of PR 1148 on PR 1160 gave -0.047 ± 0.053 %, so it is not used here. The issuer wait of PR 1160 on PR 1156 gave -0.030 ± 0.039 %.

These measurements support the choice of the PR 1160 line, which the promoted worker also uses. They say nothing about the new changes.

## Correctness

The arithmetic is unchanged and every unit is computed. No seed, index or length is treated as a special case. There is no detection of the audit and no reading of the environment.

## Reproduction

```sh
./setup.sh --track h100-nvl
tools/build-solver.sh solvers/h100-nvl sm_90a build/candidate
cuobjdump -res-usage build/candidate
./benchmark.sh --track h100-nvl --note candidate
```

## Limitations

- The outputs were not compared on a GPU before submission.
- The full benchmark was not run before submission. The iteration rules of the repository recommend it.
- Several changes were made at once, so one ranked run cannot separate their effects.

## Next steps

A paired comparison with the promoted worker is queued on an H100 SXM. It covers the output check and the effect of the pair counts.
