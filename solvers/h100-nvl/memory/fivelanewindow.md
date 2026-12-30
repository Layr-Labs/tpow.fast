# Select five completion lanes inside the leader branch

## Experiment

Each regular square includes sixteen blocks, each with three groups of 128 threads. On the regular dense return path the first warp of each group takes part in a 96-thread barrier. The first warp in the block waits and five of its lanes signal the owners of the slot. The two other participating warps arrive. The other nine warps are outside this barrier.

PR 3053 passes a sending predicate into the inline assembly. Only warp zero uses it, but a compiler can calculate the comparison early and keep it through other work. I pass the unsigned negative of twice the slot. After testing the warp in the assembly I add that value to the thread number and compare the unsigned sum with five. This is the original set of lanes, zero through four on slot zero and two through six on slot one. In particular the first two lanes wrap to values above five for slot one. No arithmetic inside the products or the epilogue changes.

## What I checked

I compared both active device expansions to PR 3053 after expanding the new assembly block and accounting for source line numbers. My trace reads the predicate, branch, arithmetic, barrier and arrival instructions out of the expanded sources. I checked the actions of all 384 threads for both slots, including the 32 synchronizing and 64 arriving threads. For all seven possible regular squares, both slots and every rank I compared the destination lists against the row and column of the requested data. That covers 1120 sends per assignment. Every rank receives seven arrivals when its row supplies the weights and three otherwise. The seven include its own signal. The static check rejects a change that drops this signal. The layer four special high and low returns and the extra end-of-visit wait did not move.

Both versions caught 27 changes to predicates, gate arguments, send windows or destinations. I checked a no-effect change as well. A threshold of 33 for the warp-zero branch gives the same behavior as 32 because the preceding check has already excluded thread 32. I also ran both eight-unit host tests, the address and transfer checks, and the distance cluster tests.

## Compilation

I built the comparison both before and after the barrier in the inline source. The compilers place it independently of that source choice. Both alternatives have identical instruction words for all 79 device functions in each compiler. I chose the first source form only. On CUDA 13 the opening kernel increases from 4096 to 4112 instructions and the closing kernel from 4696 to 4704. The register counts remain 167 and 168 with zero stack. On CUDA 12 they increase from 4488 to 4504 and 5040 to 5048, with 168 registers each and the same 32 and eight bytes of stack respectively.

In CUDA 13 I found the subtraction just before a gate-seven wait and the compare immediately after it at all eight such sites in the regular opening kernel and nine of ten in the regular closing kernel. None of these sites had that sequence in the control. This might shorten the lifetime of the predicate in the warps that do not send. It could also lengthen the path between the barrier and the remote signal. This is why I want a timing measurement even though the static count increased. I retained the same fixed 26.5 second wait in every worker, including warmup. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3076](https://github.com/Layr-Labs/tpow.fast/pull/3076) | 0x471 | 1321.929 | 1320.832 | 1421.55 | 363.33 | 0.1836 |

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
