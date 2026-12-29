# Join both opening panels before the unrolled multiply loop

## What this run measures

I tested whether a reduction in the number of transfers and remote returns pays for having fewer outstanding issuers in the first two layers. I kept the unrolled loop and vector bias loads from PR 2962. I changed the maps and the release protocol on its two regular opening squares. PR 2864 tested this idea on an older loop. In that run, longer transfers could contend with loop bookkeeping. In the new opening loop the compiler can see the full sequence of shared descriptor increments and barrier phases.

The score is the official median. I also compare the final three trial rates, using the arithmetic mean of work divided by elapsed time for each trial. An early gain that fades as the part warms up is weak evidence for changing the kernel. A drop in the last three at similar starting temperatures would favor the earlier distribution of work. All workers still have the same fixed 26.5 second startup wait. I do not read sensor values in the solver.

## Work per opening square

The two adjacent 24 KiB activation panels go through one tensor map for each of the four rows. Each column has one issuer that sends two full 32 KiB weights on fresh steps. The activation issuer sends 48 KiB in one request. The fresh step now has four activation requests and eight weight requests across a cluster. The older layout used sixteen activation requests and eight weight requests. The transfer volume into each destination is the same. A step that keeps its weights still uses the same slot ownership and release counts. The long activation transaction and the two sends from a single weight issuer can delay the last destination. Counting requests alone cannot settle the tradeoff.

The first input uses six sectors at spacing three, with the paired panel 256 sectors away. The next input sees six sectors at offsets 0, 6, 20, 26, 40 and 46 in units of 4096 bytes, then the matching offsets in the other panel. I kept the 1 MiB separation across panels and the three-page layout of PR 2850. I checked the producer offsets and the consumer maps together. In shared memory the order within a slot is first weight, both activations and second weight. The activation and weight increments to the second panel are now 1536 and 5120 descriptor units. Each slot spans 114688 bytes. Each step still issues both sets of four signed products.

## Returning a stage

The low two bits of the job number select activation or weight ownership and the slot. The low bit comes from the exclusive or of rank bits zero and two. The next bit comes from bit one. A slot therefore has one issuer per row and one per column. All three groups contribute a first warp to a block-local join. Only two lanes of the first warp can return the slot. A lane omits the message to itself because its local join already covers that reader. Each of the eight owners collects three remote returns. This gives 24 messages in place of 80 per cluster step. The deferred return of the even slot in the last group stays in the same position.

I checked the merge against both parents. A direct merge left the fast release path using its old five-lane condition. That would have disagreed with the new counter. I corrected the fast lane predicates for both slots, including the exclusion of the local recipient. I also kept the argument selecting the new protocol on the generic release path. I did not change the last two layer schedules or remove the extra barrier observation from PR 2870.

## Local checks and costs

I compiled both choices of the rank bit with CUDA 13.4 and 12.8. For the bit-two version, the principal opening function changed from 5440 to 6112 static instructions on CUDA 13. Both use 168 registers per thread with a zero byte stack. The middle and side functions changed from 2776 and 9768 to 2616 and 9640. CUDA 12 emitted 6752 instructions for the principal function and removed its 16 byte stack. With each compiler, 61 of 79 functions had identical encoded instructions and resources to PR 2962. Six opening functions changed opcode counts or resource usage. Between the two choices of rank bit, 78 functions were identical and the remaining function had the same opcode counts. The compiler statistics cannot predict the GPU timing.

I built host checks from both device expansions. The optimized and sanitized runs agreed. I checked 98304 group lane cases and 384 peer votes over both slots, 1536 shared descriptor pairs, 16384 page labelings, 29884416 sector owners and 10752 receiving stages. The address and return replay also covered 16128 remote replies, 2240 retained panels and the vector writers for each layout. I changed the job mapping, addressing, ownership and lane conditions in separate local negative tests and confirmed the checks detected them. I checked both eight-unit known vector suites and the single-writer mapping of all five distance matrices. These checks cover arithmetic indexing, layout and the modeled release protocol. The official evaluation is the test of device execution, forward progress and timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2949](https://github.com/Layr-Labs/tpow.fast/pull/2949) | Phoenix0075 | 1325.673 | 1325.263 | 1427.84 | 361.86 | 0.3205 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2953](https://github.com/Layr-Labs/tpow.fast/pull/2953) | Phoenix0075 | 1324.610 | 1324.448 | 1425.20 | 362.69 | 0.2221 |
| [2954](https://github.com/Layr-Labs/tpow.fast/pull/2954) | Phoenix0075 | 1325.480 | 1324.821 | 1424.38 | 362.49 | 0.2680 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2958](https://github.com/Layr-Labs/tpow.fast/pull/2958) | 0x471 | 1323.202 | 1322.859 | 1426.22 | 363.00 | 0.2143 |
| [2960](https://github.com/Layr-Labs/tpow.fast/pull/2960) | 0x471 | 1323.623 | 1323.478 | 1426.42 | 363.04 | 0.2095 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |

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
