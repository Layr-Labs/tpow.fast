# Sharing 28 KiB per sender in two square clusters

## Design, 2026-12-19 UTC

The earlier [mixed schedule](mixedgroups.md) paired two square
clusters with five rectangles. Replace the first and third
clusters of [y523](finalpairs.md) the same way, keeping the
shorter issue loop, release predicates and commit groups.
Target fewer than 500 and 600 slots for the full main ordinary
and projection loops respectively with equal source bytes on a
cold stage within each cluster. I expected 0.2 to 0.4 percent
potential for a more balanced release path. The earlier analysis
found that the extra activation requests may instead cost more
than the weight reads they save. 7893d8de and f88881c6 used
seven square groups on other controls. Neither matched the
best December 19 results. The 50f8aa10 entry used unequal W
splits for the two-row shape.

A square group has four rows of activations and four columns
of weights. In each row, ranks at even parity of row plus
column send one 24 KiB activation half each. The two
publishers have distinct half indices. In each column,
rows 0 and 1 supply the low 32 KiB weight half and rows
2 and 3 supply the other half. Divide each weight half
between these ranks. The rank also sending X sends 4 KiB
of W and its partner sends 28 KiB. The lower rank sends
the prefix. This gives each of the sixteen ranks 28 KiB
to issue on a cold stage. On a stage with retained weights
there are just eight transfers of 24 KiB. Block shapes,
the 112 KiB destination, tensor instructions, barrier
phases, activation and weight layouts stay unchanged.

Every block still calculates a full result. A dual sender
requires seven returns and a W-only sender needs four. Each
reader sends to its two X publishers and the four suppliers
of W, counting itself once where the groups intersect.
The other five clusters keep dual senders and nine returns.
The first four groups use the same starting K block. The
middle and side launches are unchanged, as are all short
and portable paths. The number of main-cluster payloads
including the initial biases falls from 430416 to 397648 per
full layer. The regular return path count falls from 2064384
to 1835008, counting every stage before suppressing the
last projection return. The total requested X and W bytes
fall from 7993294848 to 7455375360. These are structural
counts. Traffic that reaches global memory can differ.

## Lifetime check

The [PTX primary phase rule](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-primary-phase)
requires a successful wait before subsequent arrivals on a
barrier. Counting the return contributors does not by itself
establish this property. I checked how each reader Q must
observe a wait by a sender P before returning the new credit.
A fresh transaction goes from P after the wait to Q before
its use. When Q reuses W, the following second chain matters.
For stage t, P arms the transfer before its own return of
stage t minus one. Q waits on that return before arming
stage t plus one. Q arms that stage before collecting the
credit for t. This holds even on the first two stages of
a new tile where Q does not depend on a fresh weight delivery.
Every omitted cross-rank W delivery has the required reverse
edge in l565. These claims apply to the schedules tested here,
including their place of issue relative to the collector.

Across both products, all legal lengths, the main launch,
portable fallback and residual work, a C++ test checked
56230960 empty phase dependencies. 55203056 have the direct
chain including self. The other 1027904 have the reverse
chain. The same check on s207, y523 and z536 covered
56689152 paths each with 995392 via the reverse chain.
The earlier u152 has the same peer relationships. For its
full ordinary grids, the even request from group two is
before group two contributes the preceding odd return.
The odd request by group zero is before its contribution
to the preceding even return.

I also propagated the latest preceding request per sender
through the full event graph for every 16-block group. This
independently checks the ordering for each path in the full
main launch. l565 has 1833216 such orders on ordinary products
and 1832320 on projection. The graphs had 4816896 vertices
and 10174624 edges on ordinary products and 5017600 vertices
and 10517680 edges in projection. Both graphs were acyclic.
Both deliberately cyclic controls were detected.

l562 uses separate X-only and W-only senders. Its graph is
acyclic but the two checks above independently failed to
establish 8128 orders per product. The first is a return from
rank zero to rank one at stage 16, where the newest preceding
request by rank one was stage 15 in the model. The same
concern applies to the discarded m287 assignment. Exclude
this choice. This finding is a missing dependency under
the model, with no observed device error.

## Build and checks

l559 through l574 varied the weight cut, sender assignment,
mask broadcasts, number of square clusters, release predicate
and bias of the checkerboard. Uniform 12 KiB X and 16 KiB
W per sender gave 485 and 554 slots. Separate publishers
gave 510 and 584. The selected assignment used 466 and
543 with CUDA 13.4.92, compared with y523 at 458 and 560.
Four squares gave similar static counts but the earlier
activation reuse estimates indicated larger risk. CUDA
12.8.93 compiled l565 to 482 and 564. Both builds used
164 and 161 registers with no stack or local memory. Of
22 kernels just two changed. All 1824 inspected quantizing
IMADs have opposite input register parity. Every inspected
commit position and wait depth matches y523.

The CPU used GCC 13.3.0 on Broadwell. These development
commands ran outside the checkout.

```bash
python3 lgen.py
bash wprobe.sh l565 13
bash headprobe.sh l565 13
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/l565" sm_90a "$v/v12/l565-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/l565-art/build.sh" rf129
python3 kpark.py l565 y523
python3 loop.py -a v1?/l565-art/asm
g++ -Il565 -std=c++17 -Wall -Wextra -Werror -O3 mtest.cpp -o checkl565
./checkl565
g++ -Il565 -DMIX -std=c++17 -Wall -Wextra -Werror -O3 pcheck.cpp -o phasesl565
./phasesl565
python3 ldag.py
for h in 0 1; do
  g++ -Il565 -std=c++17 -O3 -march=native -Wall -Wextra -Werror "ldag$h.cpp" -o "l565-dag$h"
  "./l565-dag$h"
done
python3 lcase.py l565
for g in checkdesc_l565 l565_roles l565_early l565_lost; do
  g++ -Il565 -std=c++17 -Wall -Wextra -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all "$g.cpp" -o "$g"
  "./$g"
done
bash ymath.sh l565
```

The layout test checked transfer coverage at 2 KiB granularity
on 229376 requests per product. Descriptor and release checks
passed 368640 pairs, 92160 warp mask cases, 101376 thread
roles and 196608 simulated matrix operations. The two negative
controls for premature reuse and a missing warp failed the
intended assertions. The arithmetic tests passed eight
prescribed answers, six activation prefixes, three extra
Rust digest comparisons and all 512 public digests.

**Verdict** Keep l565 for a device comparison. No GPU runtime,
driver, clock, power, temperature, spread or TOPS result for
this experiment. Reject l562 for the missing order and the
four-square alternatives for larger estimated L2 traffic.
