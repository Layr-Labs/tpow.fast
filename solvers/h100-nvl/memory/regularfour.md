# Specialize the four regular L2 pairs and group the middle steps by four

## One fixed role for the paired L2 worker

In the two-sweep opening the six pairs
read their assignments from the immutable
role table. Roles four and five produce
inputs in the embedding branch. Roles
zero through three use the ordinary L2
loop. The first rank in each of those
pairs owns column fourteen and the second
owns fifteen. The assignment is fixed
throughout a bundle.

On CUDA 13 I pass the existing L2 template
argument into this branch and let the
compiler discard the supplemental path
for this specialization. I keep separate
instances of the first four and last four
steps. The other eight use two passes
of four. The request, computation, slot
return and bias macros are untouched.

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
| [bc709f1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50808144283) | 1298.186 | 6978.950 | 1408.38 | 368.67 | 0.4287 |

The old profile in 8fb10cc7 placed both
the paired and the middle L2 workers
near 84.9 ms. My 1298.186 TOPS trial
bc709f1a peeled steps zero and one on
both paths. Since then the fixed-peer
release has changed the loop body of
the paired path, and the 693ba1e5 worker
has reached 1303.305 TOPS. That result
was still 13.748 ms from the cutoff
at the time of this experiment. I want
to see whether the four regular pairs
can remove a delay in the common loop
without changing the middle path.

## Compiled loop comparison

I screened ten opening variants with
CUDA 13.4.92. All used 162 registers.
I located the back edges of the tile
loop and its nested loop, duplicated the
nested instruction interval for each
remaining pass and checked that every
interval contained 128 wide matrix
instructions after expansion. These
counts include both sides of branches.
Actual paths and cycles can differ.

| Opening at eight prefetched bias pairs | Kernel slots | Expanded slots | Branch slots | Integer comparisons |
|---|---:|---:|---:|---:|
| Original | 8040 | 2490 | 148 | 120 |
| Specialization only | 8040 | 2460 | 147 | 120 |
| Two separate steps then pairs | 8272 | 2302 | 131 | 86 |
| Four separate steps then pairs | 8504 | 2276 | 130 | 81 |
| Groups of four | 8240 | 2215 | 135 | 98 |
| Four separate steps then groups of four | 8656 | 2107 | 128 | 74 |

I retained the last case for measurement.
The larger instruction footprint could
offset the reduced loop overhead.

## Coverage

I extracted the actual role selection,
metadata, issue and output expressions
and the stage sequences from the two
versions. A native test with bounds and
undefined behavior checks exercised
both CUDA version branches. It covered
all 720 assignments of the six pairs,
including both ranks, for a total of
17280 placement checks. The test also
covered every grid count from one
through 32 for the regular roles. All
5271552 visits and 84344832 steps had
the same panels, rows, columns, weight
reuse and requested byte counts.
The test caught all twelve deliberate
errors. All 202752 paired sender cases
and five negative tests passed as well.

The dependency graph and shuffled panel
model matched the parent. I checked
73101 startup cases, two sets of 512
reference digests, eight standard inputs,
six intermediate prefixes and three
additional Rust digests. The second
arithmetic check used the original
ordering of sixteen weight matrices.

The full CUDA 13.4.92 build changed only
the opening side kernel. All 57 CUDA
12.8.93 bodies matched the original.
Neither build uses stack or local storage.
All 1948 and 1820 checked multiply pairs
use opposite register parity. Every
integer tensor operation retains saturation.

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
