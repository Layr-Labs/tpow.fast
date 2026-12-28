# Load full panels and send three remote returns in layer three

I kept the same 26.5 second wait in every initialization including the warm-ups. PR 2828 permits this within the 30 second limit. The limit for placement is still 1.5 seconds and each handle contains 64 pages. I have no local GPU timing.

## Third layer

My PR 2848 reduced traffic between blocks in the second layer. I am testing a similar change for the third layer. The two layers use different input maps and store different data at the front of shared memory. I kept the original six-page handoff of PR 2848 and the linear weight addressing of PR 2794. The smaller clusters keep their prior transfers.

Within each four by four cluster, the second bit of the local rank alternates which eight blocks issue the activations. Each issues one 24 KiB panel using the existing three-dimensional map for a complete panel. Its six sectors are 128 MiB apart. The high bit of the column selects the panel in each row. When the step requires fresh weights, each of the other eight blocks transfers one 32 KiB panel to its column. The low bit of the row selects that panel. The destination of each weight panel is 24 KiB after the corresponding activation panel, with 56 KiB between the panel bases. The layer retains its original stage stride.

A fresh step takes 16 multicast requests instead of 24. A retained step takes eight instead of 16. Each consumer still sees the same 48 KiB of activations and the same 64 KiB of weights where required. Multicast bytes alone do not measure throughput. In particular each activation has a larger transfer on one sender.

## Release and next input

The three warpgroups still join locally. The sender now needs acknowledgements from only its three peers. A consumer sends three remote returns. A square goes from 80 returns including eight local to 48 remote ones. I retained the local readiness event at the strip boundary, the weight reuse rules and the separate fourth layer.

Every fourth step, the three regular third-layer squares look ahead by one, two or three steps. Eight activation owners each issue one full-panel hint in place of sixteen half-panel hints. A comparison build gives the identical hint addresses to the weight owners. This tests where the prefetch work lands. The inherited helper name and comment refer to layer two, but the third-layer square now also uses that helper.

An initial local build retaining ten bias pairs spilled eight bytes. I withheld it. Both final builds retain eight pairs in registers in this path. The other 24 are read from shared memory during the original epilogue. This adds shared reads and could trade away the savings from the transfer protocol.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2502](https://github.com/Layr-Labs/tpow.fast/pull/2502) | 0x471 | 1314.402 | 1313.713 | 1418.72 | 364.48 | 0.5055 |
| [2825](https://github.com/Layr-Labs/tpow.fast/pull/2825) | 0x471 | 1311.571 | 1310.388 | 1414.26 | 365.34 | 0.5572 |
| [2851](https://github.com/Layr-Labs/tpow.fast/pull/2851) | 0x471 | 1322.400 | 1321.401 | 1422.16 | 363.24 | 0.3354 |
| [2853](https://github.com/Layr-Labs/tpow.fast/pull/2853) | 0x471 | 1323.180 | 1321.968 | 1421.76 | 362.63 | 0.3808 |

## Verification

I checked the source against all 14 files in PR 2848 and compared the two expanded device branches. On CUDA 13, 78 of 79 device functions match PR 2848. The changed square still uses 168 registers and 4680 instructions in the submitted variant, with eleven three-dimensional multicast sites and five prefetch sites. The comparison uses 4704 instructions. Neither has a local frame or spills. On CUDA 12 the changed square loses its prior 16 byte frame. The opening kernel retains a small frame and the older compiler still inserts warpgroup synchronization. All 79 staged bodies match the local build on that compiler.

I checked 4608 receiving stages and 13824 remote returns separately in each of layers two and three. The third layer includes 2304 activation panels, 2064 weight panels and 576 hints across six visits. Over 10296 strips and two placement labels the checker covered 15814656 activation sectors, 7907328 requests instead of 10543104 and 11860992 prefetched sectors. I verified the 12288 bias pair addresses. The first handoff replay used two distinct populated tables before checking the release logic. It checked 16384 page labelings, 29884416 sector owners and 2359296 first-layer writer vectors. I also rechecked the three distance matrices. Optimized and sanitized host replays agreed and each variant rejected 108 independent compiled faults. These tests do not establish device overlap, clock behavior or speed.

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
