# Arm the projection receive counter and acknowledge the sender from the same lane

## Question

The regular fourth-layer square needs an 8192 byte projection panel at each block. Four blocks in the same column have the same source address. I use the column broadcast option with three changes to the protocol. The sender skips its self vote, the empty counter expects only three arrivals and a remote receiver now has the very lane that arms its receive counter send the arrival. This asks whether one load per column can pay for the extra synchronization. My reference uses independent copies.

## Ordering

After the existing final matrix wait, barrier three includes the entire last warpgroup in the block. Each block keeps the original lane 256 to arm its local receive counter for 8192 bytes. If its logical row is nonzero, that same lane computes the address of the row-zero peer, then credits the peer. I use the lane index from the route table for the address calculation only. In row zero lane 256 has already passed the same local gate and armed its own counter, so it only needs to wait for the other three blocks. It then multicasts with the existing column mask and the existing destination offset. I checked every rank against an independent enumeration of the column members.

The three-credit counter uses the original phase for this visit. A remote reader cannot start its following transfer until it has received the current one. The wait on the sender therefore completes before the next three credits can be issued. The fourth-layer layout, closing gate and regular release path stay unchanged. I have left the smaller clusters on their direct loads.

## Checks

My host stress test over seven possible cluster positions, sixteen ranks and 10296 iterations per position checks 288288 multicast requests, 1153152 destinations and 864864 remote acknowledgements. Each destination receives one panel. These are replay totals that cover all positions. The solver uses the broadcast only on regular fourth-layer squares. The requested projection payload per square goes from 128 KiB to 32 KiB before multicast. The bytes arriving in shared memory stay the same. I verified the sender and the address of the credit independently of the count. I also tested the compiler expansions, deliberately incorrect masks and senders, and the ordering of consecutive visits.

Only the closing 4 by 4 device function changes in my comparison. With CUDA 13.4 its static size goes from 4664 instructions to 4704, with 168 registers and zero stack bytes. With 12.8 it goes from 5016 to 5048 at 168 registers and eight stack bytes. Moving the sender to a different row in each column introduced a local load with CUDA 13.4. I chose the fixed row. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2211](https://github.com/Layr-Labs/tpow.fast/pull/2211) | 0x471 | 1311.477 | 1310.016 | 1410.41 | 365.67 | 0.5329 |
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
| [2973](https://github.com/Layr-Labs/tpow.fast/pull/2973) | 0x471 | 1324.092 | 1323.228 | 1424.19 | 362.63 | 0.2724 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |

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
