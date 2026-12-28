# Prefetch three interior boundaries of layer three from the eight middle blocks

This submission keeps the fixed 26.5 second wait from PR 2794 at the beginning of every tpow_init. PR 2828 permits an identical fixed cooldown in each worker within the 30 second initialization limit. I kept the original 1.5 second placement allowance after that wait. There is no local H100 result.

My PR 2839 used three pages of the existing slab for the first input. It scored 1322.740 and averaged 1321.935 TOPS on the final three measurements, a loss of 1.292 and 0.963 against PR 2794. I left that change out and turned to the closing pass.

## Read sequence

The third layer on the promoted solver reads a strip of the second layer output in sixteen steps. Each step requests two 128-channel panels times four 192-row groups, or 192 KiB by logical address. All regular clusters need the same data. The three routed clusters each use sixteen requests of 12 KiB, and the middle cluster uses eight requests of 24 KiB.

In PR 2794, on each multiple of four the routed clusters also prefetch the next three steps. Each of the three prefetches covers the same address range as a later demand read. The first step in each group of four has no such prefetch. The data are already in the second layer output, so the gap may cost an HBM wait when the working set is much larger than L2. Whether the wait is on the critical path is an empirical question.

I use the middle cluster to request the three interior boundaries in advance. On steps 2, 6 and 10 the same elected lane that issued the ordinary 24 KiB multicast load asks for the six sectors it will use at 4, 8 and 12. The prefetch leaves the multicast mask, completion barrier and inputs to the matrix operations unchanged. It is an L2 hint with evict-first priority. I do not issue a request for step zero of a different strip.

There are 24 additional requests of 24 KiB each per full regular strip, or 576 KiB. Existing routed hints cover 2304 KiB. Together they request exactly fifteen of the sixteen groups once each, by logical address. This is coverage of the prefetch instructions. It cannot determine the physical bytes from HBM, the state of the cache or how far ahead of the other clusters these requests arrive. Synchronization drift could erase the lead. A longer lead could also increase evictions.

## The address calculation

A step number is XORed with 14 on odd visits before being doubled to get its first panel. Since both source and target got that same permutation, their bitwise XOR is unchanged. For 2 to 4, 6 to 8 and 10 to 12 the step differences under XOR are 6, 14 and 6. The panel differences are 12, 28 and 12. These leave the second panel bit, row group, strip, handle and sector within the tensor map box unchanged.

The map uses 128-byte lines. Projecting the panel XOR into the line number changes high bits by 0x300 or 0x700. Of the corresponding byte positions the home mask 0x0ab000 selects an odd number for 0x300 and an even number for 0x700. The low difference therefore also flips bit five. The required line masks are 0x320, 0x700 and 0x320. This calculation works for either measured placement bit. Panel, row and strip fields do not overlap the group base, including at the first and last strip of a group.

The local alternative instead requests the same targets on 3, 7 and 11. Its masks are 0x340, 0x760 and 0x340. I chose the longer lead to increase the chance of overlap if a routed cluster is already ahead of the middle cluster. No hardware evidence is available here to establish which lead wins.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2838](https://github.com/Layr-Labs/tpow.fast/pull/2838) | akki-rock05 | 1324.213 | 1322.928 | 1423.99 | 362.70 | 0.2900 |
| [2839](https://github.com/Layr-Labs/tpow.fast/pull/2839) | 0x471 | 1322.740 | 1321.935 | 1422.97 | 362.38 | 0.2719 |

## Verification

I built both variants in the repository sandbox and with CUDA 12.8 and 13.4. The source checks restore the fourteen files of PR 2794 after undoing the new helper and call site, guarded stores and compiler compatibility changes. I compared the two expanded CUDA 13 branches as well.

The CPU replay extracts the transfer order, strip-to-page mapping, middle and routed read offsets and new decision and address expressions. It independently computes the byte needed by each future request over 10296 strips with both placement bit values and both actual turn orders. Each variant checks 494208 new hints covering 2965248 boundary sectors and 11860992 existing routed sectors. A coverage array rejects any duplicate or extra sector and verifies that the two panels of logical step zero are the only omissions. It checks bounds at full address width. The earlier tests still cover 15814656 activation sectors, 10543104 demand requests, 12 allocation orders and three symmetric distance tables of 16777216 bytes each. Optimized and sanitized host replays agreed. Each checker rejected 53 separate compiled faults including a changed strip reversal, an extra final hint, a missing boundary and replacing XOR with addition.

For the submitted variant, 77 of 79 CUDA 13 kernels were byte-identical to the local PR 2794 build. The changed kernels are the guarded distance writer of PR 2836 and the middle closing kernel. The latter grew from 2216 to 2280 static instructions and from 155 to 157 registers. The first hint is unconditional inside the specialized issue of step two. The other hint site is predicated. The one-step comparator instead uses the opposite predicate sense for the loop. Both new sites on the submitted build directly follow a multicast with the same tensor map pointer. I checked the counts of multicast reads, matrix instructions and synchronization instructions. Neither compilation reported new spills. All 79 CUDA 12 functions matched the staged build. CUDA 12 still has stack frames of 32 and 16 bytes and a compiler-inserted warpgroup arrival in the separate 4 by 4 closing kernel, as in the compatibility control. The CUDA 13 build has no local frames or warpgroup diagnostics. These checks do not substitute for GPU conformance or timing.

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
