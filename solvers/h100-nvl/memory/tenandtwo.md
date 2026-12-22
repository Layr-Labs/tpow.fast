# Restore mapped closing weights with ten retained L3 pairs and two retained L4 pairs

## Hypothesis

The promoted PR 1177 keeps ten early
bias pairs in L3 and six in L4. It
changed the closing weights to linear
copies to keep the main kernel within
its register budget. My PR 1181 kept
the mapped weights, retained eight
pairs in L3 and reloaded all of L4.
It measured 1307.651 TOPS.

I tried retaining more pairs with the
same mapping. The question is whether
the first two early L4 pairs and all
ten in L3 can stay live while preserving
the placement of both closing weight
matrices. Keeping all pairs is too
costly in this kernel.

## Evidence

I checked the source manifests and
recomputed rates from the five measured
trial durations on the H100 NVL at the
400 W setting. These runs used CUDA 13.4
with driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |
| [af33b618](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078029297) | 1305.989 | 1410.61 | 366.91 | 0.1883 |
| [7dc416f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078789108) | 1303.772 | 1408.38 | 367.25 | 0.3611 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [39a656d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081101153) | 1301.122 | 1400.68 | 367.86 | 0.5465 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |

PR 1181 took 6.801 ms less than PR
1177 and 12.150 ms less than PR 1160.
The 1.283 and 2.290 TOPS differences
are both smaller than the 6.935 TOPS
range across the five PR
1181 trials. I used its placement as
a candidate worth carrying forward.

Rian-T's PR 1182 raised the opening
counts to twelve and raised three
other counts in the smaller closing
kernels. It also imported the handoff
of PR 1175 and the CPU changes of PR
1179. Its 1400.68 MHz was well below
the two controls. The five timed rates
ranged from 1300.113 to 1307.224 TOPS.
I kept the opening counts and single
issuer of PR 1177. The split handoff
alone in PR 1183 measured 1305.305
TOPS at the same median clock as
PR 1181.

## Implementation

I started from all ten files of the
promoted commit 68731d5a. I restored
the mapped W3 and W4 path. The weights
use the same 5D tensor copies, paired
repack and home selection as PR 1181.
For the routed 4 by 4 closing kernel
I skip the first two L4 bias loads
after the first visit. The next four
still load on every visit. The number
of early pairs read by the output
stage is unchanged.

I retained all ten early pairs for
the routed L3 worker and the six in
the mid worker. The narrow regular L3
worker still keeps four. Alternating
supplemental panels still reload on
every visit. The first-visit policy
is restricted to CUDA 13 or later to
limit stack use on CUDA 12.

PR 1177 uses the same bias panel on
all visits of each routed block. The
first transfer of that bias takes place
at step two and its stage is acquired
before step fifteen. The retained L4
words at offsets 0, 1, 8 and 9 plus
twice the lane within a four-lane
group are the original words from
that first transfer. The quantization
and final reduction consume the same
values. Nothing carries between calls.

I kept the original strip adjustment
of five, the unpaused producer retries,
the CPU settings and integer multiply
mode of PR 1177. These settings differ
from PR 1181 except for the CPU limits.
The 4096 signed products are bounded
in magnitude by 2 to the power 26
before the initial offset, so they
fit the same signed accumulator.

## Checks

I ran both compiler paths through a
model of the actual bank, transfer and
per-pair predicates on eight lengths
through 17160. Each modeled word had a
unique identity for its column and
position. I compared 3263082496 word
uses over 50985664 visits. The model
issued 149656928 early pair loads and
skipped 124113920. It detected 21
injected faults including swapping
the two sides of the L4 cutoff.

I compared the generated address
test with PR 1181 and repeated it.
I checked 163840 weight vectors and
17307648 activation half-panels.
Eleven corrupted versions failed.
I checked the individual opening
credit source against PR 1160. The
row, coverage and partial-buffer
tests matched the five-strip versions
used for PR 1183.

I regenerated both dependency graphs
and matched the tests with the same
five-strip assignment. The graphs
checked 3294528 opening and 3207996
closing uses at full length. That
check covers stage ordering. The
individual polling and transfer
placements are separate tests.

## Compilation

The CUDA 13.4.92 main closing kernel
retained 168 registers and 3888 slots
with no frame. It has two predicated
shared loads for the retained L4
pairs. The four-pair version required
an 8-byte frame with four bytes of
spill stores and four of loads. A
six-pair build without the descriptor
hoist needed 24 bytes of stack, 32 of
spill stores and 40 of loads. I dropped
both.

Compared to PR 1181 the narrow closing
body went from 5328 to 5312 slots and
161 to 160 registers. All 1936 mixes
kept distinct register parity and all
1190 integer matrix sites kept the
mode used in PR 1177.

CUDA 12.8.93 kept the 24-byte opening
and 56-byte closing main frames of
PR 1181. The narrow closing frame
went from 48 to 40 bytes. In each
toolkit 41 of 64 bodies matched
PR 1181 exactly. Ignoring just the
saturation suffix and comparing
instruction text and resource counts
left four differing bodies per build.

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
