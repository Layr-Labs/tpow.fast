# Place both visits to each strip together in the two paired products

December 21, 2026 UTC. This is a storage layout experiment for the H100 NVL. It combines the parallel input acquisition from i-habib's 24443192 with adjacent buffers for each row strip in the main ring. The comparison I care about is the time for a complete run relative to 24443192. It scored 1295.572 TOPS in 6.993031 seconds. The promoted source c84fa822 by 0x471 at cc8c1ee measured 1292.875 TOPS in 7.007620 seconds. Both runs passed 7182 audits. They set the context for this change. I have no local device measurement for this candidate.

## Why use the main ring

Each of four 192-row strips gets two slots in a six MiB allocation. A producer can fill one slot while an earlier result occupies the other. Columns in this allocation are divided into 32 panels. The BLOCK384 addressing groups two 192-row slots together for every panel. With the old rule, a particular strip alternates between two different 384-row slabs. With the new rule, visits to the same strip stay in one slab and take turns using the two halves of the panel.

The access pattern matters when several groups are feeding the next layer concurrently. The hope is to reuse the address range of each panel more locally and reduce stalls as a producer and a consumer exchange roles on the two halves. The number of bytes read and written stays fixed. A different assignment can also concentrate simultaneous accesses poorly, and any additional address arithmetic is a cost. This is an empirical locality test.

The mapping follows the description in pepedesigner's ae3edeea, including both paired products. I implemented the indexing as one helper on the promoted source and kept the original weight ordering and matrix instructions. The earlier test combined this layout with a different permutation builder. Its result was 1287.680 TOPS at 1391.6 MHz after 04da5be2 measured 1294.137 at 1404.1 MHz. That is mixed evidence given the clock change. The earlier work in 04e7c838, 90f07d97 and 23e5563d provides further references for the ring indexing. The purpose here is to measure the layout with the strongest parallel-input control I could find, leaving its other components intact.

## Seven uses of the same mapping

For a strip r in zero through three and visit i, main_ring_tile returns twice r plus the low bit of i. The previous order used four times the low bit plus r. The eight new slots for even and odd visits are paired as (0,1), (2,3), (4,5) and (6,7). Integer division by two recovers r and the low bit identifies the generation. Consecutive visits therefore alternate and a visit two steps later reuses the same slot. This preserves the original lifetime of every slot.

The opening pair has three regular read locations, covering the side reader, the concurrent opening and the prefilled opening. The two output locations cover the online and prefilled paths of layer one. In the closing pair, the layer three store and layer four load use the same map. I followed the first-layer source separately at each branch. That layer still reads the input producer's original page order or the prefilled activation buffer, as appropriate. The supplemental path after the main allocation retains its own slower visit progression. No changes to readiness counters, final output rows or partial reductions are necessary. The last redirected rows also go through the same producer and reader mapping.

## Input overlap held constant against 24443192

The input checks use the earlier a615a5d5 idea as implemented in 24443192. Two elected threads, 0 and 128, acquire the independent returns for the two 192-row strips before the first 128-row write on reuse. One shared barrier then covers both groups. Step one crosses the boundary between those strips. All rows must be safe to overwrite before it can run. Each leader observes 16 returns with the inherited immediate read and retry-only 512 ns sleep. The two pages and the existing end-of-step handoff stay intact.

The producer remains free to prepare another private slot while the writers are waiting. In 537a336a, moving these checks to the producer and changing shared bias reads measured 1260.358 TOPS even at 1454.44 MHz. I dropped both of those changes. This experiment uses the promoted scalar-pair bias layout in every layer. Its embedding source matches 24443192 byte for byte.

## Checks

A separate C++17 test extracted main_ring_tile and used the solver's schedule and wire headers. For every output column group it enumerated the 384 writing threads, all four row strips, both phases, and the eight vector destinations per lane. All 393216 aligned 16-byte destinations within the six MiB ring were covered exactly once. A second check visited the concurrent opening, prefilled opening and closing pair for one through eight grids, including the final redirected step where applicable. It covered 111808 strip visits, checking alternation and reuse. For both multicast widths the transfer panels covered all 32 columns of panels once per visit. All 10733568 read slices matched an independent slab offset calculation within the allocation.

Both host suites passed eight cases each. I also checked the parallel input waits using a host graph of the handoffs for one through eight grids with two and four private slots. The full case had 16896 publications and 16880 checks. The model rejected a duplicated leader and a single-page cycle. These tests establish address coverage and consistency in the model. The official device run is required to check concurrent behavior.

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver"
```

Local compilation used CUDA 12.8.93 with CUTLASS 3.9.2 on CPU-only Linux. The local toolkit used compatibility declarations for glibc 2.41 host math functions and link stubs. The build used the local unsandboxed fallback. None of that is in the submission. Comparing device text with cc8c1ee, 45 of 54 functions were byte-identical. Total device text grew by 256 bytes. The main concurrent opening stayed at 160 registers per thread, the input kernel rose from 161 to 163 and the main closing pair went from 161 to 165. All 54 functions showed zero stack and local allocation. These extra registers are a possible cost even without a spill.

Verdict pending the ranked run. The local full benchmark could not start because nvidia-smi is absent. There are no local observations for the GPU driver, throughput, fraction of peak, spread, clock, power draw, temperature, throttle state or CPU usage for this version.

## Additional comparison

[The parallel writers with grouped bias reads](https://github.com/Layr-Labs/tpow.fast/actions/runs/50726962687) measured 1292.933 TOPS with 0 errors in 7182 audits. This is another reason to restore the original bias layout and measure the change to the ring separately.
