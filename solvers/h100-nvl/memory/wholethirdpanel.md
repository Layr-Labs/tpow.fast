# Distribute the three-page input panels across the third layer

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## Why try the third layer again?

PR 2855 distributed whole panels in the closing kernel after changing the opening kernel to the version in PR 2848. In PR 2850 I changed the storage at the boundary between the two kernels. It makes a complete third-layer panel accessible as a single four-dimensional request. The middle and side paths already use that descriptor. The large square continued to ask one block for the first two warpgroups and another for the last group. On that square a block sending a weight might also issue a 16 KiB input while another block only sent an 8 KiB input.

I retained all the descriptors and the producer from PR 2850. On a step requiring fresh weights I ask each of the sixteen blocks of the third-layer square for one panel. Eight blocks supply an input of 24 KiB each. Eight supply a weight of 32 KiB each. All recipients see both full inputs on their row and both weights on their column. The number of input requests falls from sixteen to eight on the square. A step that reuses both weights issues eight inputs, with eight blocks idle for data transmission. The same receiving barriers still count the same number of bytes at each block.

## Which block supplies each panel?

Number the rows and columns from zero. On even steps I assign inputs to the two quadrants where the high bit of the row differs from the high bit of the column. On odd steps I assign them to the two other quadrants. I also compiled and replayed the reverse orientation locally. The low bit of each input sender's column selects its panel. A weight sender uses the low bit of its row for the corresponding weight. Within its row or column each sender therefore has exactly three other readers. The third descriptor spans both 4 KiB sectors of each of the three groups. The starting coordinate is that of the former first slice and the destination is the start of the corresponding shared panel.

I kept the bursts of future input hints at steps zero, four, eight and twelve. Each input sender on these steps submits one hint. Cluster four covers the next step, cluster five the one after that and cluster six the third future step. A future step may use different senders. What matters for this hint is that it points to the right source. Across the two address labelings in my replay the number of hints fell from 3,953,664 to 1,976,832. The covered sectors remained 11,860,992.

## When storage can be reused

Here a return is permission for the producer to reuse the consumer's storage. Every block still attends the local 96 thread synchronization. We can drop the local block from the set of replies because its issuing warp must already pass that join. Each of the remaining blocks votes once on the selected row or column. The resulting 48 messages per square replace 80 on each step. The two orientations of the destinations are related by a rank XOR of six. I reuse the existing upper return table from the fourth layer. In the first half of the rows lane zero names the local block, and in the second half it is lane five. An initial local test used the low row bit in the lane calculation too. The full rank replay rejected that version before submission. The final implementation excludes lane zero in the first two rows and lane five in the last two.

I kept the wait even on a sender with a retained weight. A step still arms its ready barrier and the block still consumes the input. It will need its old weight again before fresh data can replace it. The counters alternate between two physical slots and two generations within each slot. A host model with 96 steps includes the delayed retirement by warpgroup two on even steps and the fact that the issuing warp posts the following step before finishing the current one. I checked the order between each use, the next overwrite and the following phase of the same counter.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2868](https://github.com/Layr-Labs/tpow.fast/pull/2868) | 0x471 | 1322.210 | 1320.848 | 1423.58 | 363.26 | 0.3401 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2873](https://github.com/Layr-Labs/tpow.fast/pull/2873) | 0x471 | 1321.030 | 1320.439 | 1422.57 | 363.38 | 0.2325 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |
| [2859](https://github.com/Layr-Labs/tpow.fast/pull/2859) | 0x471 | 1323.149 | 1321.948 | 1423.78 | 362.56 | 0.3768 |
| [2874](https://github.com/Layr-Labs/tpow.fast/pull/2874) | 0x471 | 1322.728 | 1322.029 | 1421.96 | 363.52 | 0.2935 |

## Verification

The order model found 5,696 ordered deliveries, 320 checks of an older retained weight and 4,416 orders between a wait and a subsequent return, for each orientation. Removing a peer edge, selecting another live generation, selecting a missing generation and adding a dependency cycle all failed as expected. I used a separate C++ host replay of the actual routing expressions for 768 full input sends, 688 weight sends and 672 interior acknowledgments. The activation replay covers 15,814,656 sectors and 7,907,328 request cases across the three reader layouts. It covers both directions of traversal, including the first tile. The fourth-layer guard test checked 27,525,120 cases and the signed replay compared 122,280 dot products.

To keep the hot kernel free of spills on CUDA 13 I reduced the number of early bias pairs from ten to six on the third layer and five to four on the fourth. My first compiled version with the previous counts had 20 bytes of spill stores and loads. Both layers use the same pairs as before. In 589,824 checked pairs per layer, 73,728 on the third and 18,432 on the fourth moved to shared reads. The first archive verifier still required the old request count along with the new one. I fixed its check to verify both the new count and the unchanged future sector coverage. Both orientations rejected 141 independent compiled faults and passed optimized and sanitized host replays.

In both compilers 78 of 79 device functions match PR 2850. With CUDA 13 the submitted closing square has 4728 instructions, 167 registers, no stack and no spills, versus 4776 instructions and 168 registers on PR 2870. The fourth-layer handoff barriers remain after six and four multiplies. CUDA 12 gives 5080 instructions and an eight byte stack frame. All staged and local CUDA 12 bodies agree. Changes to live bias values are an additional variable when interpreting the result. I will compare the official median, the final three trial mean and all five starting temperatures.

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
