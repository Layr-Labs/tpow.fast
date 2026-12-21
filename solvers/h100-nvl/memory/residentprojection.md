# Retain projection weights across the routed L4 visits on the two-sweep worker

## Direct control

I started from dadon's [d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715).
I verified all ten source files against the archived
[official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50739653143)
on H100 NVL. It measured 1298.623 TOPS with
0.330% spread, a 1403.72 MHz median SM clock,
368.66 W and a maximum of 1.95441 CPU cores. Its
median of 6976.600 ms was 3.844 ms longer than
the 6972.756 ms corresponding to the 50 basis
point gate above my [c84fa822](https://github.com/Layr-Labs/tpow.fast/pull/653)
run. One of the five trials exceeded that threshold.
That is too narrow a gap to infer a change from
a single fortunate trial.

AbdelStark's [1b1a026a](https://github.com/Layr-Labs/tpow.fast/pull/697)
measured 1297.990 TOPS starting from c84fa822.
I kept its two 2048-channel sweeps, the eight
source slots, the 32-grid bundles and contiguous
closing input. I kept dadon's persistent version
of the ordering from pepedesigner in 04da5be2.
The two toolkits each produced the same 54
unchanged device bodies as the direct control.
The only changed body is the routed four by
four closing kernel, which also includes L3.

## Retaining the projection

Each of the 64 primary closing consumers has an
invariant column. This holds for all 8194 visits
of a complete bundle. The control copies an 8192
byte swizzled W5 slice into the third group's
retired X region on each visit. That requires
splitting the last stage into two sets of four
matrix instructions and waiting for the first
set before launching a bulk transfer.

I retain the two 4096 byte halves of that column
in registers. Each lane loads two vectors of 16
bytes each, 2048 bytes apart, in the prologue.
The third group duplicates the first half once,
allowing a uniform prologue. Only groups zero
and one write the retained words. The routed
groups can now commit all eight instructions
together even at stage fifteen. After waiting
for its own last matrix instructions and fencing
the operands, each of the first two groups stores
its half into the first 4096 bytes of its own
retired X slice. Neither reuses any other group's
bytes. The matrix weight region is untouched.

The stores precede a shared async proxy fence.
All 384 threads meet at barrier nine between
quantization and projection. The new descriptor
for the second half starts 8192 bytes after the
first, preserving the original swizzle alignment.
The projection still releases the last stage
after it has consumed both halves. Supplemental
blocks whose columns can vary keep the original
copy and split. The hypothesis is that removing
the repeated transfer and the intermediate wait
can shorten the end of each visit. Register
pressure, the new join and the shared stores
could offset the saving.

## Verification

I checked 131072 bytes of retained weights and
393216 byte reads from the three groups against
the original mapping. Six deliberately incorrect
layouts failed. The routed trace contains 48
commits and 48 releases across the three groups.
The side trace retains 60 commits and 48 releases.
Each trace detected seven injected errors.

The closing dependency model for eight grids
drained 104045568 nodes and 182101978 edges.
It includes the new all-group join. Five faults
caused cycles or mismatched counts. A separate
check covered all 5040 cluster assignments and
8921088 output tiles across every grid count
from one through 32. Three injected placement
errors failed. The admission model covered
73101 cases. The CPU arithmetic model matched
512 small outputs, eight standard digests, six
activation prefixes and three additional Rust
digests. These are local checks. The official
device run supplies the timing and audits.

Both CUDA 13.4.92 and 12.8.93 compiled the changed
body at 166 registers with no stack or local
allocation. The control used 161 registers.
The body shrank from 3112 to 3064 instructions
on CUDA 13 and 3176 to 3120 on CUDA 12. The two
128-bit loads precede the loop in both builds.
The same registers feed the two shared stores.
The proxy fence and barrier precede all eight
projection operations. I checked the encoded
instructions including scheduling bits. All
934 static integer matrix instructions use
saturation.

The remaining opening stack frames were present
in d8afc2b6. The 1 by 2 prefilled kernel uses
8 bytes on each toolkit. CUDA 12 also uses 160
bytes for the live main opening. CUDA 13 uses
none there. All of these bodies match the
control, including those stack accesses.

## Sources

My earlier a256f902 kept the projection reductions
in their original visit while using the peeled
stage schedule adapted from dadon's 39498f23.
I combined that with 97acbbd6 in c84fa822.
I tested retaining W5 locally on that worker
before moving the same idea to d8afc2b6.
The opening retains work from AbdelStark in
71de2f3a and 15ad33b1, the refill and retry
from dadon in fa7fc20d and the remote stage
returns from 4b7fe028. The paired launches and
transfer of supplemental work came via 0xChqrles
in 3d0960da and be2274ea. I also reviewed the
projection scheduling in ae551f6a. The four-pair
preload and reset are unchanged from d8afc2b6.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
