# Use the normal tenth read to release the first activation ring

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Which wait can be shared

PR 2870 uses the same first activation ring as PR 2794. Each row has space for 22 pairs of 128-channel panels across two alternating visits. Both visits read 16 pairs. A producer may reuse the ten pairs the visits have in common after all readers have acknowledged their input transfers.

Number the steps from zero. The elected lane used to wait for the transfer of step nine when finishing step eight, before adding one credit. All lanes acquire the same slot again during step nine. This experiment drops the lookahead wait and puts the release on that ordinary step, before issuing its multiplies. The elected lane may have other work on the path into step nine, so the change could delay the credit even though it removes a wait. I also compiled and replayed the alternative with the credit after issuing the multiplies of step nine.

## Address and order checks

Even visits start at slot six. The pair indices rise from zero to fifteen. Odd visits start at slot zero, with indices 14, 15, 12, 13 and so on through 0, 1. In both cases steps zero through nine therefore cover slots six through fifteen. The remaining reads use disjoint locations. Each multiply consumes its copy in shared memory. The credit only permits reuse of the global source. In the front pipeline the ordinary ready wait runs on every lane of step nine, even when the opening wait is joined to a preceding visit.

The first warp still contributes one elected lane on an eligible reader. The front role test, address of the counter and thresholds of 48 and 64 credits per visit stay the same. I kept all input and weight maps, the assignment of strips to blocks, and the waits of the closing halves including the observers of PR 2870.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2879](https://github.com/Layr-Labs/tpow.fast/pull/2879) | 0x471 | 1322.208 | 1321.412 | 1422.57 | 363.20 | 0.3822 |
| [2878](https://github.com/Layr-Labs/tpow.fast/pull/2878) | 0x471 | 1322.395 | 1321.319 | 1421.15 | 363.54 | 0.3243 |
| [2880](https://github.com/Layr-Labs/tpow.fast/pull/2880) | 0x471 | 1321.176 | 1320.480 | 1423.36 | 363.70 | 0.2964 |
| [2881](https://github.com/Layr-Labs/tpow.fast/pull/2881) | 0x471 | 1321.924 | 1320.918 | 1423.78 | 363.15 | 0.3643 |

## Verification

I checked all fourteen source files of PR 2870 against its benchmark manifest and reversed the move in sixteen expanded sites of both compiler inputs. A CPU replay checked every assignment of the five page labels, both panel halves and four visits. It covered 98,304 sectors, 25,165,824 writer vectors, 46,080 overlaps, 64 eligible lane cases and 10,296 counter visits. It checked the issue and release sites around the ordinary ready wait. I also repeated the previous guard, dot product and address checks including 27,525,120 guard cases, 122,280 signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer runs agree and each version rejected 143 independently compiled changes to the replay. I have no local GPU.

Against PR 2870 the same 76 of 79 device functions match in both compiler versions. I checked the odd wait, the step-nine comparison and the placement of the release against the multiply count in all three changed functions. Each loses one static wait sequence. CUDA 13 uses 167 registers in the large opening kernel with 4080 instructions in place of 4096 and no stack or spill. The static barrier-arrival counts agree on CUDA 13. CUDA 12 uses 168 registers there with a 32 byte frame and 4496 instructions instead of 4488. It has two more static arrival sites for barrier four in that kernel and one more in each smaller opening kernel. The source still gates this arrival on step fifteen and warpgroup two. The staged CUDA 12 build matches the local build. I will compare the official median, final three mean and five starting temperatures.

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
