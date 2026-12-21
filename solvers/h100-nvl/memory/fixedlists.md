# Isolate PR 943 channel ordering on the eight-band worker with separate refresh storage

## Separate setup from the pipeline

I integrated the ordering algorithm of
[dadon's PR 943](https://github.com/Layr-Labs/tpow.fast/pull/943)
with the eight-band [PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
worker. These two medians differed by
only 0.043 TOPS. The workers differ in
startup, host scheduling, remote returns
and the activation ring too. I held those
parts at PR 915 to measure the effect
of the three setup kernels. I also gave
the refreshed costs a separate address
range inside existing scratch space.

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
| [46d2683e](https://github.com/Layr-Labs/tpow.fast/pull/943) | 1303.262 | 6951.767 | 1416.08 | 367.14 | 0.4861 |
| [96c1e59e](https://github.com/Layr-Labs/tpow.fast/pull/930) | 1301.104 | 6963.298 | 1407.16 | 367.89 | 0.0739 |
| [32fa4c1f](https://github.com/Layr-Labs/tpow.fast/pull/951) | 1300.774 | 6965.068 | 1409.80 | 367.73 | 0.2963 |

## Channel order

The distance preparation from PR 943
emits both triangles of the distance
matrix and a compact list of neighbors
for each row. I kept its 32 paths and
weights 32, 32, 32, 32 for the four
edges of a group. The two connections
between groups cost eight and three.
The coefficient for the scarcity cost
is 48. A warp considers 128 representatives,
one each from 128 sets of 32. It excludes
the diagonal even when the off-diagonal
distances all clip to the same value.
For the closing edge the candidate list
includes representatives from the other
endpoint too.

I verified that each packed representative
contains an eight-bit distance and five
position bits. The lane and the index
within the vector provide the remaining
seven bits of the original channel ID.
I checked the decoding against minima in
the original rows and checked the shared
pair and half-word used to get the score.
When multiple paths want the same output
the original auction resolves conflicts.
It fills any remaining positions with
the repair step. The sorted output of
each layer must contain every channel
zero through 4095 exactly once.

## Storage

The setup kernel reads the initial
costs through the read-only load path.
I keep that allocation unchanged until
the end of this kernel. Updates at steps
8, 16 and 24 now use the compact-count
array, which is otherwise idle during
this mode. Each layer has 4096 bytes
of its own. The offset is 16384 bytes
from the initial array. I checked the
length and vector alignment at compile
time. The existing per-layer barrier
separates writes of the new values from
the vector reads. The proposal arrays
and publication area use 12800 distinct
32-bit words below index 13056 relative
to the aligned synchronization area.
The nearest lists occupy a separate
four MiB array as in PR 943.

## Model and tests

I modeled both the representative
selection and the full auction. In
sixteen 4096 by 4096 distance matrices
I counted 524275 valid proposals,
35 repair steps, 262 repaired chains
and 37 serial assignments. I also ran
twelve stress patterns including equal
distances at both clipping endpoints.
All 28 permutations were complete. Five
deliberate errors in the channel,
destination, cost and repair checks
were detected. I separately verified
the layout of 268435456 distance stores
and 276824064 staged bytes. That test
detected five further errors.

For a second comparison I estimated
the weighted savings using the six
coefficients from [the measured power model](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md)
in section 9. I multiplied the six
mean distance reductions by 32.37,
29.60, 31.56, 22.68, 36.68 and 8.57,
then divided their sum by 16384.

| Setup | Estimated W saved | Matrices |
|---|---:|---:|
| 96c1e59e | 1.93646 | 16 |
| 32fa4c1f | 2.22053 | 16 |
| These lists | 2.21904 | 16 |

The estimate improved on 96c1e59e
on all sixteen inputs. The mean is
essentially tied with 32fa4c1f. I
compared twelve cost choices on the
first eight matrices. The highest
mean was only 0.02018 W above the
original setting. I kept the original
weights. The model omits setup runtime
and synchronization. The different
search cost and the timed result
matter more than this small estimate.

## Native comparison

I compiled the archived control, the
pipeline parent and the candidate on
both toolkits. All 54 bodies outside
setup match PR 915 byte for byte. The
distance and list kernels match PR 943.
In the remaining kernel exactly two
stores and one load change offset by
0x4000 in both toolkits.

| Setup kernel | CUDA 13.4.92 registers | Slots | CUDA 12.8.93 registers | Slots |
|---|---:|---:|---:|---:|
| Distance | 126 | 1032 | 126 | 1024 |
| List | 35 | 400 | 34 | 392 |
| Persistent order | 54 | 5800 | 53 | 5672 |

The persistent kernel has 28672 shared
bytes in the resource report. Both
builds have zero frame bytes and retain
saturating tensor instructions with
1948 and 1820 opposite-parity multiply
pairs. The paired transfer test covered
202752 threads and caught five faults.
The admission test passed 73101 cases.
The pipeline event graph and panel
checks match the earlier verified source.

Two CPU reference calculations each
matched 512 digests, eight standard
inputs, six intermediate prefixes
and three Rust digests. The second
used the sixteen modeled permutations.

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
