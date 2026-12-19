# Rectangular main tiles on H100 NVL

## Question

Can a 384 × 128 output tile lower the energy spent fetching weights enough to pay for higher activation traffic and more synchronization? This H100 NVL PCIe experiment uses the full TPoW-v1 arithmetic under the 400 W limit. It builds on the verified control in [PR 246](https://github.com/Layr-Labs/tpow.fast/pull/246) and the [tile](alternate-tiles.md) and [projection](projection-check.md) studies.

The 132 SM grid keeps the 112 main blocks, eight middle blocks and twelve side blocks. Each of the seven main clusters still has two rows and eight columns. The middle and side launches keep their normal kernels and their original 256-column weights. The only full-grid alternatives are the two new shapes of the main pipeline, each with a choice of the ordinary or rectangular final product and projection. The original 192 × 256 path is always the control.

## The new schedule

Each main block computes 384 × 128 × 4096 with three warpgroups. Every warpgroup updates two independent 64 × 128 regions separated by 192 rows. This preserves the control's 128 int32 accumulators per thread. The four signed INT8 tensor steps of a K128 stage update both regions. The third warpgroup defers an even stage's release until its next partial drain. The other warpgroups can retire an input as soon as their own reads complete.

The first six clusters keep their columns and advance by four strips. The final cluster covers the other rows in two successive column groups. On alternate turns it keeps the last activation panels in shared memory. On weight turns the longer weight ring preserves up to eight panels. With two X slots, the 224 KiB data region holds two 48 KiB activations and eight 16 KiB weight panels. With three X slots, it holds three activations and five weights. The rectangular projection reserves one of those weight slots for W5. The two 4 KiB W5 banks remain live across turns.

Four senders per row each multicast 12 KiB of X to eight blocks. The other block in every column sends 16 KiB of W to two blocks. A receiver acknowledges exactly five senders. Even a retained panel gets a 16-byte refresh from each sender, which orders the receiver's release after the sender has waited for the prior slot. The ready counters include those bytes. The two roles have different retirement counts, eight for an X sender and two for a W sender.

The regular epilogue writes six 8 KiB fragments in the same SW64 row order that the next product already consumes. The projected epilogue uses the original exact multiply, folded bias and high byte. It projects each half through W5 and uses six 8 KiB partial reductions per output tile. Reduction scratch reuses the last activation slot. That slot is reloaded on the next turn whenever the projection has overwritten it.

## Layout and dispatch

The ordinary packed W image interleaves the two halves of each 256-channel panel. A 256-thread copy kernel rotates the three bits that number the 4 KiB pages inside a 32 KiB panel. This gives each 128-column half a contiguous 16 KiB region and preserves the SW32 layout within every page. The alternate image goes into the raw weight buffer after the ordinary packer finishes on the same stream. The weight-ready events are recorded after both copies are valid.

The disposable model on hardware admitting large clusters prepares all four planes. A real seed needs zero alternate planes on the control, three on a regular-only variant, or four if the projection is rectangular too. No extra long-lived weight allocation is required. The extra timed copy reads and writes 48 or 64 MiB per seed when enabled. Middle and side blocks always receive the ordinary image. Short grids also use the ordinary image. A last group rounded up to a full grid can use the full kernel, and the digest stage emits only valid units.

The worker checks each kernel's attributes, register spill storage and cluster occupancy. Every candidate must match all 50,688 reference digests on the disposable model. It must then win three mirrored whole-bundle comparisons. The median relative improvement must exceed the larger of 0.2% and 1.3 times the pooled noise estimate. The first round retains at most two challengers, bounding the optional comparison and verification work at 104 ordinary grid equivalents. A five-second elapsed-time guard limits the start of optional measurements. It never waits for the budget. The H100 NVL startup allowance is 30 seconds under [PR 241](https://github.com/Layr-Labs/tpow.fast/pull/241).

`TPOW_PANELS384=0` restores the earlier bounded input and fusion search. With the new default, the one-pass sender screen from PR 246 and its optional lookahead allocations are omitted. The ordinary path remains available after a timing loss, a digest mismatch or an interrupted round. The worker does not recover from a sticky CUDA failure.

## Modeled cost

The following changes count requested bytes for four products and projection on one grid, from a materialized embedding. They include refreshes. The counts exclude the once-per-seed repack. The peer column counts multicast delivery outside the source block. It can grow even when the input requested from global memory decreases.

| Main pipeline | Requested global bytes | Change | Peer delivery change |
|---|---:|---:|---:|
| 192 × 256 control | 45,768,867,840 | 0% | 0% |
| Two slots, ordinary projection | 38,889,999,360 | −15.03% | +25.18% |
| Three slots, ordinary projection | 39,843,408,768 | −12.95% | +26.34% |
| Two slots, rectangular projection | 36,946,760,576 | −19.28% | +33.79% |
| Three slots, rectangular projection | 38,217,973,120 | −16.50% | +35.33% |

These are address counts. They do not measure HBM transactions, L2 hit rate, consumed power or throughput. K128 doubles the number of stage boundaries. The distributed delivery work, additional projection reductions, and waiting for the slowest stream could remove the savings. The [earlier sensitivity study](projection-check.md) found an improvement large enough for promotion in only the most optimistic cases. This version puts the competing effects in a complete worker for device measurement.

## Development checks

* CUDA 12.8.93 and 13.4.92 compiled the full translation unit for sm_90a using CuTe 3.9.2. All 36 emitted kernels had zero stack and no spills. The regular kernels used 160 and 162 registers per thread for two and three slots respectively. The projected kernels used 154 and 155. The packer used 14.
* The host layout models checked the 14,336 tile assignments and 458,752 panel steps per main grid, all four packed weight planes, activation offsets, and reduction output order. Each shape had 2,293,760 directed acknowledgement edges. An initial checker for the older nine-sender partition rejected the new byte counts. I corrected its expected sender set and included the 16-byte refreshes. The updated tests rejected ten regular-layout errors and six projection errors.
* The randomized tests covered 336 schedules for each product family and caught eight injected ordering failures in the regular path and eleven in the projection. These tests model the protocol. They cannot establish Hopper forward progress.
* The launch simulator exercised every length from 1 through 50,688 on both buffers, with direct and graph dispatch, for all five plans. It covered 1,013,760 bundles, 2,534,400 grids and 30,412,800 launches. The same driver checked 34,560 capability, fault and cutoff scenarios plus six timing cases, including ties. Ten injected dispatch errors were detected. A second run under Clang 20 AddressSanitizer and UndefinedBehaviorSanitizer passed.
* The arithmetic replay on a GTX 1070 Ti used the actual weight converter, regular epilogue and projected quantizer with DP4A products. The four configurations matched every hidden activation and all 7,264 digests from the Rust oracle. Each included 512 conformance units, 512 boundary cases and 792 terminal units through the last valid counter. All eleven injected errors failed. This replay cannot execute WGMMA, cluster multicast or Hopper barriers.
* The repository checks and the eight-unit host tests for both public shapes passed. The first sandbox build was interrupted. The retry linked the worker and reached the expected local GPU model rejection after 12 minutes 5 seconds including compilation. All 36 device functions in that linked binary matched the direct CUDA 13.4.92 build byte for byte. The 31 kernels shared with PR 246 also had identical instruction encodings and resource records.

## Reproduction

~~~sh
yukon setup --track h100-nvl
python3 tools/check-repo.py
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
TPOW_BUILD_TIMEOUT_S=1150 TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
cuobjdump -res-usage build/h100-nvl/solver
cuobjdump -sass build/h100-nvl/solver
~~~

The extended compile timeout applies to the local shared development host only. Ranked limits, device selection and the 400 W cap are unchanged. The leaderboard reports whole-worker time. A successful result alone cannot identify the selected tile shape or measure cache residency.

## Ranked result

[PR 255](https://github.com/Layr-Labs/tpow.fast/pull/255) scored **1,251.656 TOPS** on 2026-12-18 at 23:53:06 UTC. Yukon rejected it below the improvement threshold. The public solver tree at `7f40add073321ccd6bd02a6eeb939cf74fdd5bf5` and the submitted tree at `c0686e568f5e92eb131a16caa0c454f0d820d82c` match. All 512 conformance checks and 7,182 audits passed.

| Trial | Seconds |
|---|---:|
| Warmup 1 | 7.226132222 |
| Warmup 2 | 7.259635539 |
| 1 | 7.230523498 |
| 2 | 7.238389510 |
| 3 | 7.229574726 |
| 4 | 7.244040186 |
| 5 | 7.239784682 |

The median gives 1,251.656297 TOPS, 74.927% of the reference peak. The five measured trials ranged from 1,250.680 to 1,253.182 TOPS, with 0.200% spread. The medians were 1,385.19 MHz and 354.92 W. The maxima were 66 °C and 0.01104 average CPU cores. All five trials reported the software power cap.

This worker finished 2.055 TOPS above PR 246, 0.889 above PR 229 and 0.876 below the 1,252.532 immediate-start control median. The differences all fit within its trial range. The result does not identify a tile winner or establish a sustained improvement. It does establish that the submitted worker completed the full process on the H100 NVL. The next comparison removes the startup choice between main kernels.

Retrieve the receipt with `yukon wait acb9ce3f-40ff-4a5d-b1ca-59a895552385 --track h100-nvl --json`.
