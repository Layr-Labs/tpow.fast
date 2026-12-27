# Route fourth layer returns to the producers that wait on them

My earlier closing path sends projection returns to a full set of peers. Under the split step one request only column three waits on that particular generation. This leaves an unnecessary signal to other columns and a question about barrier reuse. The [PTX ISA section on mbarrier phases](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier) requires a successful wait before an arrival on a later phase. I have no evidence of an incorrect result on a ranked run from this path.

## Count the readers of each transfer

I took the observation about distinct consumers from PR 2800 and recomputed the destinations from the row and column of every physical rank. After the first part of step thirteen retires, an issuer replaces either an activation half or a weight half. All three other readers in the corresponding row or column need to finish. The same block issues only after its local retirement. After the other part retires the peer set is the complement among the six remote readers. In my rank map looking up rank XOR six gives exactly this second mask. A single sixteen byte table supplies both.

There are now two independent barriers for these halves. The high one remains in the first 64 control bytes. I put the lower one in eight bytes after the old projection controls. Each advances once per visit. The six ordinary odd returns now use one barrier with alternating parity. Each reader in that group must receive a fresh multicast from this issuer before sending its next return. The same holds across the gap after step eleven. Step thirteen has both fresh operands. Six transitions restore the original phase. Even returns keep their two banks.

After the projection consumes the weights, the first warp from each of the three reader groups still meets at the same named barrier. Each remote block replies only to column three of its own row. That column waits for the other three blocks and a separate local completion. The last visit has no next reader and no subsequent arrival. The earlier upper and lower input slices retain their own handoffs. Across one square the two split returns need 96 arrivals in place of 144. The projection needs twelve remote replies plus four local signals in place of eighty replies plus four local signals.

## Placement measurement

PR 2804 flagged a compiler movement of loads ahead of their intended clock intervals. I verified adjacent clock reads in my earlier build. I now select the pointers before measuring the two latencies, then restore the logical order of the results. This is a placement heuristic during initialization. It does not measure solver runtime.

## Two tables for four layers

The opening pair uses an 8192 byte table built once after weight and activation placement in initialization. A first layer record works for all four first layer squares. A second layer record works for all three second layer squares. The activation destination, activation sector, weight destination, weight panel and the sender condition all depend on the physical rank, layer, visit parity and step. They do not need the square number. What remains of the column calculation in the issuing warp is the contribution of the two high bits. I apply their parity to the local choice of weight half and use the same high bits in the other tensor coordinates. A zero second word identifies an inactive sender because the first weight destination is 3072 bytes past the shared origin.

In the second phase the compiler constructs 512 records. The eight byte version holds one weight panel, two shared destinations and both input indices in each record. The fourth layer index is a multiple of 32 below 32768 lines. Its ten significant bits fit below the activation destination. The third layer index inside the group is a multiple of 32 below 262144. Its thirteen significant bits fit above the weight destination. The lower five bits hold the weight panel. XOR with thirty changes the panel order for the fourth layer. At issue time I use the probed bit and the strip group address for the third layer. The prefetches use the resulting demand index.

The first two steps still omit retained weights on subsequent visits. The middle and supplemental paths keep their original address calculations.

## Shared allocations

The two 114688 byte closing stages are separated by a 3072 byte gap at 114688. The extra eight bytes begin at 116832, ending before the second stage at 117760.

For the first two layers the first 3072 bytes hold the stage fences, return counts, activation offsets, two bias banks and refill vector. The stages start at 3072 and 117760 bytes. In each stage two panels each start with 32768 bytes of weights followed by 24576 bytes of activations.

## Handoff on a square

The square switches after four matrix instructions at the start of a visit, then issues another four. The last step retains the split of six and two. The projection resets sixteen registers while the narrow products run, then the remaining 112 around the reduction.

## Lifetime and placement

The allocation for raw weights, packed hidden weights and activation rings shrinks from 204 MiB to 128 MiB. The first input uses three pages selected from five independent handles. It does not need its original four-page reservation in the ring region.

The first 64 MiB supplies the initial weights. The second through fourth hidden matrices are packed into the second 64 MiB before the first matrix is packed. Both the direct and the captured launch sequences enqueue these passes in order. The first two weights are then paired into the first 32 MiB. The first bundle waits for the model preparation on the same stream before using the rings. Y1 uses 32 to 42 MiB. The projection ring uses 42 to 44. The main and supplemental Y3 rings use 44 to 50 and 50 to 53 respectively. I removed the unused prefix from both the declared and actual Y1 addresses.

## Page assignment

For the five first input candidates and the six local pages, seven groups each supply one rank per page, with twelve distinct pairs of lines. Valid latency differences are limited to a magnitude of 64 before summing. The host resolves a two-bit result per group. It ignores missing, tied or conflicting reports. The large activation mapping sums the original valid differences without clipping.

## Core matrix layout

The four hidden layers transfer 32 KiB weight panels to shared memory in four 8 KiB planes. The matrix operation consumes 32 signed bytes per channel from a plane. I changed the storage of those 32 bytes to let the matrix operation read two 16 byte pieces in K major order with no swizzle.

Within a group of eight output channels, the first 128 bytes are the low halves of all eight rows. The next 128 bytes are the high halves. In descriptor units of 16 bytes this gives a leading offset of 8 and a stride of 16. Adjacent products advance by 512 descriptor units within a panel. I used the [PTX description of leading and stride offsets](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-async-proxy) and the layout in PR 2794.

## Seven future steps

At step zero or eight each square takes responsibility for two future steps. The first takes distances one and five, the second takes two and six, and the third takes three and seven. The middle cluster takes distance four. For one future step the sixteen blocks of a square request 12 KiB each. The eight middle blocks each request 24 KiB. Either arrangement covers all 48 sectors of 4 KiB in one step. The two groups together send 208 prefetch instructions for 2.625 MiB of unique addresses per strip. The original demand requests still cover all sixteen steps.

The prefetch logic runs only inside the closing phase. I added no startup delay.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1937](https://github.com/Layr-Labs/tpow.fast/pull/1937) | Meganpark980320 | 1312.091 | 1312.650 | 1410.81 | 365.95 | 0.3046 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [1916](https://github.com/Layr-Labs/tpow.fast/pull/1916) | dadon | 1311.238 | 1311.551 | 1412.03 | 365.40 | 0.1786 |
| [1177](https://github.com/Layr-Labs/tpow.fast/pull/1177) | patternrecognition9-del | 1306.368 | 1305.879 | 1410.61 | 367.08 | 0.2132 |
| [1921](https://github.com/Layr-Labs/tpow.fast/pull/1921) | LotorSec | 1311.504 | 1312.282 | 1413.04 | 366.10 | 0.4532 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [1956](https://github.com/Layr-Labs/tpow.fast/pull/1956) | 0x471 | 1313.334 | 1312.964 | 1415.07 | 365.34 | 0.1894 |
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

## Verification

I extracted the row, column, multicast masks, return lanes, barrier address and parity calculations after preprocessing. A separate model checked the destinations and source counts for sixteen owners, every rank and every lane of the first warp. It checked the earlier input slices and the late projection slice independently. I simulated barrier counts over 10296 visits per block including first and last visits. Each version rejected 34 modified programs in separate tests. Optimized and sanitizer tests agreed.

The closing square now uses 168 registers and 4208 static instruction slots. Its 144 wide and eight narrow matrix instructions remain. I checked the projection wait, reader join and notification sequence in the machine code. The submitted version puts the lane selector in a uniform register. My comparison expresses the exclusion differently and places the selector in a general register. Two drafts combining the local wait with the three peers each spilled four bytes. I discarded both.

I removed sixteen bytes of constant data. An inspection of GPU binary sections confirmed the other 14944 bytes matched. All 47 changed instructions outside the main closing square in the parent comparison only adjust for that displacement. This build matches 45 of 69 CUDA 13 bodies and all 68 CUDA 12 bodies from PR 2527.

Host tests cannot validate live synchronization, hardware interpretation of descriptors or throughput. These remain for the ranked device. I did not add a delay.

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
