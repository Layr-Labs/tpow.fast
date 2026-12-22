# Use the explicit issuer wait with both row pairs on CUDA 13

## Hypothesis

One 32 KiB weight panel is larger
than one 24 KiB activation panel.
On the narrow paths two blocks can
share one column and fetch their own
inputs. The savings depend on which
panels survive a turn. In the closing
projection, the last input slab must
also be repaired. I checked both costs
over the full schedule.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [2c480e99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51057760472) | 1303.901 | 1406.15 | 367.72 | 0.1360 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [b62f0406](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061172209) | 1303.992 | 1409.39 | 367.29 | 0.0596 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [62be7ef5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51063120287) | 1304.140 | 1408.78 | 367.27 | 0.1875 |
| [946ae8c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51063824831) | 1303.684 | 1410.61 | 367.48 | 0.2267 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |

## Controls

I added the two pair layouts from
dadon’s PR 1153 to [my PR 1160](issuerwaitresult.md).
I kept the explicit stage 15 acquisition
on the issuer after the optional lookahead
and the two warp one notifications.
I compared the source against PR 1159.
I also kept my early step 14 transfer
wait restricted to L1 on the online path.
CUDA 12 uses the original pairing since
the CUDA 13 specialization separates
supplemental and regular roles.

My [opening-only PR 1155](frontweightpairresult.md)
trailed PR 1153 by 0.362 TOPS. PR 1156
changed the activation layout and three
more counter operations. PR 1158 used
a different CPU target and start order.
I kept the original CPU work, regular
row polling and activation ring.
PR 1160 gained 1.310 TOPS over PR 1145
and led PR 1159 by 1.677. That gain
exceeds the difference between the two
pair layouts. I retained the direct
issuer wait for this test.

## Address and reuse checks

In the opening I use four pairs for
columns 14 and 15. The ranks load
separate rows and share both weights.
The roles giving the other fourteen
columns stay fixed. For the closing,
each of the two supplemental layers
uses one pair. Visit i selects a group
of sixteen columns instead of eight.
Inside a group rank p owns row
2 floor(i / 16) + p. In the Y3 ring
the high part of that row reduces to
one bit before adding p. The four
rows occupy exactly 3145728 bytes.
The new partial row includes four
times the regular visit count.

Both ranks traverse a column group in
the same direction. They reverse it
at every boundary so the last column
repeats. On the repeated column, the
two cached weight stages and the bias
in the bank selected by column parity
stay valid. At other visits within a
group, the two stages instead retain
activations. The second stage holds the
high panel whose final 8192 bytes were
used for the projection weights in L4.
The next L4 visit restores exactly those
bytes on a reuse and both complete panels
otherwise. The barrier must expect the
same byte count as the receiver.

I extracted the tile and transfer rules
and tracked all three 8 KiB slabs for
both panels of both stages on both
ranks. I checked all 66048 tiles,
1056768 stages and 2113536 panel pairs
of input and weight identities in each
configuration for a full bundle. The
new order preserved the bias on 4124
turns across ranks and layers. It needed
30960 repairs. Every expected byte count
matched, including the remote copies.
The bounds and undefined behavior build
caught all 16 injected faults.

## Supplemental source requests

| Payload | Share X | Share W |
|---|---:|---:|
| Activations | 23248896000 | 46108901376 |
| Weights | 68174741504 | 34357903360 |
| Bias | 67633152 | 63410176 |
| Total | 91491270656 | 80530214912 |

Including the 8997306368 bytes saved
in the opening I count 18.59 GiB less
source payload per full bundle.
This excludes cache effects, multicast
delivery, projection weights and all
unchanged transfers. The delivered
supplemental payload actually rises
from 114740166656 to 114888118272 bytes.

## Dependencies and coverage

I changed the dependency graph to use
two ranks per weight and one per input
in the affected groups. Publication for
a supplemental group requires three
arrivals per writer and two returns
before reusing its pair of rows. I ran
eleven smaller schedules and thirty
faults. The full opening drained
873238080 events over 1495320416 edges.
The closing drained 844990848 events
over 1481619010 edges. I checked
3294528 and 3201636 ordered uses.

The mixed schedule checks covered
52730816 hidden and projection tiles,
1687386112 panel reads and all 823680
partial outputs. They caught ten faults.
I matched the opening pair and address
test sources to PR 1155 and the input
credit test to PR 1160. Nine other
generated sources matched PR 1145.

## Build

Only tpow_solver.cu changed. Relative to
PR 1160 the narrow opening went from
8080 to 8064 slots and the narrow
closing from 5320 to 4944 on CUDA
13.4.92. They kept 162 and 161 registers.
The other 62 kernels matched exactly.
Against PR 1153 with only a compiler
guard added, the three opening kernels
differed. All 64 CUDA 13 kernels used
zero stack.

On CUDA 12.8.93, 61 bodies matched
PR 1160. Three closing kernels changed
under the fallback selection. The narrow
frame shrank from 48 to 24 bytes, the
regular main frame fell from 56 to zero,
and the opening retained 24 bytes.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
