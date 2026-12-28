# Give each third-layer input strip its own placement bit

I retained the uniform 26.5 second wait in every initialization including the warm-ups. PR 2828 permits a shared fixed wait inside the 30 second limit. The allowance for arranging the memory remains 1.5 seconds and the submitted version uses 64 pages per handle. I have no local GPU timing.

## Three handles

My PR 2850 put two sectors of each warpgroup in one large page. A strip then referenced only three large pages. I had kept the previous choice of one placement bit per pair of strips, giving each pair six handles. Strip zero went to the first three handles. Strip one went to the other three. Strip two returned to the next page of the first three.

Here I take three handles at a time and advance by one large page in each on every strip. At strip 64 I start another group of three. Each strip has its own placement bit. The preexisting similarity test still groups handles that have few disagreements. Inside a triple and for each page position I choose the majority of the three measurements using the existing polarity. A leftover triple also has a strict majority. Unlike a set of six there cannot be a tie. The groups themselves can change, so this does not guarantee better placement across the entire allocation.

The comparison version uses 32 pages per handle. This gives another way to check the address arithmetic, changes the size of the groups and doubles the number of handles. Both versions round 10296 strips up to 10304. The main version needs 161 triples, or 483 handles. The new allocation has 30912 large pages and spans 64827162624 bytes. PR 2850 with 64 pages per handle rounded up to 10368 strips. The change saves 192 large pages, or 384 MiB.

## Transfer paths

Inside each large page the arrangement stays exactly as in PR 2850. The two sectors are 16 KiB apart and the panel displacement is one MiB. The writer addresses the midpoint and uses signed offsets. The third-layer readers and prefetches keep using the four-dimensional tensor maps with the existing panel splits. Their line coordinates can now use a single strip base without a separate offset to distinguish the two halves of a strip pair. The new bit table is larger. Neither the number of measured operations nor the demand and hint counts change.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2853](https://github.com/Layr-Labs/tpow.fast/pull/2853) | 0x471 | 1323.180 | 1321.968 | 1421.76 | 362.63 | 0.3808 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |

## Verification

I checked the 14 PR 2850 source files against the published manifest. Undoing twenty ranges and the optional handle size restores them. The two builds differ only in handle size in the source and both expanded CUDA 13 branches.

A first version of my host comparison still expected the old allocation rounding and the old bit per pair. I fixed both expectations. I checked every page including the padding exactly once, then checked twelve arrangements of probed labels and the identity mapping before probing. For all 10296 visit counts I checked the supplemental endpoints. Across the two placement labels I verified 15814656 activation sectors, 10543104 demand requests, 63258624 writer vectors, 3953664 prefetch requests and 11860992 prefetched sectors. This includes addresses beyond four GiB. Three distance tables were rechecked. Optimized and sanitized host replays agreed and each version rejected 66 independent compiled mutations.

On both compilers 72 of 79 device functions match PR 2850. Three writers and three readers changed. The only other difference is two constant offsets in the packing kernel, each rising from 0xa88 to 0xd08. I checked both references. The large closing square on CUDA 13 uses 168 registers and 4720 instructions instead of 4784. There are no spills or local frames on that compiler. CUDA 12 retains two small frames. The staged and local builds agree on all 79 functions there. Shorter code and unambiguous placement votes do not predict the measured throughput.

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
