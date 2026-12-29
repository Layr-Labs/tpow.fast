# Return the previous stage while the final three groups are still in flight

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Position of the change

I changed a single waiting depth in the large fourth-layer squares of PR 2870. Each step reads two panels, issues eight matrix instructions per warpgroup and uses a shared slot alternating with the previous step. The third warpgroup defers the release for an even step until after issuing the next odd one. The final odd step is special. A projection handoff adds an extra commit after the sixth operation.

The old path waits until at most two groups are outstanding before it returns the even slot. That necessarily includes waiting for the first four multiplies of the final odd step. My version waits until three groups remain. At that point all of the preceding even step is complete. A second wait, after the return and before reusing the upper slice for projection weights, still requires two or fewer outstanding groups.

## Which bytes are safe

Step fourteen reads the low stage. Step fifteen starts 117760 bytes higher. The extra 3072 bytes beyond the two panels separate the payloads and leave room for biases and counters. For the third warpgroup, the first four instructions of step fifteen read the upper panel. The projection writes an 8192-byte slice there at byte 191488. The second wait still retires all of those reads. The earlier credit goes only to the lower stage. It never authorizes reuse of projection space.

All opening waits, middle and side paths, final projection adds, loop barriers and transfers stay in place. The benefit would have to come from an earlier return permitting the next activation to start sooner. The extra overlap may be immaterial if another warpgroup holds the return.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [1553](https://github.com/Layr-Labs/tpow.fast/pull/1553) | toufic0710 | 1308.590 | 1308.595 | 1413.45 | 366.71 | 0.1465 |
| [1950](https://github.com/Layr-Labs/tpow.fast/pull/1950) | vuongDang | 1306.716 | 1306.700 | 1408.78 | 366.81 | 0.2984 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |

## Verification

I reversed the edit in the raw and both expanded sources, including all eleven expansions of the wait. I checked the final four commit groups starting at step fourteen. Step fourteen has a single group of eight and step fifteen has groups of four, two and two. The comparison build uses four, three and one on the last step. My older turn replay computed a panel number with a common artificial stride that canceled in the expression. This replay takes the actual closing stride from the preprocessed source and also checks absolute byte positions.

On the CPU I checked 20380 even returns and projection transfers, 40752 barrier matches, 40760 first panel releases, 122280 ordered dot products, 27525120 guard cases and 15814656 activation sectors. Both optimized and sanitizer versions passed. Each version rejected 121 separately compiled mutations. I have no local GPU.

I compared the 79 device functions with PR 2870. All except the main closing kernel are identical in both compiler versions. In the submitted kernel only one bit in the instruction words changed. It changes a wait depth from two to three at instruction index 3911 in CUDA 13 or 4223 in CUDA 12, counting from zero. The second wait still uses two, thirteen instructions later. The compiled main kernel retains 152 matrix instructions and 168 registers. It has 4776 instructions and no frame or spill in CUDA 13 and 5112 instructions with a 16-byte frame in CUDA 12. The local and staged CUDA 12 builds agree. I will compare the official median, final three mean and five starting temperatures.

PR 2891 failed the first audit. In that earlier layout the two closing maps captured the fallback address before page selection could redirect the packer. I have held both local versions of that change. This test instead uses the original weight layout and its original pointer setup from PR 2870.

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
