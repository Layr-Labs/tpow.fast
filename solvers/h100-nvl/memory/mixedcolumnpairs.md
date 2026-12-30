# Pair one weight issuer with the opposite activation width

## Experiment

In the routed four by four squares of PR 3053 every logical column has four blocks. The two rows that issue weight panels alternate on successive slots. In the original ordering the adjacent rank pairs (0,1), (2,3) and so on have either two weight senders or none. I assigned odd ranks the work of the rank obtained by XOR with 2 and left even ranks unchanged. Adjacent ranks now use different columns with opposite parity. One block has a low row number and the other a high one.

Both slots now have one 32 KiB weight issuer per adjacent pair in full issue steps. In layer one each block also requests 12 KiB of activations. In layer two even columns request 16 KiB and odd columns request 8 KiB. All eight pairs therefore request exactly 56 KiB in both opening layers. The previous maxima were 88 KiB and 96 KiB. Both layers still request 448 KiB across the sixteen blocks before multicast. These are counts of the requested data. I do not have evidence that adjacent ranks correspond to particular SM pairs. I want to test whether spreading these requests in rank order makes the square faster.

## Preserving delivery

This rank map is a permutation and is its own inverse. It commutes with bitwise XOR. I transformed the logical row table, peer offsets, lane masks for split reads, row selectors and the projection arrival checks. I changed the column table. I rebuilt both multicast masks from the new physical coordinates. The activation masks were unchanged and the weight masks changed. All the changes are in compile-time constants and tables. I kept the original waits including the extra phase observation on twelve fourth-layer ranks, all matrix operations, every partial transfer, and the same fixed 26.5 second wait in every worker.

I read the coordinates, multicast masks, return words and lane choices from both compiler expansions. I checked each block against its original logical owner, all 384 lane selections and all 256 subsets of the eight return lanes at each rank. I checked both slot parities, the selectors of the split fourth-layer requests, and the return to row zero for the projection. The comparison caught all 256 deliberate table changes. I also tested an assignment using XOR with 14. That version keeps adjacent ranks in the same column and has a maximum of 64 KiB in layer two. Both passed the two eight-unit host tests, cluster checks, placement and activation simulations.

In both CUDA builds all 79 device functions retain their instruction counts, opcode counts and resource summaries. Only the two regular four by four kernels change instruction words. I checked all 42 changes in the opening kernel and all 48 in the closing kernel in each compiler. Every changed instruction differs only in its immediate value. The CUDA 13 kernels keep 167 and 168 registers respectively and zero stack. I also extracted the 96 bytes of multicast and split lane tables from the device images, compared the values with the source, and verified that all other bytes of constant section three matched.

The logical work per step and per group is unchanged. The new permutation can still lose time if the original routes use the hardware more efficiently. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [628](https://github.com/Layr-Labs/tpow.fast/pull/628) | AbdelStark | 1291.269 | 1291.123 | 1400.07 | 370.34 | 0.2408 |
| [852](https://github.com/Layr-Labs/tpow.fast/pull/852) | 0x471 | 1299.660 | 1299.013 | 1409.59 | 368.27 | 0.4330 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |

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
