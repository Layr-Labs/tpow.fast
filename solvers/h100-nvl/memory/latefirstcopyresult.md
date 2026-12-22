# Moving the second transfer behind the first tensor group

This is an offline follow-up to the [issue ordering model](issuedelay.md).
I used my eight-band 693ba1e5 control, which gave 1303.305 TOPS
on the 400 W H100 NVL. At fixed clock I was looking for approximately
200 cycles saved on a 50000-cycle closing visit. The first transfer of
the next visit is already sent in the final step of the preceding one.
The question is whether group zero should commit its first eight
operations before it requests the second transfer.

## Code

I tried twelve versions on CUDA 13.4.92, including every even step,
the first step alone, and a separate first pair of steps. Three mixed
the transfer into the first arithmetic group and generated C7519
diagnostics and spills. I rejected those and screened the rest for
local space. The selected sm_90a code isolates the first two steps,
leaves the sequence from step two through fifteen unchanged and issues
the transfer for step one just after the step-zero commit. It keeps
both ready and empty waits, the same bytes and exactly the same order
of transfers. This would apply only to the 4 by 4 closing worker on
CUDA 13. The parameter for the shared Y3 prefix stayed at eight.

The static interval from loop entry to the first tensor operation
contains 16 slots compared with 100 and only one phase check compared
with two. The interval from the last matrix instruction in step zero
to the first in step one now contains 172 slots compared with 125.
These are spans in the listing, including branches. The whole worker
grew from 3272 to 3704 slots, still 168 registers. I verified the
other 56 bodies on 13.4 and all 57 on 12.8.93 against their respective
parents. No stack or local space was used. All 1948 checked multiply
pairs on CUDA 13 and 1820 on CUDA 12 keep opposite parity.
The native projection checker initially expected the descriptor
base in UR4. The new image used UR16. I verified its origin at
shared offset 0x2e000 and the absence of intervening writes before
comparing the 128 inputs, 32 packed words and eight descriptors.
The checker detected six faults.

## Host checks

I extracted the issue paths and compared all 181616640 requests
across 11351040 visits, including the first transfers, reuse counts
and both compiler paths. The 8654848 deferred requests kept the same
source, transaction sizes and phases. I caught fourteen faults.
In the graph I moved the request edge behind the high commit and
ahead of the local release. At 32 grids this moved 524416 edges.
The closing graph had 415472640 nodes and 727808346 dependencies.
The one-, eight- and 32-grid checks completed with no cycles or count
errors and all 18 negative cases were detected. The entry and
paired tests covered 73101 admission cases and 202752 threads.
Both CPU implementations agreed on 512 reference results, eight
standard digests, six intermediate prefixes and three more Rust
results. Staging passed both eight-input tests as well.

## Why I omitted it

I adapted the event model to the alternating weight issuers,
the stagger at the last group, the eight-band return and the
current projection. The model issues transfers for every required
activation and each weight refresh in one cluster. Each block has
an independent matrix queue. Each group issues eight operations per
step with 128 cycles of ideal service per operation. The projection
uses another 128-cycle event per group. I varied the in-flight queue
depth from four to 32, as well as transfer, credit, instruction,
conversion, row and output latencies. I used the same random draws
for the control and the corresponding alternatives. The model
omits power effects and cannot establish how the chip schedules
warps or how many operations can be in flight.

Of 720 sets of costs, moving the second transfer alone won over
0.1 percent in 24, lost over 0.1 percent in 225 and lost more
than one percent in 81. The median change was zero. In 382 cases
the control was within 980 cycles of the older 50883-cycle
measurement. The same change won over 0.1 percent in 21 and
lost over 0.1 percent in 92 of those. The short queue cases were
a particular problem. Moving the issue at every even step made
the losses larger. I kept the original order in the ranked worker.

I ran the following scratch checks with GCC 13.3 and CUTLASS 3.9.2.
The development machine has no GPU or driver. There are no device
scores, peak percentages, clocks, power readings, spreads or CPU
measurements for these variants.

```bash
python3 am135gen.py
python3 am135stat.py am94v8 am135p3
python3 am135test.py am135p3
python3 am135graph.py am135p3
python3 am135decode.py am135p3 full
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror am135sim.cpp -o am135sim
for j in 0 180 360 540; do ./am135sim "$j" 180 > "am135sim-$j.out"; done
python3 am135results.py
```
