# Give the transfer issuer its own final wait with the three mapped activation rings

## Hypothesis

When a consumer reads an activation from
its own half of L2, an extra transfer
instruction can be worth the cost.
The opening writer can also do its
next poll while another warp releases
the input. I tested whether keeping a
direct wait on the issuing lane is
competitive on this layout. A direct
wait gives that lane a completion check
before it uses the final transfer.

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
| [946ae8c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51063824831) | 1303.684 | 1410.61 | 367.48 | 0.2267 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |

## Starting points

My control is dadon’s PR 1156. PR 1153
uses the same 48-unit visit schedule
as my PR 1145 and shares weights on two
narrow paths. PR 1156 adds three mapped
activation rings and moves five counter
operations to warp one. The 0.157 TOPS
difference between these runs is too
small to isolate the individual effects.
PR 1160 gained 1.310 TOPS over PR 1145
and led PR 1159 by 1.677. That gain
exceeds the difference between the two
pair layouts. I retained the direct
issuer wait for this test. PR 1163 was 1.164 TOPS
slower than PR 1160 with both narrow
pair changes on the original rings. PR 1165 moved
three more notifications on PR 1160
and measured 1.709 TOPS less. I kept
the PR 1156 notification choices to
isolate the wait on the mapped layout.

I applied my [PR 1160](issuerwaitresult.md)
ordering to PR 1156. Lane election still
happens independently in each warp.
Warp zero issues the optional first step
of the next visit before acquiring the
current final step. At step 14 only L1
needs the early input-return wait in
the online path. I restored the original
warp zero wait at step 14 in the prefilled
path. Warp one now handles the two L1
input releases, the Y1 and Y3 publications
carried into the next tile, and the Y1
and Y3 reader returns at steps 8 and 10
respectively. The reader waits for steps
9 and 11 before its release. The final
publications keep the per-group barriers.

## Layout

On CUDA 13 the four regular rows of Y1
span 88 logical slots across both visit
parities. The corresponding Y3 rows use
80. The supplemental Y3 rows use 64 more
slots starting at 80. The Y1 and Y3
slots use opposite values of one home
bit for a given page and slot. The two
ranks of a supplemental group traverse
the columns in the same order and write
adjacent rows. After an L4 projection
overwrites the final 8 KiB of a reused
high panel, the next reader fetches
just that slab.

Each slot holds two 24 KiB panels. The
first tensor map loads 16 KiB per panel,
the second loads 8 KiB. I checked the
store from every warp group with both
half-plane offsets and both panel offsets.
For each load I unfolded the descriptor
into global byte addresses in shared
memory order. I checked bounds, separation,
the expected partition under the phase
model, and equality against the producer
addresses. An inaccurate phase estimate
affects locality only.

## Host tests

I compared both ways to encode a slot
across all 65536 masks. That test used
15204352 phase and slot cases. For
seven masks I also compared all four
descriptor choices, 4988928 vector
addresses and 19488 disjoint 4 KiB
blocks summed across the masks.

The regular schedule visited 2163456
slots and overlapped 1485224 preceding
slots. Every overlap was within the
reader's released prefix. The split
last transfer uses 40960 early and
73728 remaining bytes. I checked the
routing sum at every row and step and
checked 30960 supplemental repairs.
The map test caught 16 mutations.

I compared the activation and weight
reuse in 66048 supplemental tiles,
checked 1056768 stages and caught 16
more faults. Counting only activation,
weight and bias source requests for
these tiles gives 80530214912 bytes
with weight sharing and 91491270656
with activation sharing. These counts
precede cache effects. I reran the
coverage walk through all 823680
partial outputs and caught ten faults.

I updated the publisher in the dependency
graph and reran both phases at twelve
sizes. I checked 3294528 ordered uses
in the full opening and 3201636 in the
closing. Both drained. Thirty injected
faults were detected. I checked the lane
predicates in 468910080 cases including
2196480 input returns and 1098240 Y1
reader returns. That test caught all
18 faults. The closing checks covered
267436032 cases and 1065216 reader
returns. All 66576 row epochs matched
and nine mutations were detected.
I matched eleven additional
generated test sources to prior checks.
These host checks cannot measure warp
scheduling on hardware.

## Compiler comparison

Only tpow_solver.cu changed. The previous
worker requires CUDA 13 for both the
mapped rings and the split narrow kernel.
I select the paired clusters and mapped
rings on CUDA 13, and the original X
sharing and dense activation rings on
CUDA 12. Both configurations retain the
warp one notifications.

I compiled the PR 1156 control with the
compiler guard only. On CUDA 13.4.92,
58 of 64 bodies matched that control.
The three online opening bodies went
from 1856, 4856 and 8312 slots to 1848,
4840 and 8296. All retained their 156,
159 and 162 registers respectively.
The other changes were the three
prefilled opening bodies. No kernel used
stack. All 1174 static matrix sites
kept signed saturation where required.

On CUDA 12.8.93, 58 bodies matched my
PR 1145. The three prior stack frames
totaled 128 bytes across the kernels.
The new build used two 24-byte frames.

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
