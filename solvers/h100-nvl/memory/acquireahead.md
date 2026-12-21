# Start the next L4 publication read before checking the last K transfer

## Separate two waits

I compared the last two matrix groups
in [my PR 958](https://github.com/Layr-Labs/tpow.fast/pull/958)
with [PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915).
Specializing the first transfer shortened
the native code but scored 1298.969 TOPS,
23.205 ms behind PR 915. The clock was
10.74 MHz lower. I kept that form here
because the early probes in the original
worker ran out of registers.

The elected lane in the first warp
has to observe the last transfer for
the current visit and the publication
for the next one. Both may be slow. I
issue the first acquire load, check
the shared transfer, then inspect the
value returned by the load. My aim is
to hide some of the first load latency
on visits where the transfer is still
pending. A failed early observation
costs a fresh load, so a net loss is
possible.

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
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [8438cf78](https://github.com/Layr-Labs/tpow.fast/pull/958) | 1298.969 | 6974.742 | 1402.91 | 368.53 | 0.9876 |

## Dependencies

This changes only the routed sixteen-block
closing kernel on CUDA 13 or later. The
load follows the commit for step fourteen,
by which point the last transfer was
already requested. The ready check still
uses slot one and phase one. The load
uses the same row counter and device
acquire semantics as the retry. A result
below 64 times the next visit plus 48
cannot authorize a new request. For each
retry the same test applies. A successful
observation still leads to the global
async proxy fence after the ready check.
On the final visit the elected lane only
checks readiness. Other participants
retain their waits, and the step six
release, supplemental path and phase
calculation are unchanged.

## Native code

I inspected the complete 13.4.92 binary.
In zero-based slots, 2460 is the first
strong GPU load, 2461 the invalidation,
2462 the phase check, 2467 the threshold
test and 2469 the retry. The async fence
is at 2474. This verifies instruction
order. It cannot establish how much work
the hardware actually overlaps.

| Kernel form | Slots | Registers | Interval slots | Interval branches |
|---|---:|---:|---:|---:|
| 693ba1e5 | 3272 | 168 | 127 | 19 |
| 8438cf78 | 3240 | 168 | 91 | 13 |
| Early sample | 3248 | 168 | 98 | 15 |

The interval excludes the last wide
matrix instruction at step fourteen and
the first one at step fifteen. Relative
to 693ba1e5, 55 of 57 bodies match on
CUDA 13.4.92. All 57 match on 12.8.93.
Both builds have zero frame bytes, with
1948 and 1820 opposite-parity multiply
pairs and saturation intact.

## Verification

I compared the unchanged source against
8438cf78 and compiled the new fragment
as a host test with bounds and undefined
behavior checks. Mock loads delivered
zero through six observations below the
goal before a success. The test checked
four row counters, zero through 32 grids,
the final visit, wait arguments, retry
counts and the location of the fence.

| Cases | Loads | Successful paths | Retries | Faults detected |
|---:|---:|---:|---:|---:|
| 3786496 | 15142400 | 3785600 | 11356800 | 9 of 9 |

The faulty variants changed the epoch,
threshold, retry, presence of the wait,
slot, phase, final-visit guard, row or
fence. The resolved blocking graph and
panel model match the tested versions
from 693ba1e5 byte for byte. The first
read does not wait for a particular
value before checking the transfer.
The paired return test passed 202752
thread cases with five faults detected.
The host admission test passed 73101
cases. Two reference calculations each
matched 512 digests, eight standard
inputs, six intermediate prefixes and
three Rust digests. The second used the
pooled order on sixteen matrices.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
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
