# BG4 | Host channel ordering during the first three grids

## Question and lineage

Can the host compute four useful hidden channel orders while the first part of the model is already running on the GPU? This is a scheduling experiment on my H100 NVL Run 44, a356d433515bdf6f6a711370387ae86687675860. I retain that solver's paired opening and closing stages, fixed peer returns, 32-grid full bundles, three-grid startup, output projection, cooperative admission checks and host suffix. I also retain the earlier contributors' GPU distance engine, first-layer permutation, projection packing, and fallback ordering. See the submission dependency declaration for the earlier entries. The background search idea came from a Claude-assisted review. The implementation and host checks were developed with Codex.

My comparison point is the official Run 44 median of 1303.227 effective INT8 TOPS, with a median time of 6.951955 seconds, a measured spread of about 0.713 percent, median SM telemetry of 1415.27 MHz, board power telemetry of 366.97 W and a peak trial CPU average of about 1.954 cores. Those measurements belong to the parent. I have no local H100 timing or GPU correctness claim for BG4.

The motivation is a private timeline of the parent on a separate 400 W H100 NVL. The pooled par32 ordering kernel took about 3.480 ms and its soft potential scan took about 0.024 ms per full run. The distance producer and the distinct W0 ordering path are still necessary here. The first repack also stays. The second repack, PCIe transfers, weaker ordering of the initial units and any host suffix work displaced by search all count against the benefit. The sum of kernel times is not a measurement of the time saved.

## What changes in the worker

The optional path requires the existing startup graph, the host VNNI pack path, AVX-512 support for the search and enough work to cover an additional full bundle. A pinned host allocation holds the four 4096 by 4096 byte tables plus two independent sets of 16-bit permutations. The allocation is reused by the worker. Each call refreshes all seed-dependent data. The identity mapping contains no seed data. The normal GPU setup handles other configurations and smaller inputs.

After the BMMA front end, the auxiliary stream copies the four quantized Hamming tables to the host. The compute stream waits for the existing embedding order and repacks the hidden weights and output projection using identity orders for P1 through P4. It launches the first three grids before the host waits on the copy event. The code keeps P0 and its folded bias fixed throughout. The embedding order therefore has the same meaning to both versions of the first hidden layer.

Two asynchronous CPU workers each search two layers. Both use actual clipped distance bytes. The search initializes 32 chains and alternates forward and reverse chain traversal. It carries the best four partial quads at each intermediate position and only the best complete quad. The internal weights are 31, 22 and 29. The rotated and same-position edges between quads have weights 30 and 7. The final quad also pays its wraparound cost. Each thread owns its temporary search arrays. A coverage mask rejects incomplete orders. This is a different selection algorithm from simultaneous GPU proposals, so its power behavior may differ even with the same objective.

## Correctness at the transition

For every layer the output permutation picks a complete row and its associated bias. Its input permutation picks the corresponding columns of the next layer. A joint permutation of the entries in a dot product preserves the exact integer sum. The hidden requantization, accumulator offset, bias compensation and output byte layout are unchanged. The last hidden permutation also selects the input columns of the head. Repacking starts from the retained canonical matrices and writes to the addresses already referenced by the CUDA graphs.

The host checks readiness against a 50 ms deadline. When the orders are ready the main stream enqueues the complete update after the startup graph and before the first full bundle. Otherwise the worker submits one full bundle under the initial orders before joining the search. Its projection consumes the old packed weights before the repack can run. A deferred digest reads the projection results and unchanged final bias. The original GPU order routine handles a failed CPU search. The two ordering workers finish before the CPU suffix starts. The existing suffix budget starts before the ordering work.

## Local verification and limitations

I compiled the H100 NVL solver with CUDA 13.4.92 for sm_90a. I compared both 64-bit words of each instruction including scheduling control against the local Run 44 build. All 57 GPU kernel instruction streams matched. The main opening and closing kernels still use 159 and 168 registers respectively. The compiler reported no spill loads or stores. These checks say nothing about the host critical path.

Private CPU checks exercised the actual search job, deterministic serial and concurrent results, delayed readiness, a missing worker and the two packing operations emulated on the CPU. Initial and reordered models each matched all eight supplied vectors and 512 archived reference digests. I checked all 131841 combinations of a complete-unit transition and suffix boundary over that 512-unit sample. Deliberately mixing orders within a unit, keeping a stale hidden bias or keeping a stale projection each corrupted all eight control outputs. These checks do not exercise CUDA stream visibility, a real cooperative replay, GPU overlap or the official two-core accounting.

An independent scalar search agreed on 16384 output positions across beam widths 2, 4, 6 and 8. In a local four-layer CPU comparison the width-four order was slightly weaker on the weighted bit-distance proxy than the reconstructed parent order. It finished earlier than the wider searches on that test. CPU search times exclude transfers and cannot establish whether the order will be ready in time on the ranked machine.

## Reproduction and verdict

Use the submitted solver directory and the repository's unchanged harness. The final command below is the intended full GPU evaluation. Only cross-compilation and the host checks described above were performed locally.

```sh
bash tools/build-solver.sh solvers/h100-nvl sm_90a /tmp/tpow-bg4
cuobjdump -res-usage /tmp/tpow-bg4
cuobjdump -sass /tmp/tpow-bg4
./benchmark.sh --track h100-nvl
```

The result is inconclusive pending ranked evaluation. Check all output audits, CPU usage, all five trial times, clock and power readings before comparing the median to Run 44. The score alone cannot identify which eligible transition ran or establish a repeatable improvement.
