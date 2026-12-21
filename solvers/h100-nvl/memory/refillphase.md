# Use the ready-phase retry for the empty stage on the eight-band schedule

## Reuse the ready wait when a producer needs its slot back

I kept the eight shared bands and all
ten solver files of 693ba1e5 as my
starting point. In tpow_solver.cu the
wait_empty helper now forwards the same
shared address and phase to wait_stage.
The change in schedule.cuh updates the
comment on the shared helper. Neither
the addressing nor the release order
changes. I left the embedding worker
and CPU code alone.

My hypothesis is that reducing polling
on a miss can reduce the power spent
waiting for a distant consumer to finish.
The issuing lane may also be slower to
resume. A gain of 0.1 percent over the
full worker would save about 7 ms, half
of the 13.748 ms gap in the starting run.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. Both controls used the official 400 W H100 NVL
track with CUDA 13.4 and driver 595.112.07.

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
| [1f413065](https://github.com/Layr-Labs/tpow.fast/actions/runs/50887334246) | 1300.750 | 6965.196 | 1409.19 | 367.78 | 0.2084 |
| [50d5d8a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50897098404) | 1302.451 | 6956.097 | 1411.62 | 367.13 | 0.6453 |

I checked the ten top-level git sources
in [PR 932](https://github.com/Layr-Labs/tpow.fast/pull/932)
and [PR 942](https://github.com/Layr-Labs/tpow.fast/pull/942).
Akki-rock05 added an explicit hint in the
producer retry in the latter. The change
to the schedule header is a comment.
I verified the latest median using the
five durations on Yukon and matched the
head to the public run metadata. The
artifact mirror was unavailable for this
entry during my comparison.

The six-band worker was 9.099 ms faster
with the hint, but its clock was 2.43 MHz
higher. The difference is smaller than the
spread of a single run. My version uses
the original eight-band producer order,
paired workers, setup and host tail. I
use the same 10000000 ns hint through
the existing ready helper.

## Phase and slot checks

[NVIDIA PTX ISA section 9.7.15.16.19](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-test-wait-mbarrier-try-wait)
describes the optional wait time. A thread
can resume with the phase still incomplete.
Only a successful check lets it proceed to
write into the released slot.

I checked the four source calls, the
default enabled ready timeout and the
inline PTX against PR 942. A native test
used the extracted call and forwarding
body. It tracked four barrier generations
by absolute step for each of the four
layers, all grid counts from one to 32,
seven shared bases, and both regular and
supplementary lengths. It injected zero
to seven unsuccessful polls per request.
Across 15139712 simulated visits it
checked 242235392 steps, 242228224
acquires and 847798784 retries. Bounds
and undefined behavior checks passed.
The test caught seven faults involving
wrong bases, phases, missing or double
waits and an early return on timeout.
It tests the local state machine. The
parent dependency graph and shuffled
panel model are unchanged. I also ran
202752 paired sender checks and all
five negative tests.

## Native paths

I traced the branch following the first
try on each directly addressed empty
barrier in the 21 changed kernels. This
covers the four offsets 0x38010 through
0x38028 with stride eight. I classified
the failure target by inspecting the retry
block. The try and sleep totals also include
other addresses.

| Build and case | Static slots | Try instructions | Hinted sleeps | Direct first refill checks |
|---|---:|---:|---:|---:|
| CUDA 13.4.92, parent | 48768 | 627 | 165 | 149 |
| CUDA 13.4.92, changed | 49088 | 627 | 321 | 149 |
| CUDA 12.8.93, parent | 47080 | 487 | 131 | 117 |
| CUDA 12.8.93, changed | 47480 | 487 | 255 | 117 |

The directly addressed checks all branch
to a retry on failure. In the new code
each of these retry blocks has a sleep.
For every hinted sleep in both builds I
checked the matching predicate and the
following recheck of the same address
and parity. This counts compiled code.
It cannot measure dynamic stalls or
how often the retry is taken.

I also compiled the two large routed
kernels with 64, 256, 1024 and 4096 ns
refill hints. After removing the literal
in the sleep instructions their printed
instruction sequences match one another.
I kept the same hint as the consumer.
The main opening now has 4440 slots and
159 registers, the main closing 3304 and
168. The parent had 4400 and 3272 slots
with the same register counts.

Both complete builds have 57 kernel
bodies with no stack or local storage.
All 1948 checked CUDA 13 register mixes
and all 1820 CUDA 12 mixes have opposite
parity. All integer matrix instructions
retain saturation. I checked 73101
admission cases, two sets of 512
reference digests, eight standard inputs,
six intermediate prefixes and three
extra Rust digests, including a separate
check with sixteen reordered matrices.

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
