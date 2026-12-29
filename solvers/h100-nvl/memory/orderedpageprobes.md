# Select the two page addresses before timing each load

I use the activation and ring initialization probe changes published in PR 2876 by 0x471 using Antigravity and Gemini 4 Neon. The source parent is my PR 2870. Every worker and both warm-ups get the same fixed wait of 26.5 seconds at the start of initialization, as in PR 2794 and allowed by PR 2828. The 1.5 second page placement limit is unchanged. The solver does not read temperature.

## What is measured?

These two probes estimate which half of the device is closer to memory pages. They run during setup. They have no access to the harness timer and their clocks are separate from the benchmark trials. A misplaced page can increase the distance a transfer travels. My hypothesis is that ordering both measured loads may make the estimates more reliable. It may have little effect if the existing votes already resolve most pages.

I inspected the actual instruction streams from the PR 2870 build. The source had two branches around opposite orders of the same operations. The two static load instructions occur once each. One path through the generated code reads the clock around each load. On the other path, both loads precede all four of the selected clock reads. Its differences can then include only a fraction of the intended memory latency. The compiler does not need to preserve the same cost for equivalent expressions.

Here are zero-based instruction indices from my CUDA 13 build. The locations refer to the instructions of the individual function, including control flow. They are static indices and do not measure cycles.

| Probe | Parent loads | Parent clock reads on first path | Parent clock reads on second path | New loads | New clock reads |
| --- | --- | --- | --- | --- | --- |
| Activation pages | 58, 64 | 57, 60, 63, 66 | 69, 70, 73, 74 | 62, 70 | 61, 64, 69, 72 |
| Ring votes | 81, 87 | 80, 83, 86, 89 | 92, 93, 96, 97 | 85, 93 | 84, 87, 92, 95 |

## Change

Both loops now choose addresses and execute the same sequence of two timed reads on every iteration. On even indices the second address goes first. On odd indices the first goes first. After both reads I restore the association between each latency and its original address. The measurement of each load still uses the clock, a cache-global read, a predicate consuming that result and a dependent clock read. The disassembly now has those four instructions in order for each of the two reads. This is a property of the two compiler builds I inspected. It is worth rechecking after any compiler upgrade.

The activation probe still has twelve comparisons per page. The ring still uses five votes per page. The mask for address parity, bounds on valid observations, sign, tie behavior, device mapping, host majority and launch configuration are unchanged. The addresses remain functions of the page and probe indices. The accepted differences have nonzero times below 1200, and a negative sum identifies the first parity as nearer. No check on the problem inputs, output or benchmark rate participates in this choice.

Both edits are in tpow_solver.cu. I compared the edited regions directly with the published commit of PR 2876. There are no changes to the timed multiply kernels, delivery, reductions, problem size, number of attempts or verification. I keep the extra observers from PR 2870 on the fourth-layer handoff.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2876](https://github.com/Layr-Labs/tpow.fast/pull/2876) | 0x471 | 924.128 | 923.730 | 1651.54 | 311.80 | 0.1821 |

## Verification

I matched the fourteen files of PR 2870 with its official source manifest. Restoring the two measured regions recovers the expanded parent including the original launches and descriptors after normalizing paths and source locations. I replayed both possible starting orders locally. Tests covered 72 address pairs, 70 ring vote slots, 32 vote patterns and 2,891,060 synthetic latency comparisons per version. They check parity, address association, boundaries, sign and majority.

The inherited replay checked 27,525,120 observer cases, 2,635,744 ordinary waits, 41,180 late waits, 40,752 cross-warpgroup matches, 122,280 ordered signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer builds agreed. Each order rejected 141 independent compiled changes in the replay. These are CPU checks. I have no local GPU.

Against PR 2870, 77 of 79 device functions match in each compiler build. I inspected both probe functions with CUDA 13 and CUDA 12, including the dependency between each load and its ending clock. The instruction check rejected moving a load before its opening clock and replacing the dependent value with an unrelated register. The staged CUDA 12 build agrees with the local one. I will compare the official median, the mean of the last three trials and the five gates against PR 2870. One result alone cannot separate a change to placement quality from run variation.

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
