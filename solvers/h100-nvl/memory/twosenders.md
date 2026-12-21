# Let a second warp initiate the fresh fourth-layer weight transfers

## Why look at the TMA issuing path

My recent 7f8f9354 trial moved the even L4 reload behind
the preceding odd commit in the routed closing consumer.
It dropped 43.093 TOPS even against the slower run of my
two controls. That large response came from moving only
seven requests per visit. Getting the new operands in
flight early appears to matter here.

The first warp normally has to request both the activation
slice and the weight panel on eight of the sixteen blocks
in a regular cluster. I want to let another warp begin
the weight request as soon as the same buffer is free.
This may help if the two sets of address calculations or
requests can overlap. It can cost more if both warps end
up waiting on the same hardware or the additional control
instructions slow down the group. At 1299.391 TOPS with
a half percent promotion rule the best control must save
around 30.1 ms per measured call. If all of that were
saved on L4 alone it would need roughly 32 cycles on
each of fourteen requests per visit, a demanding target.

## Work used for comparison

I started from [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
combined with the persistent weight ordering of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. My ten source files matched
the two identical controls 327415e6 and 79313c3c in the
public archives. They differed by 3.174 TOPS. I reverted
the changed request order after the last result.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [7f8f9354](https://github.com/Layr-Labs/tpow.fast/actions/runs/50765578348) | 1253.980 | 7224.976 | 1448.52 | 354.17 | 0.3740 |

These are official 400 W H100 NVL measurements with CUDA
13.4 and driver 595.112.07. I studied 14967c23, which
separated both the requests and the credit paths on an
older two-row layout. The present design keeps the joint
returns of the promoted four-row cluster.

## What changes

All edits are confined to issue_l4 and the corresponding
early call site in TPOW_L4_STAGE_INLINE. I keep both
leaders in warpgroup zero. The same leader from warp zero
still performs the global counter acquisition, arms the
single local barrier with the full expected byte count,
issues bias when needed and sends the activation slice.

* For requests two through fifteen, only blocks in
  logical rows zero and one also use the elected lane
  of warp one. It initiates the original 32 KiB weight
  multicast. Both issuers execute the same empty-slot
  wait for the same return generation. Reading the
  barrier a second time consumes no credit.
* Requests zero and one remain with warp zero alone,
  including the cold transfers of all four weight
  panels and all turns that reuse those panels. The
  activation publication, consumer credit and projection
  handoff stay with their existing owners. No moving
  columns use the extra warp.
* The transfer destinations for X and W are disjoint.
  Their completions count against the same ready phase
  as before. Each multicast includes the issuing block.
  A completing copy can precede the local expectation,
  just as a remote completion could in the control.
  The phase cannot finish without the expected arrival
  and all contributing bytes. The two leaders join the
  same warpgroup to execute the previous arithmetic.
  Neither can advance an entire generation past the
  other. The 96-thread gate, row and column masks and
  alternating generations per physical slot all remain.

## Verification

I checked that reversing the changed call, the guards
and the indentation exactly restores the control. I
used the actual routing functions, mask selection,
transfer helper and predicates in a host simulation.
Each of the 32 possible elected lanes was checked for
both routed and ordinary calls. A 32-grid regular cluster
gave 2097664 block steps, 917728 second leaders and
262176 retained steps. I varied both sender order and
warp order and verified the expected count once per
block, both W panels, the four X slices, distinct
receivers and previous return generations. Six fault
cases were caught.

In a dependency graph each second leader has a distinct
request event. Its incoming edges cover the same returns
as the first leader. Weight completions now depend on
that second event. Both layer pairs at one and eight
grids admitted topological orderings with the original
counts. The eight-grid closing graph had 108375168 events
and 190892378 edges. Thirteen injected faults on the
small graphs caused the expected count errors or cycles.
These are checks of the intended schedule. Actual
progress and performance need the H100 run.

For the transaction counter I checked all 45480 orders
of full copy completions and the single expectation for
fresh, fresh-with-bias and retained steps, treating each
copy as a distinct event. The largest positive or negative
count had magnitude 115712, within the signed range in
[NVIDIA PTX ISA Table 43](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier).
With the pending arrival count initialized to one,
both counts reached zero together only at the last event.

The complete CUDA 13.4.92 worker kept the 32 static
multicast sites in the routed closing kernel. It grew
from 3424 to 3456 instruction slots and used 161 registers
instead of 162. CUDA 12.8.93 kept 22 sites and 163
registers, growing from 3144 to 3176 slots. On each
toolchain all 54 other bodies matched byte for byte,
with zero stack and zero local storage throughout.
Additional checks passed 73101 admission cases, eight
standard digests, six activation prefixes, three extra
Rust reference cases and 512 small regression inputs.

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
