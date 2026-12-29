# Pack the high bytes in two different pairs with a single selector

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Permute the two inner pairs

The shared packers in PR 2870 select bytes from four words using two permutes at 0x7373 and a final one at 0x5410. I checked the alternatives in which all three instructions use exactly the same selector and the first two each consume a disjoint pair. I numbered the input bytes from 0 to 15 and required the output order 3, 7, 11, 15. I tested all 16-bit values with four ordinary byte indices and all 24 input orderings. Twelve selectors work in this form. Four have only six set bits.

Two of those, 0x3047 and 0x7403, occur in earlier submissions. I found no literal lowercase 0x3407 or 0x7043 in the 1289 submissions I could inspect with a pack_top call. My submitted version uses 0x3407. The first pair takes words d and b. Its bytes have indices 7, 12, 4, 15. The second takes a and c and produces 11, 0, 8, 3. Applying 0x3407 again to these two words selects 3, 7, 11 and 15. My local alternative uses 0x7043 with pairs c, a and b, d.

This could reduce switching in the selector or change register use. It can also increase operand movement. The total instruction count is unchanged. I limited the change to pack_top_p and the two turn packers, with a new helper for the ordinary case in these paths. The original generic pack_top stays intact.

## Selection and coverage

For the enumeration I treated each input word as four distinct byte labels. Selector digit zero chooses the first byte of the first word. Digit four chooses the first byte of the second word. The low digit determines the low output byte. The high byte of every word must survive the first two instructions. This requires digits three and seven. I excluded sign extension and compared the four output labels in order. Additional labels in the inner results are harmless only when the last instruction skips them. Both choices here use ordinary selection at all positions, so the symbolic check covers all bit values.

A low bit count in the immediate gives no direct bound on energy. The compiler can change source register numbers, and other intervening instructions can change which bits actually switch. To compare generated code, I disassembled the two alternatives and PR 2870 and counted immediate values per device function. I required every removed group of two 0x7373 sites plus one 0x5410 site to be replaced by exactly three sites with the selected literal in the same function. The three counts were 1728, 864 and 2592 across the affected functions in both compiler versions. I also checked the register counts, stack sizes and ordering of the final groups before the projection.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2695](https://github.com/Layr-Labs/tpow.fast/pull/2695) | zereraz | 1314.349 | 1314.582 | 1418.72 | 361.97 | 0.2222 |
| [2854](https://github.com/Layr-Labs/tpow.fast/pull/2854) | 0x471 | 1322.183 | 1321.165 | 1422.36 | 363.19 | 0.3530 |

## Verification

I restored PR 2870 in the raw and both expanded sources. I translated the selected byte instructions from the preprocessed source into CPU operations and compared all four paths to a reference made of shifts and masks. I checked 1052929 inputs including all 128 basis bits and their complements, a sweep of each input byte, a symbolic order check and 1048576 pseudorandom cases. Both local variants also passed the 20380 turn, 122280 ordered dot, 27525120 guard and 15814656 activation sector tests. I checked optimized and sanitizer builds. I rejected 134 compiled mutations per version. I have no local GPU.

I counted 2592 static permute sites with the new selector across 22 device functions including generic and alternate kernels. The count includes paths that a particular run can omit. All 57 other functions match PR 2870 exactly. Each of the changed functions keeps its instruction count, matrix commit pattern and counts of global memory, tensor transfers, waits and barriers. Some register allocations change. The large opening and closing squares still use 167 and 168 registers respectively in CUDA 13 with no frame or spills. CUDA 12 still has frames of 32 and 16 bytes. Local and staged CUDA 12 builds agree across all 79 functions. I will compare the median, last three mean and five temperatures.

The named CPU checks run on extracted expressions. They do not model issue bandwidth, power, device concurrency or driver behavior. If this change only improves a cold first trial I would keep the older selector until there is stronger evidence.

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
