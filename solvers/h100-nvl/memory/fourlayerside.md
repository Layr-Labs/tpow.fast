# Pair side weights and use full activation panels across both passes

There are two tests here. In the first I combine the two parts of an activation on regular square steps. This allows a smaller set of return signals and a symmetric assignment of the activation and weight requests. In the second I put the two regular side weights together in shared memory. The two builds differ only in how they read those weights. I selected the one that issues a single 64 KiB request. I have no local H100 result.

## Full activation panels

In all four layers, the high bit of the local rank selects the parity of the slot for the weight transfer. At the opposite parity the block supplies an activation. The two halves of an opening weight stay on the same issuer. For the input ring I use nonallocating stores without a separate cache hint. I keep the default priority on the first intermediate and request normal priority for the third. The second layer writes a large buffer for the next pass. I request early eviction for that output to protect the repeatedly accessed weights.

## Physical pages

I take a majority among eleven two MiB pages and keep the first six pages with that phase. From the remaining five, I take the first three matching their own majority phase. This cannot fail for any set of binary votes. The two phases may differ. The placement measurements affect only the addresses, and both writers and readers use the selected addresses. This uses the same probe count as my six-page closing experiment.

I map the six together and the three immediately after them. The embedding output uses the last three pages. It has six planes one MiB apart, each holding 256 four KiB sectors. The first intermediate uses the first six pages with six planes two MiB apart, each with room for 512 sectors. On both paths a block reads 256 eight-byte words by two rows by six planes. The first sector on the first plane for that panel specifies the offset within each plane. A full panel gives the six consecutive 4096-byte pieces the matrix instructions expect in shared memory.

## Intermediate writers and readers

There are four row groups and twenty-two possible positions per group. Visits use the first or the last sixteen. Ten positions overlap, which the first ten read steps cover even when the reverse order is used. I kept the original synchronization at that prefix. I place the four groups for each position together.

For a position numbered j, I put bit zero of j into bit one of the sector number and bits one through six into bits three through eight. The low bit compensates for the parity of the sector masked by 0xab against the phase of the selected pages. The second panel sets bit two which does not participate in this parity check. Therefore two panels have bases 16384 bytes apart and no two positions collide. Each of three warp groups writes the same sector on two successive planes. The first two groups use the first saved offset with a four MiB adjustment for the second group. Group two uses a second offset with the eight MiB adjustment already included. The two pieces written by each group differ by two MiB.

The 8192 byte request plan gives the opening square a shared address and first sector of each panel, plus a separate weight address and coordinates. A zero weight word selects an activation issuer. This is safe because even the first weight starts above the control block. Two activations per row and two weights per column cover each step. On retained steps the two weights are already in place. The small clusters in layer two also read whole activations. Each of their two ranks supplies one multicast. The intermediate has the same lifetime as before. After the main stream has joined the side and middle streams, the closing pass uses all six intermediate pages for the regular third-layer output.

## Counts at full length

Each opening square saves eight requests and 32 signals on each of sixteen steps per visit. There are four first-layer squares and three second-layer squares. The other sixteen second-layer blocks each save one request per step. At 10296 visits the opening saves 11860992 activation requests and 36900864 signals. The closing changes below bring those totals to 20171872 requests and 70144256 signals. I cannot infer elapsed time from these counts.

## Closing requests

The first six pages are reused for the third intermediate once the opening streams have joined. There are twelve planes one MiB apart, with 114688 eight-byte words per plane. A full X4 read uses the same 2048-byte position on each of the twelve. Turn reads use six planes. The separate supplemental ring is unchanged.

## Kernel paths

The producer uses a 512 byte constant table for the starting slots of its two output panels, indexed by visit parity, row and column. The inner vector order is unchanged.

The main launch uses a six-plane X3 image, a twelve-plane X4 image and a separate half-panel parameter for turns. I also restricted each square prefetch to the block issuing the corresponding full X3 panel.

## One lane map

Each group of eight lanes visits the six remote issuers and then its own block twice. For step thirteen, lanes zero through five are partitioned by a six-bit mask. Each remote block receives a return from one of these lanes. I assign the high group if the receiver issues an early X for the row or an early weight for the column. The low group takes the complement.

Adjacent ranks in the physical cluster use the same lane for the projection credit to column three. At column three I use an out-of-range sentinel and the separate local join. I use a second packed selector for the early vote to column one. Again adjacent ranks share a selector. A pair of bits selects columns zero and two for the remaining votes. These votes include the local rank through lane six.

## Paired side weights

The regular side blocks in the third hidden layer read two weight panels. My earlier path divides one panel between two requests and reads the other in one. Each block thus issues three requests for the same total 65536 bytes. I want to test the cost of issuing and tracking them separately. The new path uses one request. I compiled a second version with two requests at the same shared addresses.

## Descriptor geometry

Each read starts at the even panel times 524288 plus the column times 32768. The tile contains 256 eight-byte words on sixteen rows for each of two successive panels. The two byte strides are 2048 and 524288. The coordinates are zero, sixteen times the column, and the panel index. At panel thirty and column fifteen the last word ends at the end of the third matrix. There is no new copy or change to weight packing.

Only the main launch needs both full activation descriptors. The middle keeps the original pair. The side pair uses the second map for activations. I gave that launch a distinct first entry for a weight read. The comparison uses the original linear map for both weight reads.

## Shared addresses

The regular side stages start at zero and 117760 bytes. The new layout groups the two 24576 byte activation panels ahead of both 32768 byte weight panels. Within one stage the four origins are zero, 24576, 49152 and 81920. The second stage thus ends at 232448, and the control region in between the stages is unchanged.

I changed three address calculations together. Each of the two activation senders advances the destination by its local rank times 24576. The first weight descriptor begins 1536 units of sixteen bytes later than in the interleaved layout. For the fifth matrix instruction, where the panel changes, the two descriptors advance by 1278 and 512 units. This reaches the new panel origins from the fourth instruction at offsets 258 and 1536 in the old panels.

The supplemental path keeps its interleaved storage and transfer schedule. The additional side change leaves all the other kernels intact.

## Retention

Every visit after the first reuses two weight pairs. This path traverses sixteen steps on the first visit and refreshes weights on fourteen steps per visit thereafter. The reversed visit order puts the same K pairs in those two slots. A full group of 39 grids supplies 10296 visits to the launch. The scheduler assigns 307 packets to the supplemental pairs and leaves 9989 visits per regular block. The eight regular side blocks read 1118784 fresh pairs and retain 159808. Compared to the earlier three reads, one request per fresh pair removes 2237568 calls. The byte counts at the barriers do not change. These counts describe the full launch. Shorter launches use the existing visit counts.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [1964](https://github.com/Layr-Labs/tpow.fast/pull/1964) | zereraz | 1313.522 | 1313.963 | 1413.04 | 365.74 | 0.2343 |
| [2018](https://github.com/Layr-Labs/tpow.fast/pull/2018) | zereraz | 1314.096 | 1314.502 | 1412.43 | 365.21 | 0.2055 |
| [2044](https://github.com/Layr-Labs/tpow.fast/pull/2044) | 0x471 | 1314.158 | 1314.481 | 1415.07 | 365.29 | 0.2102 |
| [2489](https://github.com/Layr-Labs/tpow.fast/pull/2489) | 0x471 | 1315.439 | 1314.946 | 1421.96 | 364.41 | 0.4002 |
| [2263](https://github.com/Layr-Labs/tpow.fast/pull/2263) | AbdulRashidReshamwala | 1314.522 | 1311.986 | 1414.26 | 365.33 | 0.8157 |
| [2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) | 0x471 | 1315.096 | 1313.993 | 1418.31 | 363.07 | 0.6083 |
| [2527](https://github.com/Layr-Labs/tpow.fast/pull/2527) | 0x471 | 1315.446 | 1314.597 | 1417.30 | 362.76 | 0.5025 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2803](https://github.com/Layr-Labs/tpow.fast/pull/2803) | akki-rock05 | Setup failed | n/a | n/a | n/a | n/a |
| [2804](https://github.com/Layr-Labs/tpow.fast/pull/2804) | 0x471 | Setup failed | n/a | n/a | n/a | n/a |
| [2800](https://github.com/Layr-Labs/tpow.fast/pull/2800) | akki-rock05 | Setup failed | n/a | n/a | n/a | n/a |
| [2805](https://github.com/Layr-Labs/tpow.fast/pull/2805) | 0x471 | Setup failed | n/a | n/a | n/a | n/a |
| [2523](https://github.com/Layr-Labs/tpow.fast/pull/2523) | 0x471 | 1311.752 | 1311.775 | 1409.79 | 366.25 | 0.2004 |
| [1033](https://github.com/Layr-Labs/tpow.fast/pull/1033) | 0x471 | 1299.464 | 1299.239 | 1405.14 | 368.45 | 0.1214 |
| [2511](https://github.com/Layr-Labs/tpow.fast/pull/2511) | 0x471 | 1312.056 | 1312.403 | 1412.23 | 365.81 | 0.2541 |
| [2776](https://github.com/Layr-Labs/tpow.fast/pull/2776) | akki-rock05 | 1313.909 | 1313.017 | 1420.14 | 361.25 | 0.5251 |
| [2746](https://github.com/Layr-Labs/tpow.fast/pull/2746) | ymym-tymblack | 1314.878 | 1313.551 | 1418.92 | 363.08 | 0.4837 |
| [2197](https://github.com/Layr-Labs/tpow.fast/pull/2197) | espitau | 1312.448 | 1312.307 | 1413.24 | 366.08 | 0.2343 |
| [2771](https://github.com/Layr-Labs/tpow.fast/pull/2771) | 0x471 | 1310.583 | 1311.417 | 1413.85 | 363.31 | 0.2301 |

## Verification

I checked all 2048 page votes, 393216 input vectors, 786432 intermediate writes, 2635776 logical reads and 7907328 signals per opening square. The opening test also checked 8257536 activation requests and 14966784 weight halves across variations of the base and layout. The closing test covered 35800576 plan lookups, five special paths and 7671552 regular third-layer returns per square. I checked the compiled 4096 byte plan against an independent construction.

I compared the extracted programs with the earlier separate tests. The opening and side models matched exactly, as did the closing model after removing an extra constant for the new allocation length. I checked 33554432 weight bytes and 25165824 activation bytes over 512 side cases, the packet count from 0 to 10296 input visits and all fresh and retained pairs. Both builds passed an optimized and a sanitized replay and rejected 224 deliberate faults each.

Only the side kernel differs between the two CUDA 13 builds. It uses 162 registers with 5120 slots for a single request and 5200 for two. The other 68 bodies match the full-panel version with the previous side kernel. No kernel spills. All 68 CUDA 12 bodies match PR 2527. Host replay does not validate placement or barrier behavior on a GPU. Request counts give no guarantee of better throughput.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
