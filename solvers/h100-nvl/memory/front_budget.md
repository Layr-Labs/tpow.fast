# New H100 NVL design screen, 2026-12-27

Control dfe253e. This is an offline scheduling study. No new CUDA variant
has a hardware score. [PR 2263](side_w2.md#official-result) passed but
missed promotion. Use the median, include startup, and compare against
the current leader and an interleaved run of the actual control.

## First experiment — give the four embedding blocks smaller whole dots

The opening uses 64 blocks each for L1 and L2 and two pairs for embedding.
Keep the existing 132-block placement. Use the two embedding warpgroups
in each block between publications. Keep the input and previous digest
work on their original third warpgroup. Give one pair extra L1 rows,
the other extra L2 rows. Assign complete K=4096 dots and quantize once
with the existing signed hidden arithmetic. Preserve the unsigned L0
correction. Do not touch the closing schedule, digest order or CPU split.

Earlier attempts did real work but lost throughput. [PR 2190](https://github.com/Layr-Labs/tpow.fast/pull/2190)
reported 1296.897 TOPS and [PR 2195](https://github.com/Layr-Labs/tpow.fast/pull/2195)
1288.235. A 128 by 256 helper consumes 32768 ideal tensor cycles before
loads or stores. [PR 2741](https://github.com/Layr-Labs/tpow.fast/pull/2741)
split larger tiles across K and scored 985.384. The published slack
estimates differ. Measure it before integrating any helper.

Try an interval of 13 regular visits. For one 128-row strip each helper
block computes twelve widths of 160 and one width of 128. The other
block starts 2048 channels later. A single warpgroup owns 64 rows.
CUTLASS 3.9.2 has the signed saturating N160 instruction in
mma_sm90_gmma_ext.hpp. Include it explicitly as needed. The final narrow
visit gives one pair room to embed a new 128-row strip. The pairs
alternate that duty. Per block the extra embedding has the same MAC
count as 32 additional hidden columns. Even the busiest visit now has
only 20480 ideal extra tensor cycles. This balances multiply count.
It does not balance the cost of producing and storing so many L0 bytes.

In interval e, generate extra strip e, process e-1 in L1 and e-2 in L2,
skipping invalid indices. Use three independent global slots for each
intermediate, with per-slot generation numbers, both writers completing
before consumption and both readers releasing before reuse. Keep the
regular credits separate. Publish regular data first. A worker must
never wait for a future interval while withholding a regular publication.
Model skew and prove forward progress before implementing these waits.
The lockstep check below cannot establish that property.

Let V count the original 48-unit visits and n the interval length.
Move P whole visits from the end of the regular work to helpers.
Each moved visit has six 128-row strips. Leave room for two drain
intervals. Set P=max(0,floor((V-2n)/(6n+1))) and R=V-P. Leave the
standalone path and P=0 unchanged. Use R for regular front work only.
Use V for closing, full output allocation and previous digest coverage.
For extra strip s use global row 768R+128s within the bundle. Map the
input counter from that absolute row with the existing 64-bit base and
tail masks. Keep deferred digest runs on a separate ordinal from the
remapped input counter. Each pair still generates exactly 3V strips.
L2 must scatter back into the existing Y2 layout across 192-row
boundaries. Never emit padded units.

The alternative 12-visit pattern moves more rows but has a longer
worst visit. Both schedules shrink the online eight-slot X0 ring to
four to retain all W0 panels. Check pair parity, input backpressure
and deferred digests separately. The K64 buffers require a new load
and swizzle plan. The existing K128 activation and paired weight maps
cannot simply be reinterpreted. Include split requests for widths
crossing panel boundaries. Check the resulting addresses against the
packer and budget the helper ring footprint against the live L2 sets.

### Decision sequence

1. On a development H100 measure per-pair L0 publication, reader waits,
   input generation and digest overlap on long warmed bundles. Test the
   four-slot ring alone. Stop if regular readers are already starved.
2. Compile the two-warpgroup N160/N128 helper separately and in the
   shared kernel. Require no spills, no new WGMMA serialization, and the
   same resident groups. Time it with the actual packed maps and stores.
   Also time the narrow visit with extra embedding. Compare distributions
   of available and consumed cycles. Averages can hide a late producer.
3. Screen time budgets using the formula below. Reject a schedule if
   extra front stalls consume the margin with no compensating power
   benefit. Check whole-worker timing and energy on alternating controls.
   No measured diagnostic overhead belongs in a submitted worker.
4. Before a ranked run, validate all intermediate bytes on both sides
   of an interval transition, a partial last strip, a full bundle and a
   multi-bundle case with previous digest work. Include large nonzero
   first units, deliberately skewed pairs, admission failure and replay.
   Check final digests, CPU use and the five measured trials.

For a first rejection test only, treat opening and closing visits as
equally expensive and give the schedule credit for every removed visit.
For CUDA 13 the denominator is 10296+9988. Given a measured control
time T and required time G, the remaining slowdown budget per regular
front visit in units of one visit is (P-(1-G/T)*20284)/R. Recalculate
with measured phase fractions and tails before making a decision.

## Independent alternatives

* **Mixed tiles on the L2 edge.** Preserve the 48 square blocks. In the
  remaining 768 by 1024 rectangle use a 512 by 768 middle cluster,
  two 256 by 384 pairs below and two 384 by 256 pairs on the right.
  For the first twelve blocks transpose the product and use three
  m64n256 groups for 256 by 192 output. Map each logical output channel
  back to its own bias and store into the ordinary Y2 layout. Prototype
  that store first. [Earlier register tests](registertiles.md) used
  four groups with N192. A vertical-pair-only change already disappointed
  in [PR 2706](https://github.com/Layr-Labs/tpow.fast/pull/2706).
  The search below minimizes steady requested bytes for the specified
  shapes assuming perfect within-cluster reuse and two retained W stages.
  Check actual TMA splits, register count, stalls and local versus remote
  bytes. The [Hopper TMA study](https://arxiv.org/abs/2610.34907)
  motivates testing the exact transfer size and fan-out.
* **Four-way projection reduction.** Within each routed row give each
  of four blocks two of the eight packed 64-bit outputs. Locally seed
  those pairs, receive the other three contributions, then issue one
  global addition per owned pair. Keep all sixteen original positive
  offsets and the final correction. The existing no-carry bound holds
  for every subset of contributors. [PTX red.async](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-red-async)
  requires remote destinations and matching destination barriers.
  An owner needs 6144 bytes plus synchronization, exceeding free space.
  Prove safe aliasing with a retired stage and measure the lost overlap
  from delaying its release. [Early slot return](projectionplanesresult.md)
  matters. An older eight-way [PR 369](https://github.com/Layr-Labs/tpow.fast/pull/369)
  measured 1239.781 against its 1257.446 parent. This is a low priority
  until a trace shows exposed global reduction stalls.
* **CPU and startup.** The current VNNI suffix cap is 16380 units and the
  worker already uses CPU help. Even the full cap falls short of the
  control's gap at the measured GPU rate. Avoid extra threads near two
  cores. See [CPU measurements](cpuvector.md) and [host history](study.md).

## Reproducible host checks

Run from the repository root on macOS with Python 3. This exercises
integer schedules, buffer accounting and rectangle coverage. It does
not execute device code, time kernels or prove GPU progress.

    sed -n '/^```python$/,/^```$/p' solvers/h100-nvl/memory/front_budget.md | sed '1d;$d' | python3

```python
from functools import lru_cache

# Each of two helpers owns 2048 output channels. One visit per width.
# One pair produces an extra 128 x 2048 x 64 embedding fragment per CTA
# in the shortest visit. The two pairs alternate that obligation.
for widths in [(160,)*12 + (128,), (192,128,192)*4]:
    n = len(widths)
    for rank in (0,1):
        col = 2048*rank
        for w in widths:
            assert col % 32 == w % 32 == 0
            col += w
        assert col == 2048*(rank+1)
    # The extra embedding costs the same MACs as 32 hidden output channels.
    high = max(max(widths), min(widths)+32)
    assert high == 32*((65+n-1)//n)
    assert [k for j in range(64) for k in range(64*j, 64*j+64)] == list(range(4096))
    # Four input slots, eight W0 panels, barriers, bias, previous digest,
    # and two K64 stages. Remainder must hold padding, new barriers and bias.
    smem = 4*8192 + 8*16384 + 256 + 8*1024 + 32*132*4 + 2*64*(128+max(widths))
    assert smem + 4*max(widths) + 32 <= 231520
    # Two drain intervals. Only shorten the regular front, never the back.
    checked = set()
    for v in range(10297):
        p = max(0, (v - 2*n) // (6*n+1))
        r = v - p
        assert p == 0 or (6*p+2)*n <= r
        assert r - 1 < (6*(p+1)+2)*n
        assert 3*r + 3*p == 3*v
        if p in checked:
            continue
        checked.add(p)
        # Ideal lockstep model. The three slots here are for extra strips
        # in global memory, separate from the four shared input slots.
        pending = [None, None, None]
        finished = []
        per_pair = [0,0]
        for epoch in range(6*p + 2 if p else 0):
            for layer in range(3):
                s = epoch - layer
                if not 0 <= s < 6*p:
                    continue
                i = s % 3
                assert pending[i] == (None if layer == 0 else (s, layer-1))
                if layer == 0:
                    per_pair[s % 2] += 1
                if layer == 2:
                    finished.append(6*r + s)
                    pending[i] = None
                else:
                    pending[i] = (s, layer)
        assert finished == list(range(6*r, 6*v))
        assert pending == [None]*3 and per_pair == [3*p,3*p]
    # Explicit input order at boundaries and at full depth. Feed the
    # optional fourth strip after the regular three in the narrow visit.
    for v in (1, 8*n-1, 8*n, 8*n+1, 4752, 5014, 10295, 10296):
        p = max(0, (v - 2*n) // (6*n+1))
        r = v - p
        inputs = [[], []]
        for step in range(r):
            s, phase = divmod(step, n)
            for pair in range(2):
                start = 6*step + 3*pair
                inputs[pair].extend(range(start,start+3))
            if s < 6*p and phase == widths.index(128):
                inputs[s%2].append(6*r+s)
        assert all(len(x) == 3*v for x in inputs)
        strips = sorted(inputs[0] + inputs[1])
        assert strips == list(range(6*v))
        # Each strip covers eight units. Clip the final visit to valid units.
        for tail in range(1,49):
            units = 48*(v-1)+tail
            full, rem = divmod(units, 8)
            assert full <= len(strips) and (not rem or strips[full] == full)
            base = (1 << 40)-1
            assert (base + units)*32 < 1 << 64
    print("interval, regular, extra, spare bytes, cases", n, r, p, 231520-smem, len(checked))

# Linearize the 768 x 1024 rectangle on a grid of 64 x 64 squares.
# Only uniform rectangular clusters of 8 or 2 blocks. Charge unique
# input payload per cluster with 16 X stages and 14 fresh W stages.
def shapes(n):
    for h,w in ((3,4), (4,3)):
        for rows in (1,2,4,8):
            if n % rows == 0:
                a,b = h*rows, w*(n//rows)
                if a <= 12 and b <= 16:
                    yield a,b,256*a + 224*b

@lru_cache(None)
def best(used, middle, pairs):
    if not middle and not pairs:
        assert used == (1 << 192) - 1
        return 0
    free = (~used) & (used + 1)
    y,x = divmod(free.bit_length() - 1, 16)
    cost = float("inf")
    for n,count in ((8,middle), (2,pairs)):
        if not count:
            continue
        for a,b,kib in shapes(n):
            if y+a > 12 or x+b > 16:
                continue
            mask = sum(((1 << b)-1) << (16*j+x) for j in range(y,y+a))
            if used & mask:
                continue
            rest = best(used | mask, middle-(n==8), pairs-(n==2))
            cost = min(cost, kib + rest)
    return cost

old = 4864 + 4*2560
new = best(0,1,4)
assert new == 4736 + 2*2368 + 2*2432 == 14336
print("steady operand KiB for L2 edge", old, new)
```

Local output on December 27

```
interval, regular, extra, spare bytes, cases 13 10166 130 5472 131
interval, regular, extra, spare bytes, cases 12 10156 140 1376 141
steady operand KiB for L2 edge 15104 14336
```

Spare bytes precede new bias, barriers and alignment. Cases count distinct
P values after checking all 10297 visit counts. The payload result excludes
first visits, setup, writes and any extra gathers.
