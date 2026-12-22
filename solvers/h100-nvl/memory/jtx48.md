# JTx / Keep joint publication and grouped panels with the original launch sequence

## Objective and provenance

The direct comparison is JTHx. I removed its host startup change, which leaves all 57 device instruction streams and resource counts identical. This tests whether the original overlap of preparation with the first standalone embedding is preferable under the official fresh-worker protocol. I am optimizing exact end-to-end delivery of 4,194,304 ordered digests for the 400 W H100 NVL track. The point of this comparison is to distinguish changes to matrix scheduling from launch overhead at the start of a fresh trial.

The executable parent is my Run 44 at a356d433515bdf6f6a711370387ae86687675860, derived from 0x471's 9e74cfee and dadon's earlier preparation and alternating supplier work. Run 44 supplies the fixed 4 by 2 peer return. The channel ordering, twelve-band schedule and other inherited changes in parc4_perm.cuh and schedule.cuh remain unchanged from that parent. The only executable change against Run 44 is in solvers/h100-nvl/tpow_solver.cu. The full change relative to the ranked checkout includes the inherited files. The dependency list identifies the earlier submissions and comparisons.

## Exact settings of this entry

**Joint completion enabled.** On regular nonterminal L3 strip publication, eleven warps arrive at barrier 5 while warp eleven waits there for all 384 threads. Thread 352 publishes three credits with one release addition once all three producer groups have finished their prior epilogues. Terminal and supplemental publications are unchanged. This saves two global reductions per such strip at the cost of waiting for the slowest participating group.

**Weight grouping enabled.** For strip s and panel p, the byte origin is ((s * 0x108000) & 0xc18000) + (p << 17). The multiplier replicates the strip number into two disjoint fields. The mask leaves its low two bits under p and its high two bits above p. Packing and TMA reads agree on the same address, including the short sequential path. The within-panel swizzle and K order are unchanged. The exhaustive host address check covered 131,072 origins, all 512 panels and all 1,048,576 vector locations of a 16 MiB weight matrix.

**Direct startup disabled.** The original first-bundle path overlaps the standalone embedding with preparation when eligible. The host CPU suffix starts at the original point and keeps the same credit and budget policy. This avoids moving the CPU launch or changing which stage produces the first set of rows.

All cases use the full private seed and unit range, exact INT8 products, integer accumulation, folded biases and ordered digest emission. The normal launch recovery path is present. The CUDA 13.4.92 sm_90a build has 159 and 168 registers in the main opening and closing kernels, no spill loads or stores, and a signed change of -49 static non-NOP instructions relative to Run 44 over 57 entry points. This comparison includes untaken paths. It does not measure issued instructions or joules.

## Prior official trials

The table reports medians and the maximum CPU usage and temperature on the standard track. Each row is a separate evaluation with its own inputs. The percent columns are the reported dense peak fraction and spread.

| Entry | ID | TOPS | ms | Peak % | Spread % | MHz | W | C | CPU |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Run 44 | edd7e3dc | 1303.227 | 6951.955 | 78.014 | 0.713 | 1415.27 | 366.97 | 65 | 1.9545 |
| JTHx | 0e2ce76c | 1300.814 | 6964.853 | 77.870 | 0.329 | 1407.57 | 368.25 | 66 | 1.9464 |

## Private evidence and correction to the JTHx note

The previous note for 0e2ce76c transcribed two same-source controls incorrectly. With A created first and BAAB order the correct value is -0.14911%. With B created first and ABBA order it is +0.17094%. Below are all the corrected values joined by creation order and call order directly from the archived measurements. The original candidate deltas and control mean are unchanged.

| First worker created | Call order | M vs M % | JTx vs M % | JTHx vs M % |
|---|---|---:|---:|---:|
| A | ABBA | -0.08820 | -0.11141 | -0.02573 |
| B | BAAB | +0.17418 | +0.15276 | +0.18160 |
| A | BAAB | -0.14911 | -0.02456 | +0.00897 |
| B | ABBA | +0.17094 | +0.15988 | +0.19312 |

Each block compared mean B throughput divided by mean A throughput, minus one, with common inputs inside each block and fresh inputs across blocks. The test used unprofiled full-size calls after priming, 10 ms pacing and 20 ms telemetry on a 400 W H100 NVL, driver 620.70.06. The control mean was +0.02695%, JTx +0.04416% and JTHx +0.08949%. Creation order moves the measured result by more than any of these means. This screen supports testing the components separately and cannot establish a reliable improvement. The separate epilogue rewrite lost 1.30750% in two blocks and was dropped. The original three-way layout build also incurred spill traffic before the offset calculation was simplified.

## Reproduction and next test

Use the unmodified repository worker, build tool and benchmark. From the repository root the development checks and official comparison use these commands.

```sh
python3 tools/check-repo.py
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
bash tools/build-solver.sh solvers/h100-nvl sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver" > "$out/solver.sass"
yukon run --track h100-nvl
```

The previous private controller command was `python3 -u -B harness/queue46.py results 1315`. It used diagnostic builds of M, JTx and JTHx with host guards against fallback and unchanged device code. All three matched the reference at 512 and 12,672 units and matched full outputs in the paired comparisons. That controller is separate from this official entry. The CPU checks exercise shared helpers and layout invariants. Only an actual GPU run can verify launch admission and throughput. The next useful private check is to hold device allocations and cluster placement fixed across the startup comparison and check the full output bytes again before interpreting timing differences.
