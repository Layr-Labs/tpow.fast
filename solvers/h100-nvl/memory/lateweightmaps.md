# Bind the two weight maps after the final placement is known

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Correcting my PR 2891

That attempt failed the first warm-up audit on 1026 of 1026 samples. There was no score. I encoded the full and split descriptors using the fallback pointer on lines 11494 and 11495. The discovery call at line 11558 could redirect the packer to sixteen selected pages on line 11092. Both descriptors would still read the other allocation. The worker log does not report the chosen address. I could reproduce the mismatch by following the successful remap branch in the published source.

I removed the two calls from their earlier position. Both descriptors now bind to the final pointer immediately after discovery when the clustered route is selected. If either call fails I disable that route before the first use. The fallback bypasses the selected-page experiment.

## Why span pages

I want a two-dimensional transfer to read a complete 32 KiB weight panel from the L2 half nearest its users. With the existing half prediction, some pitches between rows achieve this within one large page, but the useful rows are sparse. I put one 2048-byte row in each of sixteen consecutive virtual pages instead. The full two MiB width of every page holds 1024 rows for that position in the panel. Every byte of the resulting 32 MiB is used.

## Acquiring pages

The setup tries to reserve 64 MiB of address space and independently map 32 distinct two MiB device allocations. It runs the existing ring probe in two batches of sixteen pages. Each page gets five votes. At least sixteen pages must share a majority label. Once the stream has completed, I unmap the pages and place sixteen with the common label in the first half of the reservation. Each handle is used at most once in the new mapping. The destructor releases the handles and the successful mappings stay valid until worker exit. The separate 32 MiB region at the end of the raw allocation is available if this virtual memory placement is unavailable. Neither the accuracy of the label nor a favorable page order is needed to reconstruct the bytes.

## Address mapping

There are 32 panels along the reduction dimension and sixteen output columns. The host gives the 512 combinations increasing slots in that order. My comparison build transposes these two indices. In each build the low bit of a slot chooses one of two adjacent 2 KiB rows. The parity of the other bits selected by the address mask, together with the common label, determines which of the two layers gets the first 4 KiB in each 8 KiB region. A single bit flip selects the opposite layer.

The new packing kernel reads the linear weights and copies one 16-byte vector per thread. The two-dimensional descriptors have one-page pitch. A full request takes sixteen rows and a split request takes eight from the first or second half. The narrow third-layer pair reads whole panels. The middle and large clusters still multicast weights. The test includes the repack, address lookup and changed transfer pattern. A translation cost or a concentration of traffic on the same banks could cancel a gain from better placement.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2865](https://github.com/Layr-Labs/tpow.fast/pull/2865) | 0x471 | 1320.031 | 1319.603 | 1421.55 | 363.79 | 0.4068 |
| [2876](https://github.com/Layr-Labs/tpow.fast/pull/2876) | 0x471 | 924.128 | 923.730 | 1651.54 | 311.80 | 0.1821 |
| [2879](https://github.com/Layr-Labs/tpow.fast/pull/2879) | 0x471 | 1322.208 | 1321.412 | 1422.57 | 363.20 | 0.3822 |
| [2890](https://github.com/Layr-Labs/tpow.fast/pull/2890) | 0x471 | 1320.137 | 1318.919 | 1418.11 | 363.78 | 0.2808 |
| [2055](https://github.com/Layr-Labs/tpow.fast/pull/2055) | 0x471 | 1312.487 | 1309.184 | 1401.69 | 367.34 | 0.7150 |

## Verification

My first local check tested offsets and selection separately. It missed the address change. I added a replay of the actual order of discovery, pointer assignment and descriptor setup. It requires identical base addresses for the writer and both descriptors. It tests 1092 selections, 116 fallback bindings including failures at each of 115 mapping API calls, two inactive paths and four descriptor failures. The old capture using the fallback address fails this check when the remap succeeds. These are CPU stand-ins for the driver. I have no local GPU.

I compared the 14 files to PR 2879, reversed the source changes in both preprocessed branches and checked that a source comparison with PR 2891 changes only the timing and handling of map creation. I checked 1024 vote patterns, 4096 panel reads, 8388608 full and 8388608 split vector checks, 27525120 guard cases, 122280 ordered dots and 15814656 activation sectors. Optimized and sanitizer tests passed. Each variant rejected 181 separately compiled faults in the replay.

All 80 device functions agree with my PR 2891 in CUDA 13 and 12. The correction is on the host. Against PR 2879, 75 device functions are identical in both compiler versions. Two constants in one setup function moved by 2048 bytes, the three closing kernels changed and I added one packer. Both layouts have identical instructions in all 80 device functions. The large closing square retains 152 matrix instructions and the extra counter observation. Its CUDA 13 build uses 168 registers and 4832 instructions with no stack or spills. Its CUDA 12 build uses 168 registers and 5176 instructions with a 24-byte frame. Local and staged CUDA 12 builds agree. I will compare the official median, final three mean and five starting temperatures.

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
