# Reuse ordinary weights and refresh the odd input in a single request

On all three leading layers the last two weight pairs are used again at the start of the next visit. I keep them in place and omit notifications on their last use before the boundary. I also do this on the even stage of the fourth layer in A. In B I leave its ordinary returns as a control.

I exchange the first 24 KiB activation and 32 KiB weight inside the lower half of shared memory on the final step of layer four. The upper half and the boundary at 56 KiB stay fixed. This puts both activation panels in a continuous interval between the two weights. After the projection I can refresh that interval with one 48 KiB multicast instead of two 24 KiB multicasts. I have no local H100 result.

## Shared addresses

The weights start at 0 and 81920 relative to the odd stage. On step 15, the inputs start at 32768 and 57344. The final 8192 activation bytes of the upper panel still hold the projection weights after the last group retires those rows. The new placement fits within each half's original lifetime and neither weight lies in the projection area.

On the following step one, each version uses the four-dimensional activation descriptor, interleaving 2048-byte planes from the two panels. Plane j of panel h starts at 32768 + 2048 times (2j + h). The startup path uses the same layout and loads both weights. Later visits reuse both weights and only replace the activations.

## Ordering

After the projection's final wait, the first warp in each group joins named barrier seven. The first warp in group zero waits for the other two. One lane returns a credit to column three in this row. Every issuer receives four votes including one from itself. The early input and the first rows no longer have separate votes or ready barriers. I leave the ordinary odd returns at offset eight and step 13 at offsets 32 and 2128. The refill uses offset 24 by itself.

An elected lane in group zero posts the next 49152-byte expectation at the beginning of each new visit. The issuer waits for the returns before writing the odd stage. All groups wait on the same data barrier before reading this step. The final visit issues no projection credits for a further visit. Holding the inputs until the projection is done could cost more time than it saves.

On four regular squares at 9989 visits each I count 159808 refill requests on transitions per version. Before combining the returns the split path issued 639232. The four issuers per square together receive 16 votes per transition, including four local votes, down from 96 in the earlier split schedule.

## Full activation panels

The high bit of the local rank selects the slot for the weight transfer. Each paired step has four activation and four weight senders when both are fresh. I keep nonallocating stores for the input ring, default priority on the first intermediate and normal priority on the third. I request early eviction for the large output of layer two.

## Opening requests

There are four first-layer squares and three second-layer squares. At 10296 visits per block, each row needs 164736 activation pairs. Each column needs 144146 fresh weight pairs since the first visit loads all sixteen pairs and later visits load fourteen. With all seven squares counted I get 4612608 activation requests and 4036088 weight requests.

## Closing requests

The first six pages are reused for the third intermediate once the opening streams have joined. Each of twelve planes one MiB apart holds 114688 eight-byte words. The new fourth-layer map has dimensions 256 by 8 by 56 by 12, byte strides 2048, 16384 and 1048576 and tile 256 by 1 by 2 by 12.

## Closing returns

Each reader has six remote peers on its row and column. Step 13 now uses just three. The first six lanes have a bit mask indexed by rank for the early group of senders. Flipping bit two of the index selects the late group from the same table. Each rank sends one reply in one part and two in the other. Each assigned source receives three, alongside its own local completion. Each unassigned source skips the wait and gets no replies.

## Opening returns

Each opening square issues 360 ordinary replies per visit. There are four weight sources and four activation sources per step. Steps 14 and 15 omit the twelve replies for weights. Each opening square issues 3706560 ordinary replies over 10296 visits.

## Paired steps around the even boundary

On steps zero, 2 through 12 and 14 I add 32 to the weight panel coordinate. Even rows send weights and columns zero and one send activations. On each plane I gather two activation slices 16384 bytes apart and interleave them in shared memory at 2048-byte intervals. The activation descriptor has leading and stride fields 8 and 16. From the high panel I take three increments of 256 units, jump back 896 units and take three more increments of 256. Other steps retain the original panel positions with the new activation layout.

## Closing returns to assigned issuers

The ordinary masks cc55 and 5533 cover both slots. Layer three has the same 360 ordinary replies per visit as the opening squares. Layer four prepares step 13 from all senders. It keeps 348 ordinary replies in version A and 360 in version B. On step 13 each part sends 24 more replies to its eight issuers. I save 1917888 special replies per group.

Step 14 puts weights at 49152 and 81920 in stage zero. The following step zero only replaces the first 49152 bytes. The projection uses stage one. I count 639232 retained destinations over four squares with 9988 transitions. Across all regular squares in the group of 39 grids I count 17678824 activation and weight requests per version. This includes both parts of the final read but excludes prefetches, auxiliary work and biases.

## Final reads

For each visit I compute d as the exclusive or of the local row and column. The upper half uses odd d, with d equal to 3 sending activations and 1 sending weights. The lower half uses even d, with zero and two respectively. Each active source delivers 24576 bytes from the twelve-plane descriptor to a row or 32768 bytes of linear weights to a column. Each half still expects 57344 bytes per receiver. All sixteen blocks post this expectation even when only eight issue transfers.

Layer four has four squares, 9989 visits per square, four rows and four columns. I save 319648 activation requests and as many weight requests at this step.

## Retained weights and counter parity

The first two steps use the same weight pairs as the last two steps of the preceding visit. On the first three layers I omit returns on steps 14 and 15 to the four assigned weight suppliers. These blocks skip the corresponding waits at steps zero and one. They do have to observe the next completion before replacing the weights. The high counter for each slot now changes phase three times per visit. I include visit parity in the waits at steps 4, 5, 8, 9, 12 and 13.

On layer four the even slot keeps its weight pair in place. In version A I omit only the step 14 returns to the four weight suppliers. The wait change applies to step zero and the parity change applies to steps 4, 8 and 12. Both versions use the single request after projection. This path is independent of the even-stage counters. In B I leave the original step 14 return in place and use the fresh step two copy for ordering after the step zero wait.

For seven opening squares, three third-layer squares and four fourth-layer squares, I count 50638728 ordinary replies in A and 51118200 in B. The difference is 479472. Additional phase arithmetic, register pressure and a longer dependency chain could outweigh the reduction.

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
| [2776](https://github.com/Layr-Labs/tpow.fast/pull/2776) | akki-rock05 | 1313.909 | 1313.017 | 1420.14 | 361.25 | 0.5251 |
| [2746](https://github.com/Layr-Labs/tpow.fast/pull/2746) | ymym-tymblack | 1314.878 | 1313.551 | 1418.92 | 363.08 | 0.4837 |
| [1708](https://github.com/Layr-Labs/tpow.fast/pull/1708) | akki-rock05 | 1307.983 | 1308.007 | 1406.96 | 366.57 | 0.2678 |
| [2207](https://github.com/Layr-Labs/tpow.fast/pull/2207) | espitau | 1312.444 | 1312.758 | 1411.42 | 365.86 | 0.1925 |
| [2197](https://github.com/Layr-Labs/tpow.fast/pull/2197) | espitau | 1312.448 | 1312.307 | 1413.24 | 366.08 | 0.2343 |

## Verification

I verified that either order of the two source changes gives the same file. Undoing either change recovered the other source exactly. I separately checked how the retained-weight predicates expanded in both preprocessed programs.

I checked all 384 lanes on sixteen ranks, nine cluster indices and all election choices. The two replays follow startup and transitions over 9989 visits per block on each of four squares. For each version I checked 799104 waits, 2557120 arrivals, 30686208 activation and weight descriptor pairs and 30686208 deliveries of 2048-byte activation planes. I replayed the two different orders for step one and step 15 and the occupation of the final 8 KiB by the projection. Optimized and sanitizer tests agree. I also checked all ordinary weight and activation returns and their phases, including 10296 opening visits and 9989 closing visits. Version A rejected 134 altered programs and version B rejected 126.

The CUDA 13 opening square uses 168 registers and 4048 static slots in each version. The regular closing square uses 168 registers with 4480 slots in A and 4464 in B. There are 152 integer matrix instructions in both. The closing square is the only one of 69 that differs between the two versions. I saw no spills or C751 warnings in these CUDA 13 builds. The changes from the previous single refill version add 56 or 40 closing slots. Fewer returns may come at a higher cost than the work they save.

I also replayed the fourth layer with synthetic signed operands over two visits to each of four regular squares. For every group I followed the input and weight coordinates from the planned copies into the matrix descriptors. Each of the 4096 inner indices occurs once per output, with the same index on both operands. This factorized check covers 6291456 output positions across the visits. As a numerical check I computed 6144 different signed dot products and compared each with a direct CPU sum. I checked the weight vector pack against 16777216 synthetic bytes. I checked all 9957 eligible closing lengths for pending replies and visit parity, including the final visits. These tests omit the epilogue and do not simulate device concurrency.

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
