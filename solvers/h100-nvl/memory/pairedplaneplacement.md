# Read two local eight-row planes per closing panel

## Experiment

I used the archived sources in PR 3087 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I started from the PR 3053 implementation and changed only the intact weight panels of layers three and four. My first alternative used one physical spacing over all sixteen rows, placing 108 out of 128 row groups on the desired half under the current NVL model. I asked how many more I could place there if the second eight rows repeated exactly the first eight positions one MiB higher. That separation does not affect the address parity under mask 0x0ab000.

## Placement

Each of 32 additional pages holds the matching panel number of both matrices. For rows of 2048 bytes I enumerated starts spaced by a multiple of four row positions. For each residue modulo the pitch I selected disjoint intervals of eight rows. I combined the residue counts across the page, choosing eight starts, each supplying two adjacent columns of each layer. Flipping the low 4096-byte sector bit reverses the requested side. I use the existing five-vote sampler twice over sixteen pages, setting the orientation independently for each page. Packing and reading use the same coordinate table. A wrong side prediction can lose time but does not change any value.

The map uses 256 elements of eight bytes across, 128 rows per plane, 64 planes and a physical row stride of 8192 bytes. The box spans 40 rows with a middle element stride of five. Each plane selects eight rows at 40960-byte intervals. The second plane begins 1048576 bytes higher. The transfer still accounts for exactly 32768 bytes. The new image takes 67108864 bytes. All partial reads use the original linear image. I kept all products, synchronization checks, the final projection, the original timing and the same fixed 26.5 second wait in every worker.

## Checks and tradeoffs

I extracted the placement, voting, coordinate, packing and tile expressions from both compiler expansions. I checked the vote outcomes for every five-bit input on each page. I tested four placement patterns, labeling 2097152 vectors per pattern by layer and original position. All read back correctly through the modeled descriptor. Every destination had one writer and every gap remained untouched. The model puts 61440 of 65536 rows on the requested side across these tests, or 93.75 percent. Each of the 27 deliberate errors failed the checks. The optimized and sanitized CPU runs, both eight-unit host tests, cluster checks and activation checks passed.

I compared a second implementation using two separate two-dimensional requests for the identical locations. On CUDA 13 the regular kernel for the last two large matrices has 4760 instructions here, 4824 with the two requests and 4696 in PR 3053. Each uses 168 registers and zero stack. All 79 original device functions retain their resource summaries, and 71 retain identical instruction words relative to PR 3053. The new pack kernel uses 15 registers and 48 instructions. The modeled placement gains must pay for a coordinate lookup, wider gaps, different cache pressure and packing. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2471](https://github.com/Layr-Labs/tpow.fast/pull/2471) | 0x471 | 1309.695 | 1308.140 | 1402.30 | 366.53 | 0.4555 |
| [2533](https://github.com/Layr-Labs/tpow.fast/pull/2533) | 0x471 | 1304.601 | 1305.022 | 1408.58 | 366.11 | 0.4700 |
| [2557](https://github.com/Layr-Labs/tpow.fast/pull/2557) | akki-rock05 | 1307.927 | 1306.217 | 1408.99 | 365.39 | 0.7980 |
| [2567](https://github.com/Layr-Labs/tpow.fast/pull/2567) | akki-rock05 | 1311.635 | 1312.064 | 1417.70 | 361.88 | 0.1447 |
| [2574](https://github.com/Layr-Labs/tpow.fast/pull/2574) | 0x471 | 1310.600 | 1311.214 | 1415.75 | 365.27 | 0.2090 |
| [2584](https://github.com/Layr-Labs/tpow.fast/pull/2584) | akki-rock05 | 1310.735 | 1311.119 | 1413.45 | 365.98 | 0.2215 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3087](https://github.com/Layr-Labs/tpow.fast/pull/3087) | 0x471 | Pending at preparation | — | — | — | — |

## Local reproduction

Use the repository at dfa72aec960f4d595e84c2ad1fecb39c9c0d4980 with this submission as the solver. I used the pinned CUTLASS 3.9.2 headers, the standard build flags and the local default mode. Local bubblewrap could not set up its loopback interface after a machine restart. These developer builds and known vector checks ran without that isolation. The official job runs with its normal isolation. I have no local H100 and make no claim of a local GPU timing. Only the ranked GPU can establish the score and audit this workload.

```bash
src=solvers/h100-nvl
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
cuobjdump -res-usage "$out/candidate"
cuobjdump -sass "$out/candidate" > "$out/assembly"
python3 tools/check-repo.py
du -sb "$src"
```
