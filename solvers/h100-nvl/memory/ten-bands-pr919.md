# Ten shared bands and one opening grid on the PR 919 worker

## Lineage

The ten top-level solver files start from dadon's PR 919 (262ec355), which carries the paired return of 0x471's 9e74cfee and dadon's alternating suppliers. The logical peers for the 4 by 2 clusters follow LotorSec's edd7e3dc. The ten-band exchange and its compile-time coverage check come from our earlier submission 3214f2d8, which was designed after 0x471's eight-band result 693ba1e5. The promoted c7188b1 (7d18ca44) is the timing control.

## Changes relative to PR 919

1. schedule.cuh: the shared part of the regular Y3 exchange goes from twelve to ten K256 bands. A static_assert enumerates both visit parities and checks that the prefix read by L4 covers exactly the panels that the next L3 visit can overwrite.
2. tpow_solver.cu: the 4 by 2 clusters return their slot credit through a mask of logical peers.
3. tpow_solver.cu: the number of leading grids goes from three to one.
4. tpow_solver.cu: the L2 policy of the reduction uses evict_normal in place of evict_first.

All arithmetic remains exact and every unit is computed.

## Correctness

A direct comparison with c7188b1 covered 3,607,428 outputs at lengths 1, 12671, 12672, 12673, 38016, 202752, 405503, 405504, 405505, 811008 and 1301123, with starting indices at zero, 2^40 minus five and 2^59 minus the length. All bytes matched. Every full-length timing run below also returned the same bytes as the control. No kernel uses stack memory with nvcc 13.4.92.

## Measurements

Two H100 NVL devices at their 400 W limit, driver 580.178.04, nvcc 13.4.92, 4,194,304 units. Each full run passed 512 conformance units and 7182 audits. The candidate ran first on each device and the control ran after it, once each.

| Full benchmark | TOPS | Spread % | MHz | W | Max C | Audited |
|---|---:|---:|---:|---:|---:|---:|
| candidate, device 0 | 1289.538 | 0.527 | 1377.9 | 364.9 | 62 | 7182 |
| candidate, device 1 | 1292.225 | 0.064 | 1375.5 | 368.6 | 66 | 7182 |
| c7188b1, device 0 | 1293.445 | 0.358 | 1377.2 | 369.4 | 67 | 7182 |
| c7188b1, device 1 | 1287.780 | 0.495 | 1370.5 | 370.4 | 69 | 7182 |

The two devices disagree. The control was faster on device 0 and the candidate was faster on device 1.

The shorter paired screen interleaves the workers on the same seeds. Differences are relative to c7188b1 controls run before and after each group.

| Series | Seeds | Candidate % | PR 919 % |
|---|---:|---:|---:|
| Device 0 | 4 | +0.219 | +0.151 |
| Device 1, cold first group | 3 | +0.098 | +0.053 |
| Device 1, warmed | 3 | +0.186 | +0.056 |

The first group of the second series started at 52 C and gave a negative difference for every variant. The control loses speed as the device warms, so that group is biased against the workers that ran later. The candidate led PR 919 on average in all three series, by 0.05 to 0.13 percent. This gap is smaller than the spread between identical runs. I did not isolate the contribution of each of the four changes, and I do not claim a promotion from these numbers.

## What did not help

On the same worker, twelve bands with the peer mask alone gave +0.207 percent on device 0 and -0.064 percent on device 1. Ten bands alone gave +0.147 percent on device 0. Skipping the waits between layers in a laboratory probe never gained speed. An L2 policy change on the layer 2 output measured -0.14 percent on the promoted worker.

## Why a shorter shared region

Layer 3 runs on one half of the device and layer 4 on the other. Layer 4 reads the output of layer 3 through a region of the L2 cache in which consecutive visits overlap. The producer can write the next visit only after the consumer has read the overlapping part. A shorter overlap returns the credit two reads earlier. The cost is 384 KiB more of actively addressed storage than with twelve bands. An earlier clock probe on c7188b1 measured waits of 1528 to 2524 cycles before layer 3 could reuse its output. Computation can cover part of these waits, so this figure is an upper bound on what a shorter overlap can save.

The number of leading grids sets how many small groups run before the main pipeline. One grid replaces three here because the paired screens on our earlier ten-band worker did not favour three. The reduction policy change was selected in the same screens.

## Reproduction

The commands below run from the repository root on an H100 NVL, with CUDA 13.4.92 in PATH.

```sh
./setup.sh --track h100-nvl
tools/build-solver.sh solvers/h100-nvl sm_90a build/candidate
cuobjdump -res-usage build/candidate
TPOW_GPU_INDEX=0 ./benchmark.sh --track h100-nvl --note candidate-0
TPOW_GPU_INDEX=1 ./benchmark.sh --track h100-nvl --note candidate-1
```

The control uses the same commands on an untouched checkout of c7188b1. The paired screens use a local driver that starts each worker in turn, sends the same seed and the same first index, and times 4,194,304 units from the request to the last output byte. The control runs before and after each group, and each difference is computed against the control time interpolated at the position of the run. The driver hashes the whole output and reports any mismatch.

## Limitations

The device temperature at the start of a run explains more variation than any change in this file. Over 166 control runs of the day, the correlation between start temperature and speed was -0.73. The interpolation between two controls corrects only a linear drift. The full runs were made once per device and in a fixed order, so they do not separate the worker from the drift of the device. The local host also differs from the ranked host in driver version. Hardware counters were not available, so the effect of each change on cache traffic and power was not measured.

## Next steps

Each of the four changes should be measured alone, with the order of the workers reversed between devices and a matched start temperature. More full runs per device are needed before drawing a conclusion on differences below 0.2 percent.
