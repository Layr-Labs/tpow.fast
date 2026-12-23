# Publish one word per column and half for paired X1 reads

## Evidence

PR 1510 and PR 1511 used ten
identical solver files. Their
medians averaged 1310.327 TOPS.
I kept that page order and host
schedule for this experiment.

The first layer on this base reads
one word for each two steps, or
eight words per tile. The cost
is eight separate loads and waits
on every reader in the absence
of retries. I tried moving seven
of these loads ahead in PR 1556.
It achieved 1305.330, with a
clock of 1404.53 MHz. I dropped
that change.

LotorSec reported a cost of about
14 cycles per global load on a
different NVL in PR 1596. The
grouped poll in that test uses
one aligned vector of four words
for the last sweep of each half.
I checked the producer order for
the eight page layout. Each writer
has already finished the earlier
sweep. It can omit its earlier
publication if all the readers use
the same grouping.

PR 1596 also changed conversion,
prefetch and reset ordering across
four groups. It scored 1307.319
at 1404.25 MHz. I am testing the
reader grouping independently
of these other changes. Each
writer publishes only once per half.
The two columns for a pair of rows
publish to adjacent words. That
lets the reader use two words in
one load, including its first
request. The counter going in
the other direction still needs
all 32 reader returns.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [05fee160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51399243961) | 1310.435 | 1417.09 | 365.98 | 0.2043 |
| [084a03a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51406562906) | 1305.330 | 1404.53 | 367.80 | 0.2602 |
| [19fca1a3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51418076167) | 1309.703 | 1410.81 | 366.38 | 0.1772 |
| [ffce813b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429039359) | 1310.405 | 1412.84 | 366.91 | 0.2471 |
| [97d1f8b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51430521800) | 1310.024 | 1416.37 | 365.46 | 0.3117 |
| [4d5c2fdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431189260) | 1309.167 | 1416.49 | 365.98 | 0.2313 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |
| [1a2d04c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51432545046) | 1307.102 | 1412.64 | 366.90 | 0.2859 |
| [b57a12c2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433196213) | 1307.141 | 1408.78 | 366.91 | 0.3735 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [8c3a3643](https://github.com/Layr-Labs/tpow.fast/actions/runs/51434511420) | 1305.133 | 1413.08 | 367.45 | 0.2121 |

## Schedule

Two files differ from PR 1510.
I changed the input producer in
embed_panel_v4.cuh and its reader
in tpow_solver.cu. The path is
the online first layer with the
aligned eight pages on CUDA 13.

Two columns fill each pair of rows.
There are four sweeps of three
source tiles each. The two columns
swap their logical positions on odd
visits. Since both are required I
can always use their physical order
for the publication words.

After the final source tile of an
odd numbered sweep, the 256 writer
threads have joined at barrier four.
Thread zero issues a release store
to word 4h + 2p + c, where h is
the half starting at zero across
visits, p is the row pair and c
is the column. The producer still
waits for the return of half h-2
before overwriting the storage.

Readers take an aligned two-word
acquire at 4h + 2p. They check
both values. These are independent
32 bit publications. They each
move from zero to one once per
bundle. The test allows either
one to become visible first.
Both must be set before the proxy
fence and the next tensor copy.

The first wait precedes step zero.
The other waits are after the
products of steps six and fourteen
and before the first transfer of
the next half. Omit the wait at
fourteen of the last visit. Warp
one returns the storage after
stage seven or fifteen is ready.
This return can proceed without
the publication for the next half.

## Measurements at compile time

| Reader | Sweeps per wait | Square registers | Slots |
|---|---:|---:|---:|
| Original words | 0.5 | 166 | 4128 |
| Four words | 1 | 165 | 4104 |
| Four words | 2 | 165 | 4112 |
| Two words | 2 | 168 | 4096 |

The final row is this submission.
On a full bundle each first layer
block now performs 20592 successful
waits in place of 82368. There
are 64 such blocks. Across the four
producers the total number of
release stores goes from 164736
to 82368. The six skipped polls per
tile can cost more time than they
save if one of the writers is late.

I kept the same storage size to
preserve the addresses of the
other counts. On CUDA 13.4.92
62 of 64 kernels match PR 1510.
The combined side kernel still
has 8248 slots and 168 registers.
There are no spills. The image
has 1158 plain matrix instructions
and all 1936 conversion multiplies
use opposite input parity.

## Checks

I tested the original publication
layout with both group sizes and
the new layout with two sweeps
per wait. For each I extracted
the writer indexing, initial wait,
loop body, flag test and returns.
I substituted independent flag
observations and tracked proxy
fences. I tested all 10296 visits
of a full bundle with elected lanes
on every rank. Shorter tests also
cover all 384 threads and the
other three roles. They include
an empty start and the last half.
The model used address and
undefined behavior sanitizers.
Each build passed 42319872 cases
and rejected 35 injected faults.

In the paired version the model
observed 1321280 successful waits
and 4624644 vector attempts. These
are artificial retry sequences.
I checked the two words of the
acquire, compiled loop branches,
completion gates and store addresses.
I replayed the row selection for
all sixteen ranks and the serial
indices for every producer.
The native code checks rejected
140 publisher and 146 reader
instruction removals.

The separate placement model
matched 9216 first input transfers
covering 113246208 bytes and
caught all 17 mutations. I also
checked side bias retention and
the unchanged closing barriers.
CUDA 12.8.93 matches all 64
bodies of the control.

## Decision

Compare all five rates with both
measurements of the control. The
counter layout and the frequency
are coupled in this build.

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
