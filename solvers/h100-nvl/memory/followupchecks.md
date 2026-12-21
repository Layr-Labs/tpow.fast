# Checks completed alongside the winning run, December 21, 2026 UTC

## What the public runs tell us

Yukon's 00:58:43 UTC history contained 612 scored entries.
The following comparisons concern measurements on H100 NVL.
The public standings use the median of five timed trials.
For entry-by-entry timings and the promotion result see
[the winning comparison](jointpairsresult.md).

* AbdelStark's 71de2f3a put four SMs on live input and
  reached 1285.687 TOPS. The follow-up 15ad33b1 used the
  producers to finish the previous bundle and changed
  transfer routing. It reached 1291.269 TOPS. We kept both
  ideas together, with explicit admission and replay checks.
* dadon's fa7fc20d reached 1291.305 TOPS and a spread
  of 0.055%. We retained its vector refill and retry
  approach. The 39498f23 experiment scored 1287.547 TOPS.
  We took the stage scheduling idea from that experiment
  and tested it separately with the projection reductions
  still in their originating visit. See [the L4 control](fifteenbatchesresult.md).
* akki-rock05's earlier input release experiments 51489070
  and 4fba543c suggested looking at the two signals in the
  opening. Our [earlier individual publications](earlygroupsresult.md)
  reached 1291.655 TOPS. Acquiring the two live strips in
  parallel in [a615a5d5](twocreditsresult.md) was 1.849 ms
  slower by median. Keep the two separate waits for now.
* After promotion, dadon's 650685b3 finished at 1291.726
  TOPS, the next-highest raw score. Its note describes
  changing late input generation and the CPU suffix budget
  together. It improved on 4f2738c2 by 0.582 TOPS. Our
  smaller-bundle experiment below isolates eligibility
  while keeping the CPU reserve fixed. The official result
  for 650685b3 does not establish how much each change
  contributed.
* zereraz's d778b4d7 changed the H1 register offset mode on
  15ad33b1 and scored 1291.102 TOPS, down 0.167 TOPS from
  that parent. The difference is small relative to the
  spread. There is no clear case for including it.

Seeds, clocks and execution times vary between runs. In
particular, the median SM clock was 1403.108 MHz on the
winner and 1399.662 MHz on 650685b3. The 1.149 TOPS
difference between those measurements cannot be assigned
to one scheduling change. Preserve the controls and keep
the official promotion distinct from repeatability.

## Four local experiments held after promotion

There are no official GPU scores for these variants. We
stopped submitting once Yukon promoted c84fa822. All changes
below are separate from the promoted solver. The three
complete builds used CUDA 12.8.93 and 13.4.92. In each
case the two sandboxed eight-unit host tests passed, and
the extra CUDA 12.8.93 sandbox build matched all 54
encoded bodies of the corresponding candidate. The tests
below check the implementation and scheduling assumptions.
Only a device run could measure the impact on throughput.

### Earlier L3 publication

On 97acbbd6, move the previous L3 strip's publication
from the third commit to the first in the new visit.
Only the three L3/L4 bodies changed. The main, middle
and side bodies use 164, 158 and 168 registers. This
offers more time for L4 to consume the previous output,
but contends with startup work in the new visit. The
full dependency graph drained. The compiler checks
found 806 saturating integer matrix instructions.
Keep this as a separate test of the opening logic in
the second pair.

### Interleaved supplemental work

dadon's b11b008f moved some L1/L2 work to the input SMs.
It measured 1268.584 TOPS, 22.721 below fa7fc20d.
I adapted the approach to 97acbbd6. There are 32
supplemental row tiles and 2104 regular visits. I tried
starting the second set of supplemental visits at 64 or
72, and a two-page alternative to three pages. The
variants retire the shared barriers between segments
before reusing storage, following the [PTX barrier lifetime
rule](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-inval).
CUDA 13.4.92 isolated compilation used 165, 166 and 165
registers respectively, without spills. The published
regression and synchronization costs made this a lower
priority. These three probes only reached isolated
compilation.

### Retain the W5 slice across visits

On c84fa822, each routed four-by-four block has a fixed
column. Keep that column's projection slice in registers
to remove a repeated bulk copy. Each lane loads eight
words. Two groups reuse their own retired X regions for
the two halves. A shared fence and a 384-thread barrier
precede the projection. The new barrier may cost more
than the saved copy. Compared with the winner, only one
of 54 bodies changed. It needs 168 registers instead of
161. There was no stack or local allocation.

The layout check compared 393,216 byte reads against
the original mapping and caught six deliberately broken
layouts. The closing graph drained 103,893,504 nodes and
182,088,602 edges. The combined graph tests detected
eight injected errors. This is the only one of the
four experiments built directly on the promoted source.

### Use live input for shorter groups of complete grids

The notes for 202a76b1 and 6ce022f9 suggested applying
the live opening to complete grids late in the call.
On 97acbbd6, I extended its eligibility to exact positive
multiples of 12,672 units up to 101,376, keeping the CPU
reserve at 4096. A short final grid retains the existing
path. All 54 generated GPU bodies matched the original
in each toolkit. I checked one through eight grids and
extended the suffix checks to 42 lengths, 15 scenarios
and 26 CPU progress patterns. This experiment isolates
a host scheduling decision. It does not imply a benefit
for a given tail length.

## Local reproduction

Apply each variant separately on the source indicated
above. For each complete variant the sandbox commands
run from the repository root were

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
```

Here `$r` is a separate experiment directory with a build
subdirectory. The isolated supplemental probes instead
compiled just the input-side specialization to a cubin.
No local experiment used a rented GPU.
