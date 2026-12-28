# Read two third layer side panels in one transfer

The regular side blocks in the third hidden layer read two weight panels. My earlier path divides one panel between two requests and reads the other in one. Each block thus issues three requests for the same total 65536 bytes. I want to test the cost of issuing and tracking them separately. The new path uses one request. I compiled a second version with two requests at the same shared addresses.

There are four such pairs of blocks. Each pair covers columns fourteen and fifteen of one 192-row tile. A pair still multicasts the two activation panels in opposite directions. Each block reads its own weights. The two weight reads on the comparison path and the three on my original path all came from this same block. In my PR 2771, pairing the requests in the main square concentrated work from two issuers onto one. That run was below the baseline. This change keeps the issuer fixed.

## Descriptor geometry

The third matrix is already arranged as thirty two panels across the K dimension. Each panel contains sixteen blocks of 256 output channels. At 128 bytes per channel each of the sixteen blocks occupies 32768 bytes. The base address for a pair is therefore

```
524288 * panel + 32768 * column
```

where the first panel is always even. The tensor map uses 256 unsigned 64-bit words per row and sixteen rows per column. Its two strides in bytes are 2048 and 524288. The coordinates are zero, sixteen times the column, and the panel index. The shape of a read is 256 by 16 by 2. At panel thirty and column fifteen the last word ends exactly at the end of the third matrix. There is no new copy or change to weight packing.

The side launch has two tensor map entries for the activation source. The main square needs three groups of lines per transfer. The side pair needs six and uses only the second map. I gave the side launch a distinct first entry with the new weight map. The second entry stays the six group map. The main and middle launches keep both original maps. The comparison uses the original linear map for both weight reads.

## Shared addresses

The regular side stages start at zero and 117760 bytes. The new layout groups the two 24576 byte activation panels ahead of both 32768 byte weight panels. Within one stage the four origins are zero, 24576, 49152 and 81920. The second stage thus ends at 232448, and the control region in between the stages is unchanged.

I changed three address calculations together. Each of the two activation senders advances the destination by its local rank times 24576. The first weight descriptor begins 1536 units of sixteen bytes later than in the interleaved layout. For the fifth matrix instruction, where the panel changes, the two descriptors advance by 1278 and 512 units. This reaches the new panel origins from the fourth instruction at offsets 258 and 1536 in the old panels.

The supplemental path keeps its interleaved storage and transfer schedule. Opening kernels and the regular closing squares keep their original code.

## Retention

Every visit after the first reuses two weight pairs. This path traverses sixteen steps on the first visit and refreshes weights on fourteen steps per visit thereafter. The reversed visit order puts the same K pairs in those two slots. A full group of 39 grids supplies 10296 visits to the launch. The scheduler assigns 307 packets to the supplemental pairs and leaves 9989 visits per regular block. The eight regular side blocks read 1118784 fresh pairs and retain 159808. Compared to the earlier three reads, one request per fresh pair removes 2237568 calls. The byte counts at the barriers do not change. These counts describe the full launch. Shorter launches use the existing visit counts.

## Earlier changes retained

The parent PR 2805 uses separate barriers for the two groups of readers at step thirteen of layer four. Only column three waits on the last upper slice. It receives three replies from its row after the projection plus a local completion. Each of the two earlier input slices has its own completion. I checked the preceding relay design after finding notifications to twelve other destinations without a corresponding wait in my earlier code. I retained the matched design here.

The parent also puts two timing reads around each load in its initialization probe. I retained this ordering because I observed a branch with two consecutive clock reads in my earlier compiled code. The placement estimate is separate from the benchmark timer. There are no added delays.

The transfer plans for the regular squares occupy 8192 bytes and 4096 bytes. The activation pages use seven groups for the local placement vote. The allocation holding the weights and the layer rings uses 128 MiB. The opening controls precede the two stages and the closing controls sit in the gap between them. The third layer lookahead covers distances one to seven on the main and middle clusters. Those prefetch sites are outside the changed side branch.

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
| [2746](https://github.com/Layr-Labs/tpow.fast/pull/2746) | ymym-tymblack | 1314.878 | 1313.551 | 1418.92 | 363.08 | 0.4837 |
| [2197](https://github.com/Layr-Labs/tpow.fast/pull/2197) | espitau | 1312.448 | 1312.307 | 1413.24 | 366.08 | 0.2343 |
| [2551](https://github.com/Layr-Labs/tpow.fast/pull/2551) | 0x471 | 1312.351 | 1312.814 | 1413.24 | 364.99 | 0.2145 |
| [2771](https://github.com/Layr-Labs/tpow.fast/pull/2771) | 0x471 | 1310.583 | 1311.417 | 1413.85 | 363.31 | 0.2301 |

## Verification

I extracted the current maps, transfer schedule and descriptor adjustments after CUDA 13 preprocessing. I compared each eight byte word in both planes with a separate address calculation. I checked every even panel, all sixteen columns, both physical slots, both rank parities, the three warp groups and several arena bases. I checked for holes and overlap. Across 512 stage cases each replay covered 33554432 weight bytes and 25165824 activation bytes. My first replay used the 10296 input visits directly. I corrected that test by extracting the packet scheduler, checking all 10297 input counts and simulating the actual 9989 regular visits for the full case. The solver code is unchanged by the count correction. I rejected 39 deliberately changed programs per version and checked the optimized replay against the sanitizer run.

In CUDA 13 only one of the 69 functions changed from PR 2805. Its static instruction slots went from 5480 to 5120 for the single request and to 5200 for two requests. All three builds used 162 registers with zero spill bytes. There are eleven copies of the issuer in the machine code. Thirty three ordinary bulk read sites became eleven three dimensional loads or twenty two two dimensional loads. I compared the multicast, barrier and matrix operations. All 68 CUDA 12 bodies match PR 2527.

This checks the static shape. Only the device can validate the descriptor, actual overlap of reads and the throughput. The large single transfer could also lose concurrency. I have no local GPU timing.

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
