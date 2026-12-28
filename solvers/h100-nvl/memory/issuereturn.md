# Move the fourth-layer issue warp only where a local return protects reuse

I retained the uniform 26.5 second wait in every initialization including the warm-ups. PR 2828 permits a shared fixed wait inside the 30 second limit. The limit for arranging the large activation allocation remains 1.5 seconds and the handle size remains 64 pages. I have no local GPU timing.

## Which warp can issue safely

A square on the fourth layer has sixteen ranks. Every rank sends one piece of an input row to all four members of the row. For each stage eight ranks also supply weight panels to the four members of their columns. The ranks with the second job alternate every step. The first warp has been both collecting the releases from the three local warpgroups and issuing the next transfers. I want to test allowing that warp to advance to its matrix work while another warp takes the heavier set of transfers.

A direct change for all ranks would lose an ordering guarantee. Each receiver sends five returns. Three go to the other members of the same row. The two others go to the two weight senders of its column. A rank with both jobs therefore receives three row returns and four column returns. One of those four is from its own block, after each local warpgroup has joined the release barrier. The other ranks receive three row returns and no local one. They rely on the issuing warp also being the one that waits for the local group.

I move the issue only on the seven-return ranks. During steps two through twelve, when issuing the next step, the submitted version elects a lane of warp four there. The alternative uses warp eight. Three-return ranks keep warp zero. The selected warp first waits for the same empty counter with the same parity. Completion on a seven-return rank includes the local release. Warp zero still sends every acknowledgment assigned to the block.

The initial transfers and the special last steps stay with their existing owners. The input and weight coordinates, byte counts, multicast masks, ordering of matrix operations and the two stages in shared memory are unchanged. Redistribution could also delay a different warpgroup. Earlier timing studies on other builds caution against treating time spent waiting by one group as time lost by the entire pipeline.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2861](https://github.com/Layr-Labs/tpow.fast/pull/2861) | 0x471 | 1323.126 | 1322.097 | 1422.97 | 363.12 | 0.3147 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [1301](https://github.com/Layr-Labs/tpow.fast/pull/1301) | 0xChqrles | 1305.656 | 1305.831 | 1410.81 | 366.09 | 0.2993 |
| [2130](https://github.com/Layr-Labs/tpow.fast/pull/2130) | zereraz | 1246.667 | 1247.181 | 1470.74 | 355.36 | 0.6689 |
| [2859](https://github.com/Layr-Labs/tpow.fast/pull/2859) | 0x471 | 1323.149 | 1321.948 | 1423.78 | 362.56 | 0.3768 |

## Verification

I matched all fourteen files of PR 2850 against the published manifest. Undoing two edits restores the parent. I checked the expanded code after removing the helper and all eleven expansions of its call. It matches the earlier expanded source after normalizing line numbers in diagnostics.

The host model checked each possible physical square index, all sixteen local ranks and all eleven interior issue steps. I counted 1232 issue decisions, 39424 possible elected lanes, 5544 remote and 616 local returns. I checked which senders each receiver needs and independently counted the returns to those senders. A dependency graph for the interior included 7728 events in total, the stage reuse waits and the extra wait before publishing the input prefix. All events could complete in the model. This calculation assumes the first two required stages are supplied and does not simulate device timing or the transitions at the ends. I also checked 15814656 activation sectors and three distance matrices. Optimized and sanitized host replays agreed and each version rejected 87 compiled mutations.

Both compilers match 78 of 79 device functions from PR 2850. Only the large closing square changes. On CUDA 13 its instruction count remains 4784 with 168 registers and no stack frames or spills. I initially expected four direct select changes between the two alternatives. The actual four differences on each compiler are two selects, one shift and a mask. I checked all four immediates. On CUDA 12 the closing frame grows from 16 to 24 bytes. Its staged and local builds match in all 79 functions.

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
