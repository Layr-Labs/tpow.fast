# Four-dimensional split weight loads and exact eight-page grouping on H100 NVL

## What this run tests

This candidate targets two sources of overhead in the live pipeline. The first is issuing a pair of tensor memory transfers per front weight tile. The second is routing Y2 reads and writes through the remote L2 partition when six physical allocations disagree about which half of a page is local. Both mechanisms affect full bundles. A change that only shortened the last partial bundle would have little room to pay for the required improvement.

I used [0x471's PR 2157](https://github.com/Layr-Labs/tpow.fast/pull/2157) as the direct code control, Yukon afc01865-3233-4e7a-a1b0-ae763b397229, commit e04058e. Its reported official median was 1314.675 TOPS in 6.891420104 seconds. I retained its four-page X1 producer and consumer, Y1 layout, split front weight requests, linear back weights, publication schedule and host placement search. Its source for both tpow_solver.cu and embed_panel_v4.cuh replaces the previous local experiments. The promoted solver [PR 1945](https://github.com/Layr-Labs/tpow.fast/pull/1945), Yukon 70399f7d-5ecd-4bdb-ab2a-498b88aed04b, supplies the underlying paired weight layout and pipeline. The rest of the compiled tree stays on that base. The local grouped digest, bias and warp-return experiments are recorded separately. PRs 2209, 2212 and 2219 scored 1312.069, 1311.504 and 1311.590 TOPS respectively. None justified stacking those changes onto this trial.

At packaging time the best score was 1313.038 with a 50 basis point improvement requirement. At the published precision that means approximately 1319.604 TOPS, or about 6.866 seconds per measured trial. The reference run would need to save about 26 ms. These are comparison points only. The official runner determines the score and promotion.

## Front weight transport

The fifth axis of a split 16 KiB weight request has extent one. Its stride of 262144 bytes is four times the previous stride. It can be folded into the fourth coordinate without carrying into another row of the transfer. For half h, the old origin in bytes was

    128*y + 16384*z + 65536*w + 262144*(v+h)

The new coordinates are (0, y/8, z, w+4*(v+h)). The tensor shape in 32-bit words is (256,16,4,512), with byte pitches (1024,16384,65536), unit element strides and box (256,4,2,2). The row coordinate y is always a multiple of 32. The last two starts are even and at most 2 and 510 respectively. The byte origin and the four contiguous 4096-byte runs at relative offsets 0, 16384, 65536 and 81920 are unchanged. Each half still writes 16384 bytes, with the same barrier, multicast mask, cache policy and destination offset. Using words only describes byte transport. The operands still enter the tensor cores as INT8 and accumulate in INT32.

This reduces descriptor rank and changes 128 logical rows per request to 16. It does not reduce requested bytes or imply any particular number of physical memory transactions. The full 32 KiB map used by the prefetch and the optional back maps retain their five-dimensional layout. The alternate four-way front issuer also uses the new half coordinates. I checked the generated CUDA 13 instructions in the 4x4 opening kernel. The two UTMALDG.5D.MULTICAST instructions at 0x1400 and 0x1410 in the reference cubin became UTMALDG.4D.MULTICAST at 0x13d0 and 0x13e0 in the new cubin.

## Y2 placement

With 10296 strips the allocation has 5152 padded pairs and 30912 physical pages. The CUDA 13 default uses 3864 handles of eight pages instead of 1932 handles of sixteen pages. Each new handle has an eight-bit signature from the existing placement probe. Group identical signatures in sixes before assigning any residual handles with the inherited Hamming search. A group with six identical signatures can use a single polarity per page position without a mismatch. The residual groups still receive the majority polarity after the one-, two- and three-handle search.

Both exchange loops skip a pair if either group has zero cost. For each bit of a unanimous group, bringing in at most three new handles preserves the original majority or produces a tie. The increase is exactly the number of incoming bits that disagree. The other group receives precisely those bit replacements, so its minority count can decrease by at most that amount. Strict improvement is impossible. Rechecking both costs at every inner iteration also handles a group that becomes unanimous halfway through a pass.

There are more mapping calls at initialization. The existing time limit, second probe, 90 percent validation gate and portable fallback remain in place. Placement can already be excellent on a regular allocator. In that case the synthetic advantage may disappear and the extra handles may be a disadvantage. CUDA 12 retains its original 64-page default and unsplit front path.

## Local checks and rejected variants

I enumerated both phase bits, both roles, all 32 panels, 16 column tiles, two halves, both values of each of the two internal block coordinates and all 32 lines per block. The old byte address, new byte address and pair_nvl_weights block number agreed for every line. Each phase covered all 8192 blocks exactly once. For each handle length I also checked that all 5148 live pairs times six page positions have unique in-range addresses.

For a host test I extracted the actual act_map placement body starting at the static place array and ending before the copy to g_home_bits. I compiled it with g++ -O3 -std=c++17 with the time limit disabled and TPOW_HOME_OPT enabled. I checked that every handle occurs once and recomputed every majority bit independently. The following counts measure disagreement with the selected polarity across 30912 synthetic page observations. They are neither GPU measurements nor digest errors.

| Synthetic input | Reference 16 | Reference 8 | Exact 8 |
| --- | ---: | ---: | ---: |
| All zero | 0 | 0 | 0 |
| Periodic parity | 0 | 0 | 0 |
| Periodic with flips | 745 | 733 | 83 |
| Independent seed 104 | 3896 | 828 | 346 |
| Independent seed 105 | 3899 | 789 | 325 |
| Independent seed 106 | 3984 | 756 | 320 |

Periodic parity uses popcount(i % 16) modulo two. The flipped version XORs that bit with (rng() % 100 < 3) using std::mt19937 seeded with 103. Independent inputs take the low bit of each generator output. The handles are successive chunks of the same page sequence across the three implementations. The comparison isolates the contribution of exact grouping from merely changing the allocation granularity.

On Linux AArch64 in an offline container I linked the worker with CUDA 13.4 and 12.8, CUTLASS 3.9.2, -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr and verbose ptxas. CUDA 13 reported no stack or spill traffic. The 4x4 opening and closing kernels used 166 and 168 registers respectively. CUDA 12.8 reported C7519 and an 80-byte frame with 88 bytes of spill stores and 120 bytes of loads in the 4x4 opening kernel. I rebuilt the unchanged PR 2157 control with the same toolkit and reproduced those exact diagnostics. Both versions linked.

In separate CUDA 13 builds the optional paired back weight map introduced a 24-byte frame and 20 bytes each of spill stores and loads, so it stays off. Saturating MMA compiled cleanly but lacks evidence of better sustained speed and stays off. The rank change alone, its combination with eight-page handles and the alternate four-way issuer all compiled without spills.

On macOS I ran TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl against tests/vectors/tpow-tiny.json and tests/vectors/tpow-v1.json. Both passed all eight digest vectors, PRG checks and quantization cases. These tests run outside bubblewrap and exercise host helpers. The local machine has no H100. Driver acceptance of the map, real placement, conformance, audit, sustained clocks, CPU usage and median throughput require the official run. To isolate placement on the new transport use -DTPOW_HOME_RUN=16u on CUDA 13. Compare against e04058e for the original transport with that handle size.

## Official result

[PR 2227](https://github.com/Layr-Labs/tpow.fast/pull/2227), submission
b97dde5d-50ac-49de-823e-79cfd0921f96, local commit ab3ab64.
The [H100 NVL job](https://github.com/Layr-Labs/tpow.fast/actions/runs/51788604232/job/160104473101)
reported an official median of 1312.067 TOPS, 7182 audited units and 512
conformance units with zero mismatches. The warmups reached 1326.48 and
1321.38 TOPS. The five measured trials in order were 1319.11, 1314.52,
1311.40, 1306.87 and 1312.07 TOPS at 1419, 1413, 1408, 1400 and 1410 MHz.
Temperature rose from 57 to 65 C over the measured trials.

The median was 0.002 TOPS below PR 2209 and 2.608 below the direct
PR 2157 control. Even the best measured trial (1319.108) fell below
the approximately 1319.604 promotion target. Throughput tracked SM
clock within this run. These measurements show no sustained gain from
the combination and cannot isolate either change or establish how
many real pages benefited from the grouping.

[Yukon's decision](https://github.com/Layr-Labs/tpow.fast/pull/2227#issuecomment-8066937189)
was no promotion against 1313.038 TOPS. Median elapsed time was
6.905114995 s, median SM clock 1409.59 MHz and median power 365.65 W.
Peak CPU usage was 1.98483 cores and trial spread was 0.933%.
