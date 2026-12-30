# Split only the final opening step after retiring full-width accumulators

## Why a last-step split

I used the archived sources in PR 3047 as the split control alongside the unsplit opening square. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I want the last group of matrix products to overlap the first set of global output stores. PR 3047 uses two 128-column groups for every step. That gives the compiler disjoint accumulator ranges at the cost of twice as many matrix instructions. My earlier attempt to split only the final step produced one wait per matrix instruction. The p1 and p2 notes in memory/campaign.md in PR 2794 discuss this serialization too.

## Register lifetime

I now close the full-width lifetime after step fourteen and open two half-width lifetimes. After a wait for zero, each thread passes its 128 accumulator words through separate 32-bit register operands before the ordinary warpgroup fence. The inputs and outputs of each move are bitwise identical. The point is to let the compiler allocate both narrower groups without keeping the original wide group live. I checked the actual registers in both builds. The wide accumulator starts at R24. The two halves start at R24 and R88. Between the final wide wait and the first narrow matrix instruction there is no reference to R24 through R151. The compiler eliminates the copies and leaves the words in place.

## Execution

Steps zero through fourteen use the original signed 64 by 256 by 32 products. The third warpgroup keeps the paired returns through step thirteen. All three warpgroups retire step fourteen before the shape change. At the final step I split the 256 columns in half. The first eight products use the original weight base and the next eight use a displacement of 256 descriptor units at 16 bytes each. The two halves see the same activations in the same order. I commit each half separately.

I wait for one group before packing the first 64 words per thread. The first four output chunks do not read or reset any word in the upper range. The existing output schedule reaches chunk four next. At that point I wait for zero, fence the remaining words and return the shared stage. I retain eight bias pairs in the opening loop and use the original low-word descriptor increments. All activation and weight addresses, integer arithmetic, output locations, the issuer acquire and the closing kernel stay the same.

## Checks

I replayed both compiler inputs in optimized and sanitized host tests. Each replay checked 196608 accumulator results against scalar references across three warpgroups and 50331648 signed products including extreme inputs. A separate model checked two stages and 128 register words on two visits per warpgroup. It caught eight broken wait, partition and release choices. A dependency graph spanning sixteen ranks covered 816 events and detected ten injected cycles.

The opening square uses 4144 instructions and 161 registers with no stack in CUDA 13.4. With 12.8 it uses 4576 instructions, 168 registers and a 16 byte frame. The main loop region in both disassemblies has zero local loads or stores. I counted 72 full-width and 16 half-width matrix instructions and 15 waits. The corresponding counts were 80 full-width and 15 waits before any split and 160 half-width and 15 waits in PR 3047. Between the last two waits I counted 48 byte-permutation instructions and three global stores in 13.4 and 48 permutations and four stores in 12.8. No instruction in that interval refers to the pending upper registers.

The other 78 device functions match the control in each compiler. I built a second form with two words per register move. It generated the same 79 functions as the scalar form, so I kept the simpler scalar implementation. Only a ranked measurement can tell whether the overlap pays for the separate return at step fourteen and the extra eight matrix instructions in the disassembly. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [628](https://github.com/Layr-Labs/tpow.fast/pull/628) | AbdelStark | 1291.269 | 1291.123 | 1400.07 | 370.34 | 0.2408 |
| [852](https://github.com/Layr-Labs/tpow.fast/pull/852) | 0x471 | 1299.660 | 1299.013 | 1409.59 | 368.27 | 0.4330 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3047](https://github.com/Layr-Labs/tpow.fast/pull/3047) | 0x471 | Pending at preparation | — | — | — | — |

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
