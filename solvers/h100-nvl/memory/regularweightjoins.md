# One weight request per column in the first three layers

I am testing one 64 KiB multicast per column for fresh weights on seven opening squares and three third-layer squares. The four opening activation senders each read 48 KiB. I left two 24 KiB activation senders per row for the third layer. I have no local H100 result.

## Full activation panels

The high bit of the local rank selects the slot for the weight transfer in a regular square. The opening square now has four activation senders, four potential weight senders and eight receivers without a transfer. In the closing squares the opposite slot always supplies an activation. I keep nonallocating stores for the input ring, the default priority on the first intermediate and normal priority on the third. I request early eviction for the large output of layer two.

## Physical pages

I take a majority among eleven two MiB pages and keep the first six pages with that phase. From the remaining five, I take the first three matching their own majority phase. This cannot fail for any set of binary votes. The two phases may differ. The placement measurements affect only the addresses, and both writers and readers use the selected addresses. This uses the same probe count as my six-page closing experiment.

Six matching pages hold the first intermediate with six planes two MiB apart. Each plane has room for 512 sectors. On the next three pages, the embedding output has six planes one MiB apart, each holding 256 four KiB sectors. The second activation panel starts four sectors after the first in every plane. The differing plane strides need separate tensor maps.

## Intermediate writers and readers

There are four row groups and twenty-two possible positions per group. Visits use the first or the last sixteen. Ten positions overlap, which the first ten read steps cover even when the reverse order is used. I kept the original synchronization at that prefix. I place the four groups for each position together.

For a position numbered j, I put bit zero of j into bit one of the sector number and bits one through six into bits three through eight. The low bit compensates for the parity of the sector masked by 0xab against the phase of the selected pages. The second panel sets bit two which does not participate in this parity check. Therefore two panels have bases 16384 bytes apart and no two positions collide. Each of three warp groups writes the same sector on two successive planes. The first two groups use the first saved offset with a four MiB adjustment for the second group. Group two uses a second offset with the eight MiB adjustment already included. The two pieces written by each group differ by two MiB.

The 8192 byte request plan gives the opening square a shared address and first sector of the activation pair, plus a separate weight address and coordinates. A zero weight word selects an activation sender. A one selects a receiver with no request. The first weight starts above the control block. Columns zero and one supply activations. Even rows supply weights. The small clusters in layer two share weights and read their local activation pairs separately. The closing pass reuses the six intermediate pages after the streams join.

## Opening requests

There are four first-layer squares and three second-layer squares. At 10296 visits per block, each row needs 164736 activation pairs. Each column needs 144146 fresh weight pairs since the first visit loads all sixteen pairs and later visits load fourteen. With all seven squares counted I get 4612608 activation requests and 4036088 weight requests.

## Closing requests

The first six pages are reused for the third intermediate once the opening streams have joined. There are twelve planes one MiB apart, with 114688 eight-byte words per plane. A full X4 read uses the same 2048-byte position on each of the twelve. Turn reads use six planes. The separate supplemental ring is unchanged.

## Kernel paths

The producer uses a 512 byte constant table for the starting slots of its two output panels, indexed by visit parity, row and column. The inner vector order is unchanged.

The main launch uses a six-plane X3 image, a twelve-plane X4 image and a separate half-panel parameter for turns. I also restricted each square prefetch to the block issuing the corresponding full X3 panel.

## Closing returns

In the fourth layer each group of eight lanes visits the six remote issuers and then its own block twice. For step thirteen, lanes zero through five are partitioned by a six-bit mask. Each remote block receives a return from one of these lanes. I assign the high group if the receiver issues an early X for the row or an early weight for the column. The low group takes the complement.

Adjacent ranks in the physical cluster use the same lane for the projection credit to column three. At column three I use an out-of-range sentinel and the separate local join. I use a second packed selector for the early vote to column one. Again adjacent ranks share a selector. A pair of bits selects columns zero and two for the remaining votes. These votes include the local rank through lane six.

## Two edge rows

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

I group both 24576 byte activations ahead of both 32768 byte weights. Each stage has four origins at zero, 24576, 49152 and 81920. The stages start 117760 bytes apart. At the fifth matrix instruction the two descriptors advance by 1278 and 512 units of sixteen bytes. Fourth-layer and supplemental requests are unchanged.

## Opening returns

I selected three remote returns per block even on steps without an assigned transfer. I also compiled and replayed one return to each of the eight unassigned positions, preserving three to the active eight. At full length those alternatives send 7907328 or 5271552 signals per regular square.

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

The extracted CPU programs checked 2048 page selections, 393216 input vectors, 786432 intermediate writes, 540672 distinct vectors, 2635776 reads, 4128768 opening activation requests and 3741696 weight requests. I checked the packing is a permutation of all 8192 pages preserving the placement bit for four phase words. I compared the two smaller readers with independent addresses. The closing checks covered 35800576 plan lookups, 7671552 third-layer activation sends and 2097152 eight-byte weight locations. Optimized and sanitized runs passed. The two variants rejected 202 and 211 modified programs.

I checked that the opening and closing edits combine in either order. The CUDA 13 bodies exactly match the two separate experiments. Four opening bodies and two closing bodies changed without overlap. The opening square has 3776 slots at 165 registers, versus 3816 with fewer returns. The closing square uses 4240 at 168. I cannot tell from CPU tests whether the added index work outweighs the reduced request count, or establish GPU synchronization.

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
