# Use plain input stores for the nearby consumers with complete activation panels

The second layer writes a large buffer that will be read in a later pass. I request early eviction for this output to reduce pressure on the repeatedly accessed weights. I leave the first intermediate at its default policy. The third layer has a small ring of outputs that the fourth layer will consume almost immediately. I use normal eviction for those stores. Read priorities are unchanged. One further ring deserves a separate test. The four input producers stage just enough data for the opening pass to read next. On that path I remove the request for early eviction. Both builds bypass L1 allocation. I selected the version without an L2 hint because it can eliminate policy setup. The comparison build requests normal priority explicitly. The non-ring stores keep the original hint. I preserve every address, both vectors at each offset, the memory clobber and the existing publication protocol. A cache hint offers no guarantee of retention.

## Full activation panels

I want to test full activation reads on both ends of a pipeline that reuses the same physical pages across two phases. All four layers have the same ordinary division of work on the 4 by 4 clusters. The high bit of the local rank specifies which of the two slot parities supplies a weight panel. At the opposite parity the block supplies an activation panel. The assignment keeps the two weight halves on the same issuer in the first two layers. The shared stage capacities, weight reuse and activation byte counts are unchanged.

## Physical pages

I take a majority among eleven two MiB pages and keep the first six pages with that phase. From the remaining five, I take the first three matching their own majority phase. This cannot fail for any set of binary votes. The two phases may differ. The placement measurements affect only the addresses, and both writers and readers use the selected addresses. This uses the same probe count as my six-page closing experiment.

I map the six together and the three immediately after them. The embedding output uses the last three pages. It has six planes one MiB apart, each holding 256 four KiB sectors. The first intermediate uses the first six pages with six planes two MiB apart, each with room for 512 sectors. On both paths a block reads 256 eight-byte words by two rows by six planes. The first sector on the first plane for that panel specifies the offset within each plane. A full panel gives the six consecutive 4096-byte pieces the matrix instructions expect in shared memory.

## Intermediate writers and readers

There are four row groups and twenty-two possible positions per group. Visits use the first or the last sixteen. Ten positions overlap, which the first ten read steps cover even when the reverse order is used. I kept the original synchronization at that prefix. My preferred physical order puts the four groups for each position together. I also compiled a comparison which keeps the twenty-two positions for each group together.

For a position numbered j, I put bit zero of j into bit one of the sector number and bits one through six into bits three through eight. The low bit compensates for the parity of the sector masked by 0xab against the phase of the selected pages. The second panel sets bit two which does not participate in this parity check. Therefore two panels have bases 16384 bytes apart and no two positions collide. Each of three warp groups writes the same sector on two successive planes. The first two groups use the first saved offset with a four MiB adjustment for the second group. Group two uses a second offset with the eight MiB adjustment already included. The two pieces written by each group differ by two MiB.

The 8192 byte request plan gives the opening square a shared address and first sector of each panel, plus a separate weight address and coordinates. A zero weight word selects an activation issuer. This is safe because even the first weight starts above the control block. Two activations per row and two weights per column cover each step. On retained steps the two weights are already in place. The small clusters in layer two also read whole activations. Each of their two ranks supplies one multicast. The intermediate has the same lifetime as before. After the main stream has joined the side and middle streams, the closing pass uses all six intermediate pages for the regular third-layer output.

## Counts at full length

Each opening square saves eight requests and 32 signals on each of sixteen steps per visit. There are four first-layer squares and three second-layer squares. The other sixteen second-layer blocks each save one request per step. At 10296 visits the opening saves 11860992 activation requests and 36900864 signals. The closing changes below bring those totals to 20171872 requests and 70144256 signals. I cannot infer elapsed time from these counts.

## Closing requests

There are twelve planes one MiB apart, with 114688 eight-byte words per plane. A full X4 read uses the same 2048-byte position on each of the twelve. Turn reads use six planes. The separate supplemental ring is unchanged.

There are 80 logical bands. The lower two producer rows use 0 through 31 on an even visit and 8 through 39 on an odd visit. The upper two use the same ranges shifted by 40. The low row bit distinguishes two positions per band. The 24 overlapping bands per row pair retain the original reuse dependencies.

Each pair of panels uses one of twenty positions. I map positions eighteen and four to four and twenty and exchange positions fourteen and sixteen. The slots use bits zero and eight for the two row bits, bit one for sector parity and bits two and four through seven for the permuted pair number. I shift the whole mapping by 131072 bytes if necessary to complement the parity measured on these pages. I checked the bound including the shift. I derive turn addresses directly for steps one and fifteen.

## Kernel paths

The producer uses a 512 byte constant table for the starting slots of its two output panels, indexed by visit parity, row and column. The inner vector order is unchanged.

The main launch uses a six-plane X3 image, a twelve-plane X4 image and a separate half-panel parameter for turns. I also restricted each square prefetch to the block issuing the corresponding full X3 panel. Across the four fourth-layer squares and three third-layer squares there are 8310880 fewer activation requests on the full launch. The selected build preserves the ten bias pairs, K order, weight reuse, projection reductions, arithmetic and timing protocol.

## Closing issuer roles

My PR 1033 divided activation and weight requests among blocks. Here the high bit of the rank gives the slot for the weight. The other slot supplies an entire activation. The weight issuer is idle at steps zero and one after the first visit because the panels are retained. The local join still has 96 threads. On sixteen steps for the third layer and fourteen ordinary steps for the fourth layer I send 48 signals per square instead of 80. This removes a total of 33243392 notifications. I kept the original high and low counters at step thirteen and all the early turn votes. I rewrote the lanes for those events so the ordinary and special paths share a single peer address.

## One lane map

Each group of eight lanes visits the six remote issuers and then its own block twice. For step thirteen, lanes zero through five are partitioned by a six-bit mask. Each remote block receives a return from one of these lanes. I assign the high group if the receiver issues an early X for the row or an early weight for the column. The low group takes the complement.

Adjacent ranks in the physical cluster use the same lane for the projection credit to column three. At column three I use an out-of-range sentinel and the separate local join. I use a second packed selector for the early vote to column one. Again adjacent ranks share a selector. A pair of bits selects columns zero and two for the remaining votes. These votes include the local rank through lane six.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1177](https://github.com/Layr-Labs/tpow.fast/pull/1177) | patternrecognition9-del | 1306.368 | 1305.879 | 1410.61 | 367.08 | 0.2132 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [1964](https://github.com/Layr-Labs/tpow.fast/pull/1964) | zereraz | 1313.522 | 1313.963 | 1413.04 | 365.74 | 0.2343 |
| [1805](https://github.com/Layr-Labs/tpow.fast/pull/1805) | LotorSec | 1312.578 | 1312.346 | 1415.88 | 364.93 | 0.4705 |
| [2018](https://github.com/Layr-Labs/tpow.fast/pull/2018) | zereraz | 1314.096 | 1314.502 | 1412.43 | 365.21 | 0.2055 |
| [2004](https://github.com/Layr-Labs/tpow.fast/pull/2004) | zereraz | 1313.300 | 1313.564 | 1413.85 | 365.95 | 0.2475 |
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

## Verification

I extracted both page selections and checked all 2048 vote patterns, including both common phases and both ways in which the phases can differ. The host replay checked 393216 input vectors and 786432 intermediate vector stores, corresponding to 540672 distinct vectors over the two orientations. It checked the intermediate store addresses against independent warp, lane, vector and plane offsets and the actual TMA shapes against those addresses. It verified 2635776 logical panel reads and the overlap with the preceding visit through 10296 visits.

For 64 combinations of base and block offsets across four binary phase pairs, 36 weight phase vectors and seven groups I checked 8257536 activation requests and 14966784 weight halves. I checked 7907328 signals per opening square, eight store priorities in each of four opening roles and the third-layer selector. I extracted the input producer coordinates and replayed the two store variants against the input descriptor. I also checked 393216 relative stores in the fallback. My first host extraction applied the ring origin in the fallback. I restored the source guard and reran the optimized and sanitized tests on both builds. Each rejected 92 deliberate faults.

In CUDA 13 only the combined embedding and side kernel changes relative to the build with early eviction on the input. The plain version drops three uniform moves, two shifts, one logical instruction and two padding slots. That is 8352 slots at 168 registers. Explicit normal priority instead changes only one immediate value at 8360 slots. All 17 static nonallocating vector store sites remain. No kernel spills. All 68 CUDA 12 bodies match PR 2527. I checked the closing coordinates and turn logic separately. I have no local H100 result. Host replay does not validate barrier timing or the effect of a cache hint on the device.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
