# Prefetch two future third-layer inputs with one tensor map

I retained the uniform 26.5 second wait in every initialization including the warm-ups. PR 2828 permits a shared fixed wait inside the 30 second limit. The limit for arranging the memory remains 1.5 seconds and the handle size remains 64 pages. I have no local GPU timing.

## Two bursts

The three large squares consuming the second output were each issuing four prefetches per sender, at steps zero, four, eight and twelve. The respective squares look one, two or three steps ahead. This covers twelve of the sixteen steps. In my PR 2850 the distance between steps that differ in bit two of the index is 64 KiB. That bit lies outside the selection mask for placement. It is also separate from the 16 KiB distance between sectors in one page and the one MiB distance between panels.

I added two five-dimensional tensor maps. Both start with a 128 by 32 byte sector. The next dimension selects the two sectors in a large page. The fourth selects two steps 64 KiB apart. The final dimension selects either two pages or one page according to the existing division of the input. The first request size therefore doubles from 16 to 32 KiB. The smaller request doubles from 8 to 16 KiB.

At steps zero and eight I take the old line for a future demand and clear bit nine in 128 byte units. This is always the lower member of the pair, even when the higher member is going to be consumed first. The five-dimensional instruction then prefetches both. This covers steps one through three and five through seven in each half. The first square also uses its existing four-dimensional map with bit nine flipped to cover the midpoint. The comparison build omits this extra request.

The submitted version issues 128 prefetch instructions per strip instead of 192 across the three squares, covering fourteen steps instead of twelve. The comparison issues 96 covering twelve. Both use the old eviction policy and preserve the original demand transfers. The longer lead time could also result in more evictions before use.

## Bias reads

The first draft kept ten bias pairs available early and spilled four bytes on CUDA 13. The replacement keeps eight pairs ready and reads the remaining twenty-four during the output stage. This changes scheduling as well as prefetches relative to PR 2850. The comparison build shares the same bias split.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |
| [2858](https://github.com/Layr-Labs/tpow.fast/pull/2858) | 0x471 | 1322.772 | 1322.314 | 1422.36 | 362.81 | 0.3868 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2851](https://github.com/Layr-Labs/tpow.fast/pull/2851) | 0x471 | 1322.400 | 1321.401 | 1422.16 | 363.24 | 0.3354 |

## Verification

I checked the fourteen PR 2850 source files against their manifest. Undoing six prefetch edits and the bias adjustment restores them. The two new builds differ by one constant in the source and in both expanded CUDA 13 branches.

The host replay checks both labels across 10296 strips. It checks 15814656 activation sectors, 63258624 writer vectors and 10543104 demand requests. It expands the prefetch coordinates for both traversal orders. The submitted version covers 13837824 sectors in 2635776 requests, the control 11860992 sectors in 1976832 requests. I also checked 12288 bias pair addresses, twelve arrangements of page labels and three distance tables. I tightened an ambiguous mutation target before running the full tests. The optimized and sanitized replays agreed and each version rejected 82 compiled mutations.

On both compilers 78 of 79 device functions match PR 2850. The only change is the large closing square. Its eleven multicast load sites remain. Five four-dimensional prefetch sites become three five-dimensional sites plus three four-dimensional sites in the submitted version. The control has just the three five-dimensional sites. CUDA 13 uses 168 registers as before. Its instruction count changes from 4784 to 4760 here and 4720 in the control. There are no spills or local frames on that compiler. CUDA 12 retains two small frames. The staged and local builds there agree on all 79 functions. These checks do not establish device performance.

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
