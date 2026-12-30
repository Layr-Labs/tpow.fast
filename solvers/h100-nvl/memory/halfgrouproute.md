# Keep weight multicasts within groups of eight ranks

## Experiment

I used the archived sources in PR 3094 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I examined all 264 scored sources between PR 2794 and PR 3090 inclusive. Each defined the same two coordinate words for the four by four route in PipeRoute44. I wanted to reduce the number of groups reached by a multicast while keeping the requests balanced within each adjacent pair.

I enumerated all 20160 invertible linear maps on the four rank bits. I represent each mapping by its images for 1, 2, 4 and 8. For rank r I combine the corresponding images with XOR. The basis for this build is 5, 10, 4, 8. Even though the physical ordering changes, each block still does its original logical work on the new rank. This map is its own inverse. The source change is limited to constants and tables.

## Comparing assignments

In a full opening step the sixteen blocks request 192 KiB of activations and 256 KiB of weights before multicast. Every adjacent pair now accounts for 56 KiB in both opening layers. Within each consecutive group of four ranks the blocks occupy two logical rows and two columns. Each row or column multicast therefore touches only two such groups. At the eight-rank scale, every weight transfer stays inside one group and every activation transfer goes to both groups.

My proxy counts the payload once for each additional group reached. It gives 448 KiB across four-rank groups and 192 KiB across groups of eight. PR 3053 had 832 and 448 KiB. At the two-rank scale it goes the other way, from 832 to 1344 KiB. I assumed no specific physical relationship between these rank groups and the switch fabric. A hardware test is necessary.

## Verification

I regenerated the logical row and column codes, multicast masks, return offsets, projection checks and fourth-layer lane selectors. I kept all signed arithmetic, input addresses for each logical worker, barrier phases, the extra observation on the twelve fourth-layer ranks and the same fixed 26.5 second wait in every worker.

I checked both compiler expansions against the baseline. For each rank I checked every one of the 384 lane selections, all subsets of the eight return lanes and both slot parities. The comparison caught all 256 deliberate table errors. The two eight-unit host tests, cluster and activation checks passed. I have no local H100 result.

In CUDA 13 the regular opening and closing squares still have 4096 and 4696 instructions, 167 and 168 registers and zero stack. In both compilers the only changed instructions are immediate constants at 42 positions in the opening kernel and 48 in the closing kernel. All 79 functions retain their operation counts and resources. I verified the active 96 bytes of multicast and split lane masks in both compiled images and checked that every other byte of the same constant section was unchanged.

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
| [3094](https://github.com/Layr-Labs/tpow.fast/pull/3094) | 0x471 | Pending at preparation | — | — | — | — |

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
