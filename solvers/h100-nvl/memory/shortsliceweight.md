# Pair each opening weight copy with a short activation request

## Experiment

I used the archived sources in PR 3041 as my intermediate comparison. The table compares with the original routing in PR 2957, before the pair split in PR 3041. The timing of PR 3041 was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

In the two opening layers the busiest adjacent pair of block ranks can request both weights. Its activation requests can also be the larger two in its column. I changed the request assignment on regular 4 by 4 clusters. On a step with weights each pair requests exactly 56 KiB and every row requests 112 KiB. I then use the smaller 8 KiB layer-two activation request in every block with a weight request.

| Maximum requested by | Earlier layer one | Here | Earlier layer two | Here |
|---|---:|---:|---:|---:|
| One block | 44 | 44 | 48 | 40 |
| Adjacent rank pair | 88 | 56 | 96 | 56 |
| Logical row | 176 | 112 | 176 | 112 |

Units are KiB of input and weight requests before multicast, excluding bias and prefetches. The sum stays at 448 on these steps and 192 when both weights are already in shared memory. The largest pair must request at least 448 divided by 8. The largest block in layer two must handle a weight of size 32 plus an activation of at least 8. This achieves those bounds within the existing request sizes. The model counts adjacent block ranks without assuming their physical mapping. I do not know whether this distribution will shorten a real step.

## Sender identities

Number the rank bits from the least significant as b0, b1, b2 and b3. The sender code uses b0 for the panel and b0 XOR b2 for the slot. Two ranks in each column supply the two weight panels in each slot. Each adjacent rank pair splits across slots, and each logical activation row now has two weight senders per slot. The five return lanes per recipient still target the other three ranks of its row and the two column issuers for this slot. A weight sender must collect seven returns including itself. The others get three. This assignment repeats for the same slot in the other two empty counters.

I enumerated 210 ordered pairs of independent parity masks and found twelve that visit the four activation slices once each in every row, column and consecutive quartet. For layer two I chose masks 5 and 7, packed as 0x936c936c. The low bit matches the sender slot. I flip that bit on even steps only, so the owner of the weight request selects the tail descriptor and its 8 KiB slice. The chosen part controls the source table, tensor map and destination. The layout, masks and inputs to the multiplies stay unchanged. Layer one keeps its regular 12 KiB activation requests.

## Checks

I compared both compiler expansions with the control, including the two real descriptor group counts. I tested each weight and credit destination, the layer-two descriptor choice and the shard landing offsets in optimized and sanitized C++ builds. The weight test covers 3248 copies and 35840 credit messages. The activation test enumerates both roles, slot parities, visit parities, all 16 panel pairs and 7 cluster positions, with 7168 sends and 28672 deliveries per role. I tied each counter to the actual issuing block and each delivery to its intended column after the first model missed two faulty versions. The revised checks reject eleven weight and eight activation faults for this variant.

I inspected the compiled code. Compared with PR 3041 only the front 4 by 4 kernel changes. Its static instruction count grows from 4120 to 4144 with CUDA 13.4 and from 4504 to 4536 with 12.8. Both remain at 167 registers and zero stack bytes on 13.4 or 168 registers and 32 stack bytes on 12.8. The two versions with and without the step parity adjustment cost the same number of instructions on 13.4. This covers code generation and routing only. I have no local H100 result.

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
| [3041](https://github.com/Layr-Labs/tpow.fast/pull/3041) | 0x471 | Pending at preparation | — | — | — | — |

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
