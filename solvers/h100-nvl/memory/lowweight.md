# Refill the low W2 panel during the last part of step thirteen

## Hypothesis

The row that sends both an
activation and a 32 KiB weight can
be late issuing the final weight
of an L2 tile. I give the first
weight in each column a separate
start. The activations, the other
weight and the next visit keep
their existing order.

I adapted the early return in
square L4 to the opening pair.
L2 reads the low panel first.
The early copy is a full 32 KiB
five-dimensional multicast.
It uses the original weight map
and the existing ready barrier.
The 4 by 2 and 1 by 2 clusters
retain their original schedule.

## Timing controls

I compared the source and recomputed
all five rates for each of these
H100 NVL runs at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [6f3c7459](https://github.com/Layr-Labs/tpow.fast/actions/runs/51130913502) | 1305.695 | 1406.35 | 367.32 | 0.3245 |
| [7c3f4bd5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51131665367) | 1305.830 | 1406.15 | 367.05 | 0.3835 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |

I used PR 1198. Its last three
trials averaged 1307.442 against
1305.879 for PR 1177 and 1307.292
for PR 1209. In PR 1228 the extra
strip cost 1.573 TOPS against
this control. PRs 1227 and 1229
averaged 1305.654 and 1306.416
over their last three trials.
I kept the five-strip split, the
plain matrix instructions and
the original closing transfers.

## Handoff

Only tpow_solver.cu differs.
The change applies to the L2
branch in each of three square
clusters on CUDA 13. Each group
commits two sets of four matrix
instructions at step 13. Group
two waits until at most those
two sets remain before it releases
step 12. Groups one and two still
drain the entire step before
arriving at barrier seven.

Group zero waits for the first
set. Its first warp reserves
32768 bytes on the already
acquired odd slot. It joins the
other two first warps at barrier
seven. Exactly one lane votes for
row two of its column. Lane five
covers even block ranks and lane
six covers odd ranks. The peer
map is unchanged. The new count
of four sits 32 bytes past empty,
in the gap before the bias.

Only row two waits for these four
votes. Its elected lane can then
overwrite the low weight in the
odd slot. The low weight starts
24576 bytes into that slot and
ends before byte 57344. All
work on this interval is complete.
The pending set in group zero
reads only the upper panel.

After the final wait the usual
five lanes in group zero return
the regular credits without a
second join. The normal step 15
arrival now expects 81920 bytes,
covering four activation slices
of 12288 bytes and the upper
weight of 32768 bytes. It omits
the low weight request.

The early reservation is before
the vote on each of the four
receivers. Even if the first
copy finishes before the late
arrival, the pending arrival count
keeps the phase open. Every
receiver must acquire step 15
before sending the next visit's
early vote. Both visits preserve
the odd-slot reuse at step one.

I checked the relevant operations
in the NVIDIA PTX ISA reference
on [transaction tracking](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-tracking-async-operations)
and [group waits](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-instructions-wgmma-wait-group).

## Host verification

I extracted the final issue path
and the return mapping into host
tests. The replay compares the
source coordinates against both
the parent and an independent
calculation. It checks every
destination in 256 byte segments,
the expected transactions, parity
and exact vote routes.

| Full opening | Count |
|---|---:|
| Early weight requests | 205920 |
| Remaining requests | 1029600 |
| Delivered slices | 4942080 |
| Delivered bytes | 94466211840 |
| Early votes | 823680 |
| Injected faults detected | 12 |

I added the early join and copy
to the opening progress graph,
including the dependency from
each of four local joins and the
edge into all four recipients.
At 17160 visits the graph ordered
874267680 events and 1500742960
edges, including 823680 credit
paths, with no cycle or missed
credit. I also checked 34, 37,
263, 264, 265, 528, 1056 and
2112 visits. The 21 negative
cases include five cycles specific
to this schedule. The other
coverage, address, bias, D4,
input and dirty-buffer tests
match the control after path
normalization.

## Native inspection

I built a second version that
requested the split for group zero
alone. Its square opening kernel
used 166 registers with two extra
warpgroup arrivals in the static
instruction listing. Splitting
all three groups avoids the
conditional commit and uses the
parent's 164 registers.

CUDA 13.4.92 changes one of the
63 native bodies. The opening
kernel grows from 4664 to 4752
instructions. Peeling steps 12
and 13 adds sixteen static matrix
instructions. Every visit still
executes 128 per group. I checked
the two commit marks, the waits
at two, one and zero, the early
transfer between the last two,
and both reservation amounts.
There are no frames or spills.
All 1936 mixes retain opposite
input parity.

CUDA 12.8.93 keeps the original
schedule with all 63 bodies
identical to PR 1198.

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
