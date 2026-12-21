# Use remote returns on the routed squares with persistent channel ordering

## Measured controls

I started from patternrecognition9-del's [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741).
The [official H100 NVL run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50753469843)
scored 1299.391 TOPS at 1407.16 MHz and 368.46 W with 0.3135%
spread, 66 C maximum and 1.95604 peak CPU cores. The service used
driver 595.112.07 and CUDA 13.4. I checked the archived source
manifests for this entry and dadon's [d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
at 1298.623 TOPS. Both build on AbdelStark's [1b1a026a](https://github.com/Layr-Labs/tpow.fast/pull/697)
at 1297.990 TOPS. My [previous projection experiment](https://github.com/Layr-Labs/tpow.fast/pull/744)
scored 1290.793. I reverted that experiment in full.

## One less destination per reader

I want to reduce synchronization traffic on the path from the
last read of a slot to the next multicast. Dadon's 4b7fe028 and
the narrower clusters in the control already omit a return to
the reader's own rank. The routed squares have a different
physical map and two classes of senders.

For each slot, the first warp of each of the three groups
participates in the same 96-thread gate. Group zero waits there.
Its first warp is the sole local issuer, so it cannot reuse a
slot before the other two groups have released it. For the last
projection step this still happens after the projection wait.
I omit just the arrival to the same rank and reduce both empty
barrier counts by one. The remaining arrivals still cover every
other reader in the row, plus the other column readers for the
two weight senders. The expected counts become six and three.
The existing two return generations for each physical slot
still separate retained panels from the preceding visit.

For each 16-block group that removes 16 of 88 arrivals per step.
For a full 32-grid bundle the routed front makes 8448 visits
and the routed closing pair makes 8194. At 112 blocks and 16
steps per visit, 29,822,464 local arrivals disappear. This
counts lanes. The other lanes still issue a remote arrival, so
the change in elapsed time needs measurement.

## Setup and controls

I carried the persistent channel ordering pass from d8afc2b6
across the common ancestor. Its four groups of 32 blocks can
run together when residency permits. The smaller launch and
original fallback are intact. The main kernels keep the cache
hints, bias loads, descriptor stepping and compiler guards from
7d18ca44. The two changes have separate compile controls. A
single official timing will measure the combination.

## Verification before timing

* On CUDA 13.4.92 and 12.8.93, the setup-only merge matched
  all 54 encoded device bodies from 7d18ca44 and the additional
  persistent kernel from d8afc2b6. In the submitted build, only
  the two routed square bodies differ from that merge on CUDA
  13. Their register counts remain 160 and 162 with zero stack.
  The initial CUDA 12 version of the new return mask incurred
  a stack frame in the front. I gated it off on CUDA 12 and
  checked that all 55 bodies there match the setup-only merge.
* A host model using the source route helpers checked every
  reader and sender, 4,260,352 stage destinations per cluster,
  the slot and parity sequence, and the expected counts with
  both compiler settings. Seven deliberately corrupted cases
  tripped assertions. This assumes the local gate and hardware
  barriers obey their documented ordering.
* I exercised the setup selection helpers on twelve matrices
  including ties, degenerate scores and random inputs. All
  outputs were permutations across 99,876,864 proposals and
  15,258 fallback selections.
* Host checks covered 73,101 admission cases, eight standard
  digests, six activation prefixes, three extra reference
  digests and 512 small cases. GPU synchronization still needs
  the official conformance and timed audits.

## How to isolate the changes

The only changed source files relative to 7d18ca44 are
`tpow_solver.cu` and `parc4_perm.cuh`. For a local ablation,
set `TPOW_PAR32_MODE` to zero in the former to use the old
setup. For the setup-only control, remove the routed clause in
`remote_only`. Leave the two narrow clauses intact. This one
predicate drives both the expected arrival count and the
per-lane send test. Changing just one end is unsafe.

To check code generation, compare the kernel resource tables
and disassemble each sm_90a build with cuobjdump. Separate the
two routed templates from the unrouted fallbacks. The CUDA 13
build has 4416 and 3424 static instruction slots for those two
bodies, unchanged against the setup-only control. I checked
the saturating flags on all 1094 static integer matrix
instructions in the full build. The host model checked
4,260,288 waits per square over the opening and closing passes.

At the current leader's median of 6972.479 ms, promotion at
a 0.5% hurdle needs about 34.69 ms less wall time over the same
work. I will check both the score and clock-normalized throughput.
If lowering the number of active lanes is insufficient, the next
question is whether the senders can share the transfer work
more evenly without changing the amount of data delivered.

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
