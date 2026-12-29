# Read a closing weight panel with a single two-dimensional pitch

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Why try one pitch

I want to keep each closing weight panel on the half nearest its consumers without adding a third dimension to the transfer. I searched placements of a 32 KiB panel in one two MiB page under the existing address mask. I considered 16, 32, 64, 128 and 256 equal rows with 16-byte alignment, a nonnegative start and a positive pitch at least as large as a row. Only the sixteen-row case admitted a constant predicted half for every byte. There were 44 possible pitches and four when both pitch and start had to be multiples of 2048 bytes. This search does not cover multiple pages or unequal rows.

## Layout

Each page holds four panels. The two columns of the third layer use one pair of adjacent 2 KiB starts. The corresponding fourth-layer panels use the other pair, 4096 bytes away. Five startup votes per page decide which layer gets which pair. An inaccurate vote changes the placement choice and leaves the byte mapping intact. The submitted pitch is 139264 bytes. The local comparison uses 122880. A full transfer takes all sixteen rows, a split transfer eight rows starting at zero or eight. The narrow third-layer pair reads a whole panel in one request. The middle and large clusters still multicast their weights.

I reserved 256 pages and one extra page for alignment and descriptor extent. This is intentionally sparse. The extra repack writes 32 MiB for each set of new weights. A longer address calculation, the repack or the larger virtual span could erase any gain.

## Mapping check

For each index of the 32 input panels, eight consecutive pages cover the sixteen columns. A page number multiplied by 1024 gives its first 2 KiB row. I add twice the predicted side and the column parity to locate the first row for the fourth layer. The third layer toggles bit one of that row index. Advancing fifteen times by 68 rows and adding the largest initial displacement of three reaches row 1023, the last row in the same page. This is also why the two matrices cannot collide. The smaller pitch in the comparison build ends sooner.

The setup divides the starting row by the pitch on the host. It stores quotient and remainder in one word for the transfer. With the 64-bit element type, a 2 KiB remainder step corresponds to 256 elements. A one-row mistake could put a layer on the wrong side, while a stride mistake could change the numeric input. I compared the packed byte destinations in the replay against both transfer shapes.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2865](https://github.com/Layr-Labs/tpow.fast/pull/2865) | 0x471 | 1320.031 | 1319.603 | 1421.55 | 363.79 | 0.4068 |

## Verification

I compared all fourteen files with PR 2870 and recovered the original expanded sources in both compiler branches. The host replay checked 8192 vote patterns, 4096 panel reads, 8388608 full and 8388608 split vector checks per build. I also ran the earlier 27525120 guard cases, 122280 ordered dots and 15814656 activation sectors. Both optimized and sanitizer versions passed. Each build rejected 158 separately compiled changes to the replay. I have no local GPU.

I compared the device functions with PR 2870 in both compiler versions. Seventy-five match exactly. Two constants in one setup function moved by 2048 bytes, the three closing kernels changed and I added one packer. Both large closing squares still issue 152 matrix instructions and retain the extra observation on the fourth-layer return path. I counted 34 two-dimensional multicast sites in the CUDA 13 square, up from 32. It uses 168 registers and 4856 instructions with no stack or spills. The CUDA 12 square uses 168 registers, 5200 instructions and a 24-byte frame. Its local and staged builds agree. The comparison build differs by a single immediate in the packer. I will compare the official median, final three mean and five starting temperatures.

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
