# Split the front weight transfers across adjacent block pairs

## Hypothesis

There are sixteen ranks in a front square. All four ranks in a logical column consume the same weights. Two of them issue one 32 KiB multicast each on a step that needs weights. The original slot selection alternates between two groups, but consecutive even and odd ranks belong to the same group. One pair can issue both weight requests while its other pair issues none.

I split each adjacent pair between the two slots. This is a hypothesis about the instantaneous mix of requests. It does not depend on consecutive ranks mapping to a particular physical part of the GPU. The controller still issues 448 KiB of input and weight data across the sixteen ranks on a full step. The peak over the eight adjacent pairs drops from 88 to 56 KiB in layer one and from 96 to 64 KiB in layer two. Bias traffic and prefetches are outside these sums.

## Routing

I keep the low bit of the logical row. The second bit becomes the XOR of the two row bits. This changes the weight assignment from row order 0,1,2,3 to 0,3,2,1. The two column peers for the same and opposite slot are now at XOR distances 0 and 15, or 14 and 1. The activation coordinates, packet sizes, and row and column masks are unchanged.

The new number selects the sender and its 32 KiB panel. The packet lands at the destination for that same panel. The five active lanes still serve the same three row peers and the two column issuers for this slot. A block responsible for a weight panel gets seven receipts, including itself, and the other blocks get three. A given slot always uses the same assignment, including when a tile reuses its two previous weight panels. Only the opening 4 by 4 path selects this mapping.

## Checks

I checked the compiler inputs against the original and tested the extracted assignment, real masks and return function in host C++. Across the seven clusters, four visits and sixteen steps the host test checked 2752512 lane decisions, 3248 weight sends, 12992 receives, 35840 credit messages, 3584 pair assignments and 7168 counters. I verified the actual column for each recipient, both panels at their original offsets and the exact return count at the selected sender. The first model only checked total coverage and counts separately. I strengthened it to catch wrong columns and a swap of the two sender sets. It now catches all eleven deliberately broken routes and checks.

I compiled both alternatives and the local control with CUDA 13.4 and 12.8. In each build 78 of 79 device functions match the control exactly. Only the front 4 by 4 kernel changes. With 13.4 its static instruction count rises from 4096 to 4120, still at 167 registers and zero stack bytes. With 12.8 it goes from 4488 to 4504, with 168 registers and a 32 byte frame in both. I chose the variant that leaves the low row bit alone. I have no local H100 timing. The extra code may outweigh any benefit from splitting the senders.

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
