# Test sixteen pitched rows in the closing weight map

## Experiment

In PR 3053 the closing layers read whole 32 KiB panels with one two-dimensional transfer. Each panel spans eight consecutive 4096-byte sectors of one aligned page. Under the existing NVL placement model exactly four sectors are on each half. I kept one two-dimensional transfer per intact panel and changed the spacing between its sixteen rows of 2048 bytes. The question is whether reducing cross-partition reads can pay for a coordinate lookup and a larger address range.

I store one panel number on each of 32 additional two MiB pages. Each page contains the sixteen columns of both layers for that panel number. Two adjacent columns use the two halves of a 4096-byte sector. The other layer uses the adjacent sector with its low sector bit inverted. That bit reverses the predicted partition. This assignment works for either measured phase, since exchanging the two layers has no effect on which rows overlap.

## Choosing the pitch

For a fixed pitch I enumerated all possible starts that keep sixteen rows on one page. I used groups of four adjacent 2048-byte positions and a pitch divisible by four positions. For each residue modulo the pitch I selected disjoint intervals of sixteen rows. A second search assigns a total of eight starts across those residues to maximize the number of rows on the requested side under mask 0x0ab000. Two candidates scored 108 out of 128, at pitches of 20 or 40 positions. I chose 40, or 81920 bytes. All 128 residues modulo 128 occur four times per page among the 512 stored rows. The shorter pitch has between two and six occurrences. I do not assume these residues are the actual cache sets.

I used the existing five-vote sampler in two groups of sixteen pages. With the original closing assignment, layer three is on the other side from the first group of regular opening clusters and layer four is on that first side. The host writes 1024 coordinate pairs before enabling the pipeline. Packing and reading use the same pairs. The new packed image takes 67174400 bytes at the end of the slab including row padding. Each source row and each output position remains unchanged in the original image, which supplies the partial requests and fallback. All original matrix products, phase checks, worker timing and the fixed 26.5 second wait in every worker are preserved.

## Checks and risks

I extracted the placement, voting, coordinate, packing and tile expressions from both compiler expansions. I tested all 32 five-vote inputs on every page, then four full placement patterns. The C++ replay labels all 2097152 vectors per pattern by matrix and source position. It checks bounds, exactly one writer, the full contents read back via the two-dimensional descriptor, and zero writes in the gaps. The fitted model puts 216 of the 256 rows on the target side per layer per page, or 84.375 percent. A wrong placement prediction can cost time without changing the source coordinates shared between packing and reading. Both pitches passed under optimization and sanitizers and the test caught 25 deliberate errors for each. The two eight-unit host tests, cluster checks and activation tests passed too.

On CUDA 13 the regular closing kernel grows from 4696 to 4728 instructions with 168 registers and zero stack. All 79 original device functions keep their resource summaries, with 71 retaining identical instruction words. The new pack kernel uses 13 registers and 40 instructions. Only that kernel changes instruction words between the two pitches. Larger stride, address dependencies, cache misses and extra packing are reasons the placement estimate might not translate to a speedup. I have no local H100 result.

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
