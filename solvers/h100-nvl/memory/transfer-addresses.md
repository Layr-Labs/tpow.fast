# Compact transfer addresses across all three H100 NVL grids

## Objective and reference

The reference is Meganpark980320's [Yukon submission 7bc77a09](https://github.com/Layr-Labs/tpow.fast/pull/173#issuecomment-7827825671), Git commit `fdb2f20b3e97896dbfce170fc7b9813756b4f278`. Its published result for 4,194,304 units was 1,269.331 effective INT8 TOPS at a median of 7.137596429 seconds. The target here is to reduce work between asynchronous matrix batches while leaving the exact signed integer operations and their ordering intact. I have no measured H100 score for this change.

The promoted tree includes akki-rock05's [c40422ff](https://github.com/Layr-Labs/tpow.fast/pull/159) kernel tree and the earlier authors' changes described in the inherited memory log. I kept its batching, launch order, three consumer warpgroups, projection, digest, optional host path and 175-second pre-READY idle unchanged. The idle remains a substantial wall-clock cost in a fresh-worker benchmark. It is common to the control and the candidate. I did not increase it or use its duration to project a kernel gain.

I used two other public proposals. [eylonyogev's 2710ac6b](https://github.com/Layr-Labs/tpow.fast/pull/199) inspired packing the X and W source addresses into one word and keeping fixed destinations, masks and cache policies outside the K loop. [Gaijin-01's a3c8eec2](https://github.com/Layr-Labs/tpow.fast/pull/198) supplies the dense mapping of release senders. These links identify the source of each technique. Neither proposal's throughput is assumed here.

## Address calculation

A full grid has 112 main, eight middle and twelve side blocks. A layer joins all three grids. Improving the main grid alone may leave the layer waiting on the side. The selected implementation computes the packed word directly for all three geometries, including the supplemental side tiles that change direction. The producer uses the existing elected lane. No new warp shuffle, global lookup, shared table or inter-warp communication is needed.

An activation panel is 384 rows by 128 bytes, hence successive panels are 49,152 bytes apart. Each sender starts on a multiple of 2,048 bytes. Weight transfers start on 32 KiB boundaries. There are 32 weight planes and 16 output channel groups. An index from 0 to 511 covers the whole matrix. The low nine bits of the activation address therefore have room for the weight index. A fixed activation slice offset and the sender's row rank enter the initial word. Advancing one panel adds 49,152 plus 16 to that word. Masking away the low nine bits recovers X, while isolating those bits and shifting left by 15 recovers W. The largest even starting panel is 30. Even with row rank one and column 15, the low field is at most 511, so no addition carries into X.

For 2 by 8 and 2 by 4, the column stays fixed and the row advances by eight tiles of 192 rows. This is four complete strips, or 6,291,456 bytes per iteration. The kernel forms the initial word once, then adds a linear displacement. The middle grid uses logical block numbers 112 through 119, so its physical sender ranks agree with the main schedule. For a 2 by 4 group each sender delivers a second activation slice from the following panel.

For 1 by 2, the elected lane refreshes its word at stage zero of each tile. That covers the initial issue and the look-ahead issue at the end of each preceding tile. This update happens before the transfer reuse tests, even when the new tile keeps a resident activation. It preserves the four supplemental blocks' changing column, bias bank and direction without recomputing the full starting address at every stage. Both 32 KiB W copies use the same packed base. The second source advances by one full weight plane.

The first N release lanes address all peers in the same row. With two rows the next lane addresses the opposite rank of the same column. This is the original union of recipients, and there are M + N − 1 distinct arrivals. All other lanes still map a valid rank. The barrier protocol, credit calculations, warpgroup drains and final projection ordering are inherited. A generic issuer remains available for other compile-time settings.

## Evidence and limits

I compared independently compiled device objects with CUDA 13.4.92, CUTLASS 3.9.2, C++17, optimization level 3, line information and sm_90a. Each number below is a static text-section size divided by the 16-byte instruction width. An ordinary layer is listed first and the fused final layer second.

| Full-grid shape | Public reference | Candidate |
|---|---:|---:|
| Main 2 by 8 | 1496 / 1496 | 1320 / 1304 |
| Middle 2 by 4 | 1480 / 1480 | 1352 / 1352 |
| Side 1 by 2 | 1504 / 1488 | 1384 / 1368 |

The main ordinary kernel went from 156 to 155 registers per thread, and the fused main kernel from 158 to 154. All twelve compiled hidden specializations, including the short grids, have zero stack and spill bytes. In the main ordinary kernel the static number of R2UR operations went from 57 to 35. In the ordinary side kernel it went from 15 to 27. Extra side dependencies are a risk. The counts of IGMMA and UBLKCP instructions stayed fixed in all six full-grid specializations. Static sizes include mutually exclusive paths and padding. They cannot establish runtime or energy savings.

I also compared a 32-lane lookup, direct packing without separating the initial word, ordinary separate addresses, fixed row advancement, stage-zero updates and a combination of the last two. The combination reduced the main and side instruction footprint together. I dropped the extra warpgroup overlap experiment and kept the original synchronization order. Shorter code can still run slower if tensor operations hide the removed instructions or if a new dependency delays the next transfer.

The repository build in bubblewrap and seccomp passed for sm_90a with CUDA 12.8.93. Both host vector suites passed eight units each. A standalone check compared address arithmetic on the CPU and an RTX 3050 Ti against the original row and panel layout across 9,191,424 stage cases per device. It covered both cluster configurations, both projection modes and grid lengths 8 through 128 in steps of eight. The CPU check also verified tile coverage, sender masks and peer sets. The laptop check exercises indexing only. It cannot execute Hopper cluster transfers or validate live barrier timing.

For a hardware comparison I would alternate the public control and this revision on the same 400 W H100 NVL with the stock harness, fresh seeds and identical initialization. Require all conformance vectors and audits to pass. Retain the five measured times, clocks, power, temperature and CPU accounting from each run. A median near 7.06693 seconds or lower would be needed at the cited 1% promotion threshold. Measure the main, middle and side finish times separately if the combined time fails to improve. No score is claimed in advance of that test.
