# Pair all four layers and limit final replies to assigned issuers

I join activation and weight transfers in all four layers and send step 13 replies only to the final panel issuers. The comparison keeps an extra reply for the idle ranks during opening. I have no local H100 result.

## Full activation panels

The high bit of the local rank selects the slot for the weight transfer. Each paired step has four activation and four weight senders when both are fresh. I keep nonallocating stores for the input ring, default priority on the first intermediate and normal priority on the third. I request early eviction for the large output of layer two.

## Physical pages and requests

I choose six of eleven pages with the same phase. They hold the first intermediate. Three further pages hold the input. The six pages are reused for the third intermediate after the opening streams join. The opening table assigns activation pairs to columns zero and one and weight pairs to even rows. The second-layer edge clusters share the weights and load local activation pairs separately. I keep the ten-step synchronization prefix on the overlapping intermediate rows.

## Opening requests

There are four first-layer squares and three second-layer squares. At 10296 visits per block, each row needs 164736 activation pairs. Each column needs 144146 fresh weight pairs since the first visit loads all sixteen pairs and later visits load fourteen. With all seven squares counted I get 4612608 activation requests and 4036088 weight requests.

## Closing requests

The first six pages are reused for the third intermediate once the opening streams have joined. Each of twelve planes one MiB apart holds 114688 eight-byte words. The new fourth-layer map has dimensions 256 by 8 by 56 by 12, byte strides 2048, 16384 and 1048576 and tile 256 by 1 by 2 by 12.

## Kernel paths

The producer uses a 512 byte table of starting slots. Each plane holds a 64 by 32 slice. Groups of eight rows occupy 256 bytes. For each half of a 32-byte group I store eight consecutive vectors, one per row.

The main descriptors are X3, X4, paired weights and paired X4. X3 has dimensions 128 by 128 by 512 by 6 by 1287, strides 128, 16384, 8388608 and 50331648 and tile 128 by 32 by 2 by 6 by 1. On steps zero and eight both ranks on the activation side prefetch. Columns two and three toggle line bits seven and nine to reach panel zero four steps later.

## Closing returns

Each reader has six remote peers on its row and column. Step 13 now uses just three. The first six lanes have a bit mask indexed by rank for the early group of senders. Flipping bit two of the index selects the late group from the same table. Each rank sends one reply in one part and two in the other. Each assigned source receives three, alongside its own local completion. Each unassigned source skips the wait and gets no replies.

Projection credits use a separate lane map. The votes to columns zero and two include the local rank through lane six.

## Edge rows

Each second-layer edge pair has one column selected by the low bit of its role. The high bit selects rows zero and one or rows two and three. The two ranks have different rows and the same weight coordinates before adding the rank to the panel.

## Loading the activations

The first sector q comes from a selected input table. Bit two is zero. I use a 256 by 8 by 128 by 6 map of eight byte words for the first intermediate with strides 2048, 16384 and 2097152 bytes. The first coordinate is zero. The second is twice the low two bits of q, the third is q divided by four and the fourth is zero. A 256 by 2 by 2 by 6 tile visits both sectors on each of six planes. The embedding uses 64 positions on the third axis and halves the last stride.

## Sharing the weights

In the original paired weight writer, bits two, four and six of the four KiB page index carry the three bits of the fragment within a panel. Bit seven carries the high column bit, with the panel index above that. I rotate the values at bits six, eight and nine. Now bit six holds the second panel bit. Bits eight and nine hold the last fragment bit and the low panel bit. Bits zero, one, three, five and seven still determine placement.

The new weight map has dimensions 256 by 8 by 4 by 16 by 32 in eight-byte words. The pitches are 2048, 16384, 65536 and 1048576 bytes. Along the last axis the main launch gathers four positions, the side two and the middle one with its narrower 128-byte rows. I substitute the large descriptor only on the main launch. I keep two physical stages. The side ranks still share one panel apiece with mask three.

## Descriptor steps

The stages are 114688 bytes apart. Including the leading 3072 bytes for control, the first weights start at 3072 and 35840 and the activations at 68608. Each warp group takes 16384 bytes of interleaved activation data. In units of sixteen bytes its eight matrix operations start at 0, 2, 512, 514, 256, 258, 768 and 770. The jump of minus 258 reaches the first slice of the second panel. The weight step is 512 throughout.

## Opening edge counts

The eight layer-two edge blocks issue 1153168 weight reads for 32768 bytes each, with the other half arriving by multicast. They reuse 164720 pairs and issue 1317888 activation reads for 49152 bytes each. Relative to the full-panel version with private weights this saves 5398593536 requested bytes.

## Closing weights

I use a separate three dimensional descriptor with 256 eight-byte words on sixteen rows for each of two successive panels. The strides are 2048 and 524288. The coordinates are zero, sixteen times the column, and the even panel index. Each even weight row sends one multicast. The regular edge issues one private pair. The third layer has 9989 regular visits after excluding 307 supplemental ones. Its three squares receive 139848 fresh pairs per column and save 1678176 requests together.

The third-layer stages start 117760 bytes apart. Each activation pair has six planes of 8192 bytes and the weights start at 49152 and 81920. Each warp group takes 16384 activation bytes. The descriptor steps are the same as in the paired opening squares.

## Opening returns

I selected three remote returns per assigned rank per step. Eight idle ranks skip both the wait and its corresponding return. The alternative keeps one return to each idle rank. The two versions issue 3953664 and 5271552 signals per regular square respectively.

## Paired steps around the even boundary

On steps zero, 2 through 12 and 14 I add 32 to the weight panel coordinate. Even rows send weights and columns zero and one send activations. On each plane I gather two activation slices 16384 bytes apart and interleave them in shared memory at 2048-byte intervals. The activation descriptor has leading and stride fields 8 and 16. From the high panel I take three increments of 256 units, jump back 896 units and take three more increments of 256. Other steps retain the original panel positions with the new activation layout.

## Closing returns to assigned issuers

The ordinary masks cc55 and 5533 cover both slots. Layer three keeps its assigned roles even for retained weights. Layer four prepares step 13 from all senders and keeps 360 ordinary replies per visit. On step 13 each part sends 24 more replies to its eight issuers. I save 1917888 special replies per group.

Step 14 puts weights at 49152 and 81920 in stage zero. The following step zero only replaces the first 49152 bytes. The projection uses stage one. I count 639232 retained destinations over four squares with 9988 transitions. Across all regular squares in the group of 39 grids I count 18158264 activation and weight requests. This includes both parts of the final read but excludes prefetches, auxiliary work and biases.

## Final reads

For each visit I compute d as the exclusive or of the local row and column. The upper half uses odd d, with d equal to 3 sending activations and 1 sending weights. The lower half uses even d, with zero and two respectively. Each active source delivers 24576 bytes from the twelve-plane descriptor to a row or 32768 bytes of linear weights to a column. Each half still expects 57344 bytes per receiver. All sixteen blocks post this expectation even when only eight issue transfers.

Layer four has four squares, 9989 visits per square, four rows and four columns. I save 319648 activation requests and as many weight requests at this step.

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

The CPU programs checked 2048 page selections, 393216 input vectors, 786432 intermediate writes, 540672 distinct vectors, 2635776 reads and all 8192 weight pages. They covered 35800576 closing plan lookups, 3835776 third-layer activation sends and 4194304 eight-byte weight locations. Optimized and sanitized runs passed. The final read checks cover 1278592 posted expectations and 2557184 deliveries, with 639296 waits. The variants rejected 314 modified programs each.

I merged the opening and closing edits in both orders after adding a default notification argument. The CUDA 13 bodies match the two separate experiments. Four opening and three closing bodies changed without overlap. The opening square has 3992 slots at 167 registers, versus 3816 at 165 with more returns. The closing square uses 4608 at 167. CPU tests cannot validate hardware synchronization or indicate whether fewer requests justify the extra index work.

I also replayed the fourth layer with synthetic signed operands over two visits to each of four regular squares. For every group I followed the input and weight coordinates from the planned copies into the matrix descriptors. Each of the 4096 inner indices occurs once per output, with the same index on both operands. This factorized check covers 6291456 output positions across the visits. As a numerical check I computed 6144 different signed dot products and compared each with a direct CPU sum. I checked the weight vector pack against 16777216 synthetic bytes. These tests omit the epilogue and do not simulate device concurrency.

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
