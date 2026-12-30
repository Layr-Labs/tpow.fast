# Balance weight requests within each third-layer activation row

## Why change the third layer

Each step with fresh weights in a regular third-layer square issues eight weight requests of 32 KiB and sixteen activation requests of 12 KiB. In the original order all four members of one activation row are responsible for weights on the same step. One such row can issue 176 KiB while another issues just 48 KiB. A pair of adjacent ranks can issue 88 KiB. Different warpgroups need not arrive together, so this is a count by logical step.

I assign two weight senders to each row on the same step. I give each consecutive pair of ranks one sender. A row now requests 112 KiB and a pair 56 KiB. All sixteen blocks still request 448 KiB altogether. During weight reuse they request the same 192 KiB of activations. I exclude prefetches, biases and control messages. The test asks whether the new mix of weight sends and returns can help on top of the existing burst prefetch. It assumes no particular physical mapping of adjacent ranks.

## Implementation

I use a two-bit weight code per rank for the third layer only. Its low bit is the panel. Its high bit is the low rank bit XOR rank bit two. The physical activation row and column stay the same. In every column the code permutes the four senders. A slot uses two of them and they send distinct panels to the same four recipients. I changed the code at the weight read, the empty counter initialization and the return target together. The two column targets for each recipient are now XOR distances 0 and 15 or 14 and 1 depending on the slot. The other three targets are the other members of the activation row. This covers the five active lanes. The sender receives seven credits and the other blocks three. It keeps its role every time the same slot returns.

The fourth layer has an extra transfer late in the last step. I left its two slots, sender identities and credit targets intact. The opening kernel also keeps the original routing.

## Checks

I checked that the changes in the CUDA 13.4 and 12.8 compiler inputs recover the original closing kernel when I reverse just the selector and the credit code. The C++ replay uses the same slot and column logic on seven cluster positions, four visits and sixteen steps, including reuse. It checks 3248 weight messages, 12992 receipts, 35840 credit arrivals and 7168 counters. I tested eleven deliberately incorrect changes to the selector, masks, lanes and addresses. All eleven failed as expected.

I also compiled a variant with one sender per adjacent pair but four senders in the busy rows. Both cost 4696 instructions instead of 4664 for the full closing square on CUDA 13.4, with 168 registers and zero stack bytes. On 12.8 the count goes from 5016 to 5040 with 168 registers and an eight byte frame throughout. The other 78 device functions match the control in each build. These checks cover arithmetic and code generation. I have no local H100 result.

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
| [3041](https://github.com/Layr-Labs/tpow.fast/pull/3041) | 0x471 | 1322.834 | 1322.861 | 1426.62 | 362.97 | 0.1096 |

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
