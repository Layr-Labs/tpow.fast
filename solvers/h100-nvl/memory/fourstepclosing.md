# Separate the first two L4 steps and repeat the next twelve in groups of four

## Question

How much of the control flow on the last hidden product
can the compiler remove if it sees the two startup
steps and the phase of each shared buffer directly?

The routed L4 code uses two ready slots, four empty
barriers and alternating phases for each slot.
The first step requests step one, which can reuse
weight data from the previous visit. The second step
requests step two, the only step that can bring in
a fresh bias. Through step thirteen the normal loop
has no further exceptional weight or bias requests.
With two steps per loop in the control, the compiler
must still allow both startup cases on each iteration.

I want to take just these cases out of the repeated
part. Grouping by four then makes the ready phases and
the two pairs of return addresses periodic. This can
reduce integer issue and branch work on the warp that
feeds the tensor cores. The opposing risk is a larger
instruction footprint. The benefit depends on which
instructions are actually exposed.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |

Both control rows use the same ten sources, which gives
a 3.174 TOPS difference between official medians with
no code change. At the 1299.391 leaderboard mark, the
faster control needs a further 30.1 ms per measured call
to clear a half percent. Across approximately 84000
regular closing visits on each participating block that
would mean about 358 ns per visit. There are fewer visits
when the host finishes a suffix. I am testing one possible
part of this gap.

## What changes in the schedule

I started from the a256f902 schedule derived from the
stage macro of dadon in 39498f23. The first fifteen
steps use eight signed saturating matrix operations per
commit. The last step has two groups of four and retains
the special wait before loading W5. The previous change
in 7f8f9354 delayed a reload until after a matrix commit
and lost over forty TOPS. This time every transfer stays
in its original position relative to the waits and the
matrix instructions.

In the routed closing path for CUDA 13 and later, steps
zero and one are two explicit calls to the existing
macro. Steps two through thirteen are a loop with an
unroll factor of four. Fourteen and fifteen are the
original explicit calls. The iteration at thirteen
still checks the next activation strip. At fourteen
the final data arrival is still observed by the elected
lane before publishing a return. At fifteen the other
lanes wait on the final stage and the elected lane can
request the next visit when it exists. No extra visits
or synchronization events are introduced.

The barrier phase for the incoming empty slot still
depends on the step. The new loop does not assume that
all barrier state repeats every four steps. The
original expressions compute the generation for
each specific transfer. On odd visits the original
panel reversal is preserved. The first two weights
then match those already in the physical slots.
The shared overlay for W5 uses activation storage,
leaving those weight panels intact. The small clusters
and CUDA 12 keep their original code.

## Compiler checks

I compared ten schedules on the routed specialization.
A variant with two explicit initial steps and six final
steps incurred spill traffic and was discarded. Full
expansion of all sixteen steps produced 5136 slots and
166 registers. I selected the shorter four-step repeat
with just two explicit steps at each end.

In the full CUDA 13.4.92 sm_90a image the closing
specialization changed from 162 to 161 registers.
Its size rose from 3424 to 4064 instruction slots.
The repeated region went from 319 slots traversed
seven times to 511 slots traversed three times.
To compare the code layouts I counted the spans after
the last static L3 matrix instruction and before the
first projection, expanding only the L4 loop back edge.
The resulting count went from 3494 to 3039 slots, with
232 versus 208 branch sites and 153 versus 99 ISETP
sites. These spans include skipped paths and count
neither actual executed instructions nor cycles.

An older four-step test in 4202db6a reported a compiler
serialization warning. I checked for that warning here
and inspected the matrix groups. Each of the seven
ordinary static steps marks only the eighth operation.
The last step marks operations four and eight. The
dependency wait counts there are two, one and zero.
All 54 other CUDA 13 bodies and all 55 CUDA 12.8.93
bodies matched the control. Both images have zero
stack and local bytes and all 1820 inspected conversion
multiplies retain distinct source register parity.

## Host model

I extracted the new and old loop arms and the transfer
calculation. The model covers one to 32 grids with
256 regular visits per grid and with both zero and two
additional visits. I checked both routing conditions,
two commit settings and both compiler branches. Every
visit covers all 32 panels once. In 2163200 visits
I checked 34611200 steps and 4325376 instances of
weight reuse against the previous contents of the
same physical slot. Seven injected errors in step
order, grouping, reuse, panel selection and expected
bytes were detected. Replacing just the loop region
with the old text restores the control exactly.

The admission model passed 73101 cases. Eight standard
digests, six activation prefixes, three more Rust
reference inputs and 512 small regression inputs matched.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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
