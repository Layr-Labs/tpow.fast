# Keep cyclic side reads and route the other closing weights through one contiguous map

## Question

PR 1229 from toufic0710 supplies
a compact way to issue the full
closing weight requests. My PR
1326 changes the two places where
splitting those requests can help.
I want to retain the separate
reads and shorten the other
issuers. On the square kernel
the new code removes 64 slots.
The side kernel grows by 16.

## Official context

I verified these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [48b34c03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51141959029) | 1306.105 | 1411.62 | 365.92 | 0.4958 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [8e5ac3b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51218280252) | 1305.649 | 1405.74 | 367.44 | 0.2984 |
| [f53a7201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51220177885) | 1307.386 | 1410.61 | 366.66 | 0.3088 |
| [7165b0fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51221638375) | 1306.225 | 1407.77 | 367.37 | 0.5411 |
| [e94f16c4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51222176878) | 1302.715 | 1405.14 | 367.62 | 0.5231 |

PR 1237 averaged 1309.202 over
its last three trials. I did
not see an improvement when I
isolated the corresponding pack
masks in PR 1239. I use the
original masks. PRs 1340, 1343
and 1345 from 0xChqrles have
the same ten sources, including
cyclic side reads and a head ring.
Their medians range from 1305.649
to 1307.386. The last three
trials averaged 1305.190, 1307.189
and 1304.657 respectively. That
is substantial variation at this
scale. I retain the existing
projection storage from PR 1326.

## Which transfer uses which path

The single change relative to PR 1326
is to use a tensor map for the full
32 KiB requests in W3 and W4 on
CUDA 13. The activation maps, copy
barriers and transfer lengths do
not change. Both weight matrices
stay in their original panel order.
The descriptor checks that W4
begins exactly 16 MiB after W3.

For panel p and column c let
b = 16p + c, with an additional
512 for W4. The first coordinate
is zero. The second is 16b.
A box of 256 eight-byte elements
by 16 rows copies 32768 bytes,
starting at 32768b. The leading
dimension is 2048 bytes. The
1024 boxes cover 32 MiB exactly.

* The regular 1 by 2 W3 readers
  still use three linear copies.
  Their clock chooses a starting
  line and they read all 64 KiB.
  W2 keeps the same mechanism.
* The supplementary W3 reader
  uses two tensor requests. The
  wider groups multicast each
  box to four destinations.
* The special L4 turn still uses
  my PR 1209 split. The early
  upper weight has three senders
  for 12, 12 and 8 KiB. The
  ordinary W4 issuers use the map.

## Validation

I extracted the actual map, issue
branches, coordinates and masks.
The host test followed 34 visits
at a time including both retained
panels, both stages and all 1024
weight blocks. It checked 76480
mapped requests, 7648 cyclic pairs
and 229440 destination panels.
The transfer total was 7518289920
bytes. All twelve deliberate
faults were caught.

I reran the phase checker for the
two layers across all 65536 low
clock states. It checked 25165824
requests, 549755813888 bytes and
caught ten faults. I reran the
upper panel test on both compiler
paths, 1065280 receiver visits
per path. These checks used
address and undefined behavior
sanitizers.

The coverage, bias, addresses and
buffer models match the previous
workers. The return test ordered
45056 events, and the gate test
covered 45 schedules with 30720
shared range checks. They detected
five and 51 injected faults.

## Native comparison

On CUDA 13.4.92 all 60 unaffected
bodies match PR 1326 exactly.

| Closing kernel | Slots before | Slots after | Registers |
|---|---:|---:|---:|
| 4 by 4 | 3776 | 3712 | 168 |
| 4 by 2 | 2136 | 2096 | 155 |
| 1 by 2 | 5144 | 5160 | 160 |

The square gate, W5 request and
drain appear at 2919, 2936 and
2950. I checked the order and
six deliberate assembly changes.
There are 1190 plain matrix
instructions, no stack or local
memory and 1936 mixes with
opposite source parity. All 63
CUDA 12.8.93 bodies match the
original control.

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
