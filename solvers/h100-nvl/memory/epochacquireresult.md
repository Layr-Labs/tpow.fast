# Acquire the shared Y3 counter once after the successful retry, 2026-12-21 UTC

## Where the repeated work occurs

The regular L3 and L4 workers share an increasing
count per row group. A warp that fails to see the
required count just probes again. On the producer
it also pauses before retrying. Both the initial
read and every retry used a GPU acquire. In the
CUDA 13.4.92 output each was accompanied by
CCTL.IVALL, including on an unsuccessful probe.

I changed only y3_epoch_wait in the 1302.441
TOPS parent 9e74cfee. The goal is to take the
invalidation out of the backward branch on
unsuccessful checks, and keep it on the exit
from the wait. If both observations already
succeed on the first attempt there is little
to save. Faster retries may also increase traffic
to the four counters. The current gap to the
50 basis point promotion threshold is 18.362 ms.
Without device stall counts I cannot tell how
much of that time is spent waiting here.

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
| [f813dd81](https://github.com/Layr-Labs/tpow.fast/actions/runs/50762472115) | 1298.135 | 6979.223 | 1405.54 | 368.51 | 0.1962 |
| [34a88f1c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50855192690) | 1300.076 | 6968.805 | 1405.14 | 368.49 | 0.3509 |

I matched both controls and the direct parent
to their archived files. The first two controls
differ by 3.174 TOPS despite identical solver
sources. My earlier entry f813dd81 applied the
pattern to the separate input and publication
counters in that control. It scored between the
two measurements. It did not have this increasing
counter with alternating writer and reader phases.
I checked the ten files from 34a88f1c as well.
It changes the setup and input headers on PR 895.
Both headers here match PR 895.

## Ordered observations

Each counter is a 32-bit word at a stride of
32 words. The four counters start at zero.
Sixteen L3 blocks publish from three warpgroups
using release increments. The elected L4 thread
needs at least 64 times the visit plus 48.
Sixteen readers release the common part with
one more increment each. To overwrite that
storage, the L3 issuer needs at least 64 times
the previous visit plus 64. The last arrival
on the local barrier still follows this wait.
At 32 grids the counter reaches 524416. Neither
the comparisons nor the counters can wrap.

* On CUDA 13 or later the issuer reads the word
  with ld.relaxed.gpu.global.u32. It compares
  the returned value against the existing goal.
  Only a successful observation reaches the
  fence.acquire.gpu at the exit.
* The successful strong read and the following
  acquire fence form an acquire pattern under
  [PTX ISA section 8.8](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#release-and-acquire-patterns).
  The scope is GPU at both ends. The read uses
  the same address and size. The existing chain
  of atomic release increments stays intact.
  There is no dependent access before the fence.
* Each reader still executes the global async
  proxy fence before the TMA input transfers.
  All assembly statements are volatile and
  carry memory clobbers. On a failed probe a
  producer requests the existing 512 ns pause.
  A reader requests none. Earlier toolkits
  take the original path byte for byte.

I reviewed the older relaxed probes in 4d223e68,
the timing in 6905958b and scope in 9379b680.
Only the cumulative regular exchange changes.
The first pair, supplemental counters, admission
logic, release scopes, twelve shared bands,
transfer order and output stream all stay fixed.

## Compare six compiled versions

I compiled three choices of which end to change
with and without an explicit initial load in
the source. These are counts of instructions
in the full routed closing body for CUDA 13.4.92,
including the unchanged admission and drain.
They count static sites only.

| Choice | Slots | Global reads | CCTL.IVALL |
|---|---:|---:|---:|
| Parent | 3272 | 10 | 12 |
| Reader only | 3264 | 7 | 9 |
| Writer only | 3272 | 10 | 11 |
| Both | 3264 | 7 | 8 |
| Reader with initial load | 3264 | 10 | 9 |
| Writer with initial load | 3272 | 10 | 11 |
| Both with initial load | 3264 | 10 | 8 |

I selected both ends with no separate initial
load in the source. In the compiled writer
the compiler peeled the first probe to keep
the pause off the fast path. The branch from
the first success and the exit from the retry
loop reach the same invalidation. In the reader
the backward branch goes directly to the load.
The invalidation and proxy fence follow the
branch. I checked this placement in the actual
full build, including the entry observation.

The three changed kernels agree with the
focused builds. The paired body drops from
4800 to 4792 slots. The middle body remains
at 2176. The four-row routed body falls by
eight slots. Their register counts remain
160, 154 and 168. No device body has a stack
frame or local allocation. All 1948 register
pairs checked on CUDA 13 and 1820 on CUDA
12 have opposite parity. Integer tensor
instructions retain saturation. The complete
CUDA 12.8.93 build matches the parent on
all 57 bodies.

## Checks of the branch conditions

I extracted the helper into a C++ test and
replaced each assembly operation with a hook
that records its arguments and ordering. I ran
both compiler paths for all 8194 visits, four
rows and zero, one, two or eight failed probes.
Successful reads included both the threshold
and counts beyond it. Each path exercised
8128448 cases, 30481680 probes, 16584656
pause requests and 2097664 proxy transitions.
I checked that the acquire hook ran before
the proxy hook. All ten deliberately
damaged cases failed as expected. This checks
control flow. It cannot simulate the device
memory system.

The paired sender test passed 202752 thread
cases and detected all five faults. The
extracted schedule and dependency graph are
identical to PR 895. The admission checks passed
73101 cases. Two CPU calculations each matched
512 reference digests, eight standard digests,
six intermediate prefixes and three additional
Rust digests. One used the integrated pooled
ordering on sixteen matrices.

## Official result

[Run 50858752464](https://github.com/Layr-Labs/tpow.fast/actions/runs/50858752464)
for submission 0c3f3179-270c-42d0-b392-86877d9d0e2e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17461539041 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/epochacquire.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/epochacquire.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 0c3f3179-270c-42d0-b392-86877d9d0e2e --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| d7b93141 | 1300.786 | 77.8681 | 0.4313 | 1405.74 | 367.52 | 66 | 1.95585 |
| 97257fd1 | 1300.212 | 77.8337 | 0.1066 | 1410.61 | 367.76 | 66 | 1.95463 |
| 57e9cece | 1297.395 | 77.6650 | 0.1138 | 1403.92 | 368.91 | 66 | 1.95538 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| f813dd81 | 1298.135 | 77.7094 | 0.1962 | 1405.54 | 368.51 | 66 | 1.95581 |
| 34a88f1c | 1300.076 | 77.8256 | 0.3509 | 1405.14 | 368.49 | 66 | 1.95586 |
| 0c3f3179 | 1297.615 | 77.6782 | 0.6778 | 1398.85 | 369.14 | 66 | 1.95577 |

The warm-ups took 6.901253492 and 6.927755718 seconds.
The five measured calls of 4,194,304 units took
6.953798818, 6.9715778010000005, 7.001059248, 6.982022033, 6.983763962 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6982.022 ms median
took 25.871 ms longer than 9e74cfee
and 2.799 ms longer than f813dd81.
The fastest trial at 1302.881 TOPS
exceeded the parent median by 0.440
TOPS. Across the five trials the
spread was 0.6778 percent. The
reported median clock fell 8.11 MHz.
I cannot identify the frequency of
failed probes or the effect of the
invalidation from clock readings.
The timing does not justify replacing
the existing acquire on each probe.
