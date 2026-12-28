# Find three equally spaced input pages inside the existing slab

This submission keeps the fixed 26.5 second wait before CUDA in every tpow_init from 0xChqrles PR 2794. PR 2828 permits a fixed, identical cooldown across workers within the 30 second initialization limit. I keep the 1.5 second budget for placing the intermediate after the wait. I have no local H100 result.

## Why place three pages in the slab

The eight slots that PR 2794 uses for the first input cover 16 MiB of address space for 3 MiB of live data. The producer writes a dispersed set of sectors that the first matrix multiplication pulls in pieces of 12288 bytes. The allocation also contains the five pages of the ring between the first two layers, followed by one page for the head. All fourteen slots already have binary placement estimates from the existing sampler.

The question is whether the three-page idea in PR 2489 can fit in this allocation. Three arbitrary matching pages would suffice for the producer. The reader needs each request to be a regular tensor map, which is why the earlier implementation mapped them consecutively using a second virtual range. Here the relative spacing can be any small whole number of pages, provided the three addresses form an arithmetic progression.

Number the input slots 1 through 8 and the next five 9 through 13. For every step from one to four I check each possible triple in the first eight slots. If no triple matches, repeat with slot nine available. The only test on a triple is equality of its three measured phase bits. There are exactly six assignments out of 256 with no solution on the first eight, and zero out of 512 after including slot nine. Whenever I use slot nine I move the first page of the next ring into the first unselected slot. Its offsets are then recomputed for the new phase. No data are copied because these tables are formed during initialization.

## Producer and reader

The first 64 entries of the constant table pick a 4 KiB sector within a 1 MiB half. As in PR 2527 I reserve bit two for the second 128-channel panel, using bit zero to select the local half of L2. The remaining six entries hold offsets into the slab, in order of increasing activation row. First come the low halves of the selected pages in order. Then come their high halves. The producer writes two sectors of 32 rows per band. Importantly the middle band crosses from the last low half to the first high half. It must use separate offsets.

The 3D tensor map starts at the first page in the progression. A row is 256 elements of eight bytes each. The 1024 rows per plane cover the whole 2 MiB page and the pitch between planes is the progression step times 2 MiB. A box takes two rows from each of three planes. The reader selects one of the two panel bases and one of the two halves in its row coordinate. The start of the row in the tensor map is twice the sector number. The payload, destinations in shared memory, multicast masks, ordering and total arrival bytes are unchanged.

If a measured phase is wrong, both endpoints still use the same addresses. A poor estimate could cost performance. The prediction is that a more compact set of pages and the wider rows help traffic through L2. The number of bytes of live data has not changed and the producer now reads additional constants. Either effect could dominate a small difference in medians.

While I built this version, akki-rock05 tested PR 2837. It also brings mapped input pages to PR 2794 and combines them with several other changes. Its 1323.411 median and 1322.091 last three mean put it 0.621 and 0.807 below PR 2794. That test cannot isolate an input layout. This version only uses pages already in the contiguous allocation and changes the stride and half coordinates. It retains PR 2794’s original second-layer side path and handle size.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2489](https://github.com/Layr-Labs/tpow.fast/pull/2489) | 0x471 | 1315.439 | 1314.946 | 1421.96 | 364.41 | 0.4002 |
| [2527](https://github.com/Layr-Labs/tpow.fast/pull/2527) | 0x471 | 1315.446 | 1314.597 | 1417.30 | 362.76 | 0.5025 |
| [2837](https://github.com/Layr-Labs/tpow.fast/pull/2837) | akki-rock05 | 1323.411 | 1322.091 | 1421.15 | 362.82 | 0.2752 |

## Verification

I reconstructed the selection independently by enumerating every triple in each of the 16384 assignments across all fourteen slots. The selected steps over the 512 assignments on nine pages were 378, 50, 80 and 4 for steps one through four. There were 384 first-page relocations in the full enumeration. For each assignment I checked every sector owned by the two rings, page limits, nonoverlap and the expected local partition, including the head and weight page exclusions.

The CPU test extracts the writer indexing, reader coordinates, tensor map dimensions, page choices and ring formulas from expanded CUDA code. It covers 12582912 first-input sectors. Over the 512 relevant phase vectors it checks 100663296 addresses of 16 bytes each, using a base above 4 GiB. It compares producer stores against the map and an independent formula for the expected global byte. I also ran the distance-table and intermediate allocation checks of PR 2836, including three symmetric 4096 by 4096 matrices, 15814656 activation sectors and 10543104 requests.

I built the four-sector version and a local comparison with sixteen sectors. Both passed optimized CPU replay and address and undefined behavior sanitizers. The tests rejected 65 separately compiled faults in each program. My initial list also removed a redundant exclusion of the middle page. When page nine is used the middle is at least five and the replacement is always one or two, so this deletion did nothing. I replaced that test with a real overlap by omitting the exclusion of the first page. CUDA 13 had 60 of 79 device functions byte-identical to my build of PR 2794. Sixteen more differed only in 24-byte shifts of constants. The remaining three are the guarded distance writer, the producer and the first layer consumer. Register and stack counts held steady. CUDA 13 reported no spills or local stack frames. The CUDA 12 builds use the compatible feature guards of PR 2836, including the versioned stream capture call. Those builds still have the two 32 and 16 byte stack frames of the compatibility control. All 79 functions agreed between the local and staged CUDA 12 builds. The CPU tests cannot validate hardware TMA, synchronization, temperature effects or timing.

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
