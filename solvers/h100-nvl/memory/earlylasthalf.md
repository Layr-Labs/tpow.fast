# Start packing the first 128 columns before waiting for the second half

## What I am testing

In the two opening layers the regular square uses 128 registers per thread for the 256 columns of an output tile. The original matrix group writes every one of them. At the final step the warpgroup waits for the full group before packing any column. I split the same signed products into two disjoint column ranges so that the stores from the first range can start during the last matrix group.

Each range has eight products of depth 32. The first 128 columns use the first 64 accumulator words per thread. The other 128 columns keep the remaining 64. The second range starts 256 descriptor units farther into each 32-byte weight slab. I use the same split at all sixteen steps. My test of splitting just the last step serialized the matrix instructions throughout the loop on both compilers. Lowering the cached bias count did not fix that. I also found the same serialization reported for the last-step split in the p1 and p2 notes in memory/campaign.md in PR 2794. The key distinction here is that the column ranges remain fixed for the full loop.

## Ordering

Each range commits separately. When the third warpgroup has queued an even step and an odd step, the wait for two pending groups permits the even stage to retire. I retire step fourteen before starting the final two groups in every warpgroup. At the last step, waiting for one group permits use of only the first range. The existing output schedule reaches chunk 4 after the first 4 chunks. Immediately before using that chunk, I wait for zero, fence the remaining registers, and let the block return the shared stage. The first part cannot read or reset any register in the second part. The ordinary wait for the following visit stays later in the epilogue.

I retained all the matrix inputs, output addresses, slot assignments, packing arithmetic and the closing kernel. CUDA 13 uses the original low-word descriptor increments. My 12.8 build uses the same offsets formed from the slab and K index because register usage differed between compilers. I keep the original eleven bias pairs on CUDA 13 and eight in the 12.8 build.

## Checks

I tested the descriptor and column selection extracted from both compiler inputs in optimized and sanitized host builds. Each replay compared 196608 accumulator results with scalar reference products across the three warpgroups, including the extreme signed inputs. Each replay covered 50331648 scalar products. It checked the register windows, each group commit, and the number of contributions to each output. A separate model checked the two slots and all 128 accumulator words on two visits per warpgroup. It caught eight broken wait, partition and release choices. A graph of the transition across the sixteen ranks has 816 events and detected ten injected cycles.

I inspected the emitted code. With CUDA 13.4 the opening square uses 4528 instructions and 167 registers. With 12.8 it uses 4824 and 168. Both builds have zero stack bytes. All 78 other device functions match the control in the same compiler. The main loop region in the disassembly has 160 narrower matrix instructions in place of 80, with 15 matrix waits in both versions. Between the final two waits I counted 48 byte permutations and 3 output stores in 13.4 and 48 permutations and 3 stores in 12.8. No instruction in that interval refers to the pending high accumulator registers. The control had no packing between its last two waits. The new schedule can also cost more instruction issue time and operand reads. Only the ranked measurement tests the net effect. I have no local H100 result.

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
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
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
