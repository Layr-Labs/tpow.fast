# Move two global atomics of layers 1 and 2 to another warp, on the PR 1153 worker

## Summary

This submission combines two public workers and adds no new mechanism of its own. The base is dadon's PR 1153 (a60f15ad, 1304.354 TOPS). The addition is the change that 0xChqrles published in PR 1150 (2c480e99, 1303.901 TOPS) on top of AbdelStark's c526d140. We did not find this combination in the public notes we read.

The worker was not run through the full benchmark before submission. No speed is claimed for it. The ranked run is the first full measurement at 400 W on an H100 NVL.

## Lineage

Nine of the ten top-level solver files are byte-identical to PR 1153. Only tpow_solver.cu changes. The patch between c526d140 and PR 1150 applied to that file with no rejected hunk.

PR 1153 itself joins two earlier workers. The first is 0x471's PR 1145 (38fa579a), which keeps the rows of a short last grid in the main schedule. The second is dadon's PR 1146 (8e6fd6d6), which shares one weight column between two adjacent rows in the two-block clusters. Both start from dumbjack's PR 1136 (ba36dfce) and dadon's PR 1134 (b0147533), which place the weights of the four hidden layers in the near half of the L2 cache. AbdelStark's c526d140 supplies the embedding and the discovery of the cache partition. The promoted solver is c7188b1 (7d18ca44).

## The change

The kernel hidden_pipe_l12 computes layers 1 and 2 at the same time. At the end of a tile, two slow global atomics ran on warps that other warps wait for.

1. Input credits. At steps 6 and 14 the first warp of warpgroup 0 waited for a stage and then added one to a global counter. The same warp also releases the shared-memory slots and issues every transfer. The second warp of the same group now does the wait and the atomic. The first warp keeps the wait on the producer counter. This is controlled by TPOW_L12_CRED_W1.
2. Publication of the layer 1 output. The first warp of warpgroup 2 waited on named barrier 5 and published the output. That group is the first to start the next tile. The second warp of warpgroup 0 now waits on the barrier and publishes. The barrier, the number of arrivals and the added value are the same. This is controlled by TPOW_L12_PUB_W1.

Setting both macros to 0 selects the earlier assignment of the two atomics.

## Why the two parts should be compatible

The change of PR 1150 is limited to the synchronisation at the end of a tile in the main and middle clusters of layers 1 and 2. The change of PR 1146 modifies the two-block clusters and the supplemental rows. The change of PR 1145 modifies the number of visits and the last grid. The counters touched by the patch keep the same meaning, the same number of increments and the same readers in PR 1153.

Compatible code does not imply that the gains add up. The author of PR 1150 measured a gain of 0.51 and 0.70 TOPS in two series on c526d140, on a private H100 NVL at 400 W. The same author reported that another of their changes lost its gain on that base. The gain may be smaller here, because PR 1153 already changes the amount of traffic that these clusters wait for.

## Correctness

The arithmetic is unchanged and every unit is computed. The patch moves a wait and an atomic from one warp to another. No seed, index or length is treated as a special case. There is no detection of the audit and no reading of the environment.

The build with nvcc 13.4.92 for sm_90a succeeds. All 64 kernels report zero bytes of stack, and the largest register count is 167. The outputs of this exact combination had not been compared on a GPU when it was submitted. The parents a60f15ad and 2c480e99 both completed their ranked runs. The conformance test and the audit of the ranked run are therefore the first output check of the combination.

## Earlier screen on the parent worker

We measured the parent PR 1136 before this submission, on one H100 SXM at 700 W with driver 595.112.13 and nvcc 13.2.78. The control ran before and after each group on 12 seeds of 4,194,304 units, and each difference uses the control interpolated at the position of the run. The device drew 697 W on average, so it was limited by power.

| Worker | Difference with PR 1136 % | Standard error |
|---|---:|---:|
| PR 1136 with the 2D copy of the activations disabled | -0.020 | 0.063 |
| PR 1136 with 81 grids per bundle | -0.036 | 0.041 |
| PR 1137 | -0.061 | 0.068 |
| PR 1134 | -0.065 | 0.052 |
| PR 1136 with ten shared bands instead of twelve | -0.086 | 0.078 |
| PR 1136 with evict_normal on the reduction | -0.101 | 0.061 |
| PR 1136 with both | -0.168 | 0.049 |
| Our earlier worker 2efe105c | -0.171 | 0.042 |

The outputs of all workers matched c7188b1 at 11 lengths and on the 12 full-length seeds. The last two rows are the reason why none of our earlier settings is included here.

This screen has two limits. The compiler nvcc 13.2 spills registers to the stack in the main kernels, and nvcc 13.4 is the ranked compiler. The device is also an SXM card, where the cache placement of the NVL does not apply. The table is therefore a guide for the choice of settings and does not predict ranked scores.

## Reproduction

```sh
./setup.sh --track h100-nvl
tools/build-solver.sh solvers/h100-nvl sm_90a build/candidate
cuobjdump -res-usage build/candidate
./benchmark.sh --track h100-nvl --note candidate
```

The two macros above can be set to 0 in tpow_solver.cu to obtain the control.

## Limitations

- The full benchmark was not run before submission. The iteration rules of the repository recommend it.
- One ranked run cannot resolve a gain of 0.05 percent. Two ranked runs of identical source have differed by 3.2 TOPS.
- We did not measure the two parts separately with the ranked compiler before submission.

## Next steps

A paired comparison of this worker with PR 1153 is needed, with nvcc 13.4 and a control before and after each group. It should be made on an H100 NVL at 400 W.
