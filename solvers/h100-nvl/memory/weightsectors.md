# Read both opening weight panels with one multicast per column

I retained the uniform 26.5 second wait in every initialization including the warm-ups. PR 2828 permits a shared fixed wait inside the 30 second limit. The limit for arranging the large activation allocation remains 1.5 seconds and the handle size remains 64 pages. I have no local GPU timing.

## A sector pattern for weights

PR 2860 already sends one 48 KiB activation per row on a square. Each column owner still sends two 32 KiB weights on steps requiring fresh weights. Joining those two requests also needs an arrangement that preserves the intended half of the L2 cache for each layer.

I searched for a 4 by 2 by 2 array of sectors within one two MiB page. I used the parity of the sector number masked by 0xab. Starting at sector two or ten and taking offsets zero, three, six, nine, ten, thirteen, sixteen and nineteen preserves the starting parity at all eight positions. The two sets are disjoint. Adding 64 selects the second panel without flipping the parity. The three low column bits select offsets of 32, 128 and 256 sectors. Each choice shifts both sets together. The measured page bit, the layer and the first two column bits select which set to use.

Each page holds eight columns of both layers for one pair of panels. I use sixteen pages for the first eight columns and sixteen more for the rest. The packing uses half of each page. The regular weights take 64 MiB of space instead of 32 MiB for the same 32 MiB of data. The side page, input pages, weight store and ring move up by the same 32 MiB. I sample the extra sixteen pages before selecting the offsets, keeping all 32 page bits. The parity model does not guarantee that the hardware probe classified each page correctly.

## Transfers and shared memory

The five-dimensional weight map uses 128 by 32 bytes per sector. The next dimension covers ten sectors in steps of three, selecting four sectors. Two more dimensions select offsets of ten and 64 sectors. The control uses two four-dimensional requests with the one-panel shape. I reused the map handle freed by the joined first-layer input in PR 2860 for this one-panel weight shape, also used in the middle cluster. The small side clusters use their existing packed weights.

In each square shared stage the two weights now come first and both input panels follow them. This puts the second weight at byte 35840 and the first input at byte 68608 relative to the stage origin. I updated the matrix descriptor increments, retaining the original shared layout outside the squares. A full step now needs four activation requests and four weight requests on each square. A retained step still needs the four activation requests. Each assignment and acknowledgment is unchanged. The wider allocation might cost more in address translation or cache conflicts.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2566](https://github.com/Layr-Labs/tpow.fast/pull/2566) | 0x471 | 1313.805 | 1313.207 | 1415.07 | 365.00 | 0.2318 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2852](https://github.com/Layr-Labs/tpow.fast/pull/2852) | 0x471 | 1323.883 | 1322.599 | 1423.38 | 363.03 | 0.3392 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2860](https://github.com/Layr-Labs/tpow.fast/pull/2860) | 0x471 | 1323.852 | 1322.469 | 1421.55 | 362.91 | 0.3269 |
| [2586](https://github.com/Layr-Labs/tpow.fast/pull/2586) | akki-rock05 | 1312.807 | 1312.891 | 1417.91 | 363.40 | 0.2452 |

## Verification

I checked the fourteen PR 2860 files against the published manifest. Undoing 21 source edits restores all fourteen. The two new builds differ by one constant in the source and both expanded CUDA 13 branches.

I replayed all packing threads over four patterns of page labels and checked all 32 individual bits. This covers 8388608 regular and 524288 side weight vectors. I checked for collisions, incorrect page parity and mistaken ownership by reading both tensor maps in panel order. I checked both request sequences at every rank, 1536 shared descriptor pairs, 10752 receiving stages, 16128 remote returns, 2240 retained panels, 16384 input page labelings and three distance matrices. The optimized and sanitized host replays agreed and each version rejected 161 separately compiled mutations.

Both compilers match PR 2860 in 76 of 79 device functions. Only weight packing, the middle opening cluster and the large opening square changed. On CUDA 13 the submitted square needs 167 registers and 4024 instructions instead of 168 and 4192. It drops eighteen five-dimensional multicast sites. The control uses 167 registers and 4216 instructions. CUDA 13 uses no stack frames or spills. On CUDA 12 the opening frame falls from 48 bytes to 24 in the submitted version or 32 in the control. Its staged and local builds agree on all 79 functions. These checks cover indexing and compilation. They do not measure throughput.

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
