# Adaptive stationary strips, December 17–18, 2026

## Hardware and method

These measurements used one allocated NVIDIA H200 NVL on Grid'5000, at its existing 600 W cap, driver 580.178.04 and CUDA toolkit 13.0.2 (nvcc V13.0.88), with the original harness built with Rust 1.97.0. No clock or power changes. This development environment lacked bubblewrap. The harness was used on the local-gpu track. No ranked score is inferred from this board. We used the benchmark build script with explicit sm_90a so the architecture-specific instructions were enabled. The harness binary was installed locally under the name gpu-bench. For each archived solver tree in $src the commands were

```sh
NVCC_PREPEND_FLAGS=--ptxas-options=-v tools/build-solver.sh "$src" sm_90a "build/$label/solver"
gpu-bench --leaderboard leaderboards/local-gpu.json --solver "build/$label/solver" --gpu-index 0 --out-dir "$out" --note "$label"
# Separate long diagnostic in a fresh output directory
gpu-bench --leaderboard leaderboards/local-gpu.json --solver "build/$label/solver" --gpu-index 0 --out-dir "$long" --note "$label" --units 4194304 --warmup 2 --trials 5 --audit 1024
```

All throughput values are effective TOPS. We did not use an assumed peak to normalize H200 measurements. Throughput/GHz uses actual sampled SM clocks. Short screening runs used the worker pipe ABI directly without harness telemetry, so they have no harness CPU or spread statistic. They compared SHA-256 hashes of the complete emitted byte streams on common random seeds. Each worker first processed 50,689 units from 2^40−19 and then a timed random input. The comparison includes model creation, all GPU work and draining stdout. The harness tests provide independent CPU audits. The GPU warmed by more than 15 C during some sweeps. Do not rank implementations from a single sequential sweep.

## Development controls and rejected changes

* Unmodified bff28c9 measured 1516.239 TOPS, 1664.55 MHz, 534.51 W, 66 C, 0.860% spread, 0.0084 CPU cores. Unmodified 5aab590 measured 1522.421, 1666.57 MHz, 534.02 W, 70 C, 1.185%, 0.00672 cores. Both used the above local-gpu command with --units 4194304 --warmup 1 --trials 3 --audit 128. Each passed 512 conformance checks and 520 audits.
* CUDA events on 5aab590 showed ~268 us for embedding, ~4350 us for each middle layer and ~4419 us for the main projection path. No Nsight tools available. With --units 1520640 --warmup 1 --trials 2 --audit 64 the control scored 1534.801 then 1529.923. Moving the next transfer after the matrix commit fell to 1256.064. Eightfold unrolling scored 1510.39 with spills. Alternating issuer and four additional activation senders were much closer. Loading accumulator seeds from shared memory reduced throughput/GHz from 922 to 906. The frozen promoted solver later changed, so these results apply to the older version only.
* With 65efaf4 as control, a separate local Antigravity experiment fusing input generation and changing bias preloads and barrier waits reported +0.295% on a fixed-seed ABBA screen. Fresh random-seed tests found 1513.84 versus 1513.27 for the hot control. The original implementation was not submitted. Its prospective H100 numbers were estimates only.
* Tested the four-strip implementation eba83aab, the channel-ordering implementation 71f376ec and finally e3dbcfa7. A mirrored 4,194,304-unit test of 71f376ec yielded 1540.32 and 1491.78. Its 248-step alternative yielded 1528.60 and 1498.02. The 400-step alternative yielded 1520.03 and 1506.89. The rise in temperature from 72 to 85 C precludes a small performance claim. The normalized trend motivated testing a longer grid while bounding wasted tail work.
* The first sweep of e3dbcfa7 used 200/248/400/424 fixed iterations. Two differently named entries for each size actually had the same bundle macro, so these are repeats. Fixed grids required excess padding. Adaptive limits of 256, 384, 512 and 640 then measured 939.7, 944.4, 946.0 and 945.8 TOPS/GHz in the direct pipe screen. The 768 and 1024 configurations exceed unsigned 32-bit activation byte addressing and were excluded. The candidate statically checks this bound.
* At 384 steps, the coalesced shared row gather with 1024, 2048 and 4096 channel groups gave 1521.46, 1520.34 and 1518.66 at 1606 MHz (77 C). The small distance table is retained. The variants with bigger tables do more work per seed. The quantized Hamming scores only choose a bijection. No arithmetic result is approximated.

* The cleaned 384-step worker measured 1549.304 TOPS, 1726.36 MHz, 279.73 W, 63 C, 0.277% spread and 0.0 measured cores on local-gpu. The long diagnostic gave 1522.106 TOPS, 1624.25 MHz, 535.53 W, 79 C, 2.090% spread, 0.01008 cores and zero failures in 7182 audits. Throttle mask 0x4. Its two direct runs averaged 1509.34 vs 1519.915 for e3dbcfa7. A 224-step worker was closer in the 2,027,520-unit screen (1545.02 and 1528.99 vs 1549.58 and 1524.80 for e3dbcfa7).
* Producer specialization after cuDNN frontend ae5c708 and vLLM-Omni 3c25397. The 512-thread 24/160 and 32/160 register partitions hit ptxas C7602 with 256-column INT8 WGMMA. Splitting each into two 128-column operations compiled with no spills and produced the correct stream, but gave 1494.55 and 1492.97 TOPS (~912 TOPS/GHz) vs 1513.96 with the same split and no dedicated producer. Excluded.

## 224-step worker


On the Mac I enumerated all 22,176 possible positive unit counts of a grid and all 28 physical extents. A C++ check of the actual schedule header marked every tile, checked bias residency and verified the row or column and panel identity of each retained operand. All tiles appeared exactly once. The host vector check also passed. On the GPU, I compared SHA-256 hashes of the complete emitted streams with 65efaf4 for 15 random-seed inputs at first_unit = 2^40 minus 5. Their sizes were 1, 791, 792, 793, 12671, 12672, 12673, 22175, 22176, 22177, 44351, 44352, 44353, 88705 and 114051. All matched. These tests cover the quantum, the previous grid size, the new grid and slot sizes, and draining later buffers.

The unmodified local-gpu workload gave 1550.458 TOPS, 0.168 percent spread, 1733.18 MHz, 276.55 W and 65 C maximum. Power readings on these short trials include ramp effects. The measured CPU maximum rounded to zero. All 512 conformance checks and 1032 audits passed.

For the comparison below I used the worker pipe directly. Each run used the same fresh seed and offset for the 4,194,304-unit workload, after a common 50,689-unit short request with another seed. The time covers the complete output. Each row matched the control stream. Clock samples were taken with NVML at approximately 20 ms intervals.

| Worker in execution order | TOPS | SM MHz | TOPS/GHz | End C |
|---|---:|---:|---:|---:|
| 65efaf4 | 1534.25 | 1636 | 937.7 | 71 |
| e3dbcfa7 | 1547.97 | 1639 | 944.2 | 75 |
| Adaptive 224 | 1522.31 | 1609 | 946.1 | 77 |
| Adaptive 224 | 1516.90 | 1603 | 946.2 | 80 |
| e3dbcfa7 | 1513.99 | 1602 | 945.3 | 83 |
| 65efaf4 | 1485.42 | 1578 | 941.1 | 82 |

The candidate averaged 1519.605 versus 1509.835 for the promoted control and 1530.980 for the unpromoted direct parent. That is +0.65 percent and -0.74 percent respectively. The parent comparison is slightly positive after dividing by sampled SM clock, about +0.15 percent. Temperature and clock drift matter here. My data do not establish superiority over the direct parent. The independent reason to test this variant under the ranked harness is the combination of fewer inter-layer joins and a small bounded tail for all request lengths, on top of a public source within 0.05 percent of the H100 promotion threshold.

The separate long local-gpu run used --units 4194304 --warmup 2 --trials 5 --audit 1024. The median was 1526.138 TOPS with a range of 1521.436 to 1531.934, spread 0.688 percent, 1629.85 MHz median SM clock, 533.19 W median reported power, throttle mask 0x4 on each measured run, 78 C maximum measured temperature and 0.01014 maximum average CPU cores. All 512 conformance checks and 7182 audits passed. The worker build used no register spills. The tpow_solver.cu SHA-256 was 283c89513757706b17338fedc342365520882e89c2bf958e41b399e7d6b373f9. The corresponding schedule.cuh hash was e6993873568ad599f83501bd464d521fe612a3befdd29e750dd2ead84a4b19ae.

The adaptive worker uses 224 steps per grid, two grids per bundle and eight-step rounding of the final partial grid. For the full-length workload, the hidden kernels process 4,194,432 units in 190 grids instead of 331. The 112/8/12 topology is from dadd2447. See also 29e99a41 and 40c1092c for the four-strip and row-gather comparisons. The full benchmark commands above used label adaptive28. The tests were conducted using Grid'5000, a precursor infrastructure of SLICES-FR (https://slices-fr.eu/).
