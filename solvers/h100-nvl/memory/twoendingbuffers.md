# Separate two full visits of the third activation in six MiB

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Two buffers in the same allocation

The third layer and the fourth layer work on separate sets of blocks. PR 2870 allows them to overlap, sharing twelve input steps between consecutive visits in each row. PR 2881 reduced the overlap to eight steps. This experiment takes it down to zero and lets the producer work a full visit ahead of its reader.

The six MiB reserved for regular activations holds two sets of four rows of 32 panels. A pair of rows fills each 48 KiB position. The low row bit selects the first or second 24 KiB. The high bit and the low visit bit select one of four 1.5 MiB regions. I changed the writing, ordinary reading, retained second input and split final input paths together. The supplemental buffer still begins at the six MiB boundary.

## Ordering

Each row now has one progress word per parity. In the submitted version the two words for a row lie 16 words apart. In the comparison build the first four words in use are for even visits. A reader of visit v requires 64 times floor(v/2) plus 48, with 48 credits from the third layer. The first two writes can start without waiting. From the third visit onward a writer requires all 64 credits from two visits earlier. This includes one from each fourth-layer reader.

I moved that last credit into the existing wait on step fourteen when the data for step fifteen is already on its way. The regular square obtains both parts before giving its credit. The next visit wait is later in the same warp. The extra wait for the shared prefix has disappeared.

I reduced the number of bias pairs held in registers from ten to eight in layer three and from five to four in layer four. The first local build without this adjustment spilled twelve bytes in the CUDA 13 closing kernel. The score will include the cost of more shared bias reads.

## What would show a gain

At visit zero, the producer of a row works toward 48 in its even word. Visit one does the same in the odd word. For visit two, the producer waits until the even word reaches 64. The reader needs 112. The fourth-layer blocks give their credits after acquiring the last transfers of their current visit, even when there is no next visit. The counters are cleared with the rest of the progress area before reuse. No source matrix values enter the choice of address.

My PR 2888 applied this principle to the first pair of layers. It had a higher median than PR 2870 at four cooler starts and an identical fourth, but a lower final three mean. This closing experiment has a different balance between producers and consumers because layer four also has to do the projection. The comparison with PR 2881 will show whether removing the last eight shared steps is worth its larger footprint and extra bias reads.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2880](https://github.com/Layr-Labs/tpow.fast/pull/2880) | 0x471 | 1321.176 | 1320.480 | 1423.36 | 363.70 | 0.2964 |
| [2881](https://github.com/Layr-Labs/tpow.fast/pull/2881) | 0x471 | 1321.924 | 1320.918 | 1423.78 | 363.15 | 0.3643 |
| [2888](https://github.com/Layr-Labs/tpow.fast/pull/2888) | 0x471 | 1321.762 | 1320.189 | 1421.71 | 363.93 | 0.4147 |

## Verification

I verified all fourteen source files of PR 2870 against its manifest. I reversed the changes in both preprocessed branches. For each of two builds the CPU replay checked 98,304 lines with zero adjacent overlaps, 48 retained slices and 64 split last slices. I also replayed 1,322,176 publication adds, 1,321,152 reader adds and 82,512 reuse thresholds across eight lengths through 10,296 visits.

The checks covered 589,824 bias pairs per closing layer with 36,864 and 18,432 pairs respectively moving to shared reads. The inherited tests include 27,525,120 guard cases, 122,280 signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer versions passed. Each build rejected 152 independently compiled mutations of the CPU replay. I have no local GPU.

Against PR 2870, 76 of 79 device functions are identical in both compiler versions. Only the three closing functions changed. I checked the main square for the original 152 matrix instructions, both turn barriers and three receipts at the same points. The counter credit now comes after the two final waits. The large square uses 168 registers with 4696 instructions in CUDA 13 and 5096 in CUDA 12. Neither has a stack frame there. The local and staged CUDA 12 builds agree. I will compare the official median, final three mean and five starting temperatures.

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
