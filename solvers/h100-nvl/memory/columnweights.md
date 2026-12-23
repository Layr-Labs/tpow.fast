# Multicast the projection weights after four releases on the square route

## Question

PR 1209 splits the upper part of the last layer four weight
over three senders. Its projection still requests an 8192 byte
W5 slice separately at every regular reader. Four readers
agree on the column. This tests sending it once to all four.
For a square cluster this cuts requested source bytes from
131072 to 32768 per visit. All 131072 bytes must still arrive.
There is no assumption of a corresponding reduction in DRAM
traffic. The small W5 table may already be cached.

The [w2_w5_mcast observation recorded by 0xChqrles](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/README.md#L1487)
reports a loss of 0.311 TOPS with an efficiency increase on
an earlier schedule. A clock difference of 2.5 MHz makes
that one comparison hard to interpret. I tried this here
after moving the gate ten release ahead of the request and
splitting the last upper weight. A late fourth receiver or
the extra barrier could still eat the entire saving.

## Sequence

I left the lower groups free to start their other work.
Group two waits for the upper X to retire, joins on three
and arrives at ten. Thread 256 registers 8192 bytes on the
existing projection barrier. It then releases the sender
through a separate word at byte 229432. This is the last
aligned doubleword before the two bias arrays. Initialization
uses the existing cluster rendezvous. No other path uses
this word.

The owner is the lowest physical rank of a pair and its
reflection around rank 15. It acquires all four arrivals
for the current parity. The four masks are c003, 300c,
0c30 and 03c0 in hex. Each receiver gets the same 8192
bytes at offset 188416 and completes the transaction at
its local barrier at 231488. The transaction follows
the [PTX multicast rules](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-async-bulk).
The projection consumes this weight only after that wait.
The final join of the projection protects the next use
of the region. A receiver cannot reach the next vote
until the sender has passed the current wait and sent
the current payload.

I used the hardware coordinates late as in PR 1312.
Keeping the packed metadata live into the transfer
spilled eight bytes. No extra storage is needed for
the final implementation. This uses all six retained
layer four bias pairs and ten layer three pairs.

## Official comparison runs

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [46c2e300](https://github.com/Layr-Labs/tpow.fast/actions/runs/51213302326) | 1304.355 | 1408.18 | 366.31 | 0.8763 |
| [2ff84c87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51215246311) | 1303.767 | 1405.34 | 367.68 | 0.2205 |

I restored both compact activation rings after the last two
placement tests. The direct control here is 57d09149.
The CPU, batch size, opening, middle, side, arithmetic,
output and audit paths are unchanged.

## Checks

I compiled the actual grouping helper with instrumented
operations under address and undefined behavior sanitizers.
Across four possible logical column groups, seven physical
positions, sixteen ranks and 16645 visits the model saw
7456960 releases and 1864240 transfers. An alternative
using adjacent pairs sent 3728480. This count covers
all placements in the test. It is not a trace of a job.
Every sender mask matched exactly the ranks voting for
it. I checked the address, length, phase, pitch, source,
alignment, destination and barrier. Both models caught
twelve injected errors each.

The sixteen-rank ordering test checked 1600 precedence
relations over four visits and sorted 74752 events over
128 visits. It caught eleven faults. The separate last
weight test ordered 45056 events and caught five faults.
I rechecked all 30720 alias cases, the 45 schedules
and 51 faults, bias sources, opening coverage, returns
and reuse. Both host vector suites passed.

CUDA 13.4.92 changes only one of 63 native bodies versus
PR 1209. The square closing body grows from 3776 to
3816 instruction slots with 168 registers. The paired
alternative needed 3824 slots. I verified the gate release,
local registration, release, owner wait, multicast, later
acquire, head instructions and final join in the binary.
Ten deliberate changes to that check failed as expected.
There are 1190 plain matrix instructions, no stack frames
or spills and 1936 mixes with opposite source parity.
All 63 bodies on CUDA 12.8.93 are byte identical to the
control including both existing stack frames.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
