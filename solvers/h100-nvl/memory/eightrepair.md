# Return eight shared bands on the 16-path setup from PR 919

## Change the prefix on a verified second base

I kept nine solver files from dadon’s
[PR 919](https://github.com/Layr-Labs/tpow.fast/pull/919).
The tenth is schedule.cuh from my
[PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915).
I verified both full sets of ten from
their manifests. The result changes
only the number of shared bands and
the corresponding prefix on PR 919.
The setup, host work split, input
producer, ordering and projection code
come directly from that public run.

The two original medians were 1303.541
and 1303.305 TOPS. At the current
1299.391 leaderboard mark, promotion
requires 1305.887955 TOPS. The faster
median needs another 12.493 ms saved.
My hypothesis is that returning the
shared subset earlier could reduce
the time that the L3 producers wait
for the previous use to finish.
The earlier experiment on 9e74cfee
reduced the median by only 4.614 ms.
An additional benefit would be needed
here even if that were repeatable.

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
| [e05889ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50864524328) | 1299.197 | 6973.518 | 1402.30 | 367.83 | 0.9005 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [c0ffb242](https://github.com/Layr-Labs/tpow.fast/actions/runs/50880445064) | 1298.399 | 6977.804 | 1405.54 | 368.23 | 0.6444 |
| [4524673a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50883348953) | 1299.899 | 6969.752 | 1405.74 | 368.09 | 0.0990 |

The last two controls use other
eight-block return maps on 693ba1e5.
I checked the measurements of both.
The faster one finished 18.214 ms
behind that parent. Here I kept
the middle path of PR 919 intact.

## Address and lifetime checks

The original twelve-band layout uses
3.75 MiB. The eight-band layout uses
4.5 MiB of the same allocation. On
even visits the sixteen high panels
are shared with the sixteen low panels
of the next visit. The other sixteen
are exclusive to the corresponding
parity. L4 finishes reading shared
data in its first eight requests.
The elected issuer observes receipt of
step seven, phase one on slot one,
after committing step six. Only then
can it post the previous reader credit.
This is the same phase as step eleven
in the parent. The independent wait
for step fifteen remains in place.

Each of the sixteen consumers per row
returns once. The forty-eight producer
posts of the following visit cannot
begin before all sixteen have returned.
I checked the shuffled transfer model,
the dependency graph and the paired
sender against my previous eight-band
worker. They use the same graph and
panel test sources. The largest graph
has 429361152 nodes in the opening and
415472640 in the closing. The original
checks detected all fifteen graph faults.
I reran the panel model and checked
202752 paired thread cases including
five detected faults.

## Verification of the setup

I downloaded the archived run of
[262ec355](https://github.com/Layr-Labs/tpow.fast/pull/919),
checked its hash, matched all ten top-level
files and the binary hash to the manifest
and provenance, and recalculated all five
measured results from work count and time.
The 6950.283 ms median is 23.235 ms less
than PR 914. The two versions were measured
9.93 MHz apart and have different work
in setup. That pair does not isolate a
cause for the improvement. The 1.254 ms
gap from my 693ba1e5 is even smaller than
the 17.049 ms separation of the two runs
of identical control code.

I built the exact ten files of 262ec355
as a control on both toolkits. I also
checked the transposed writes of its
binary matrix multiplication kernel
using the extracted address and store
expressions. Sixteen 4096 by 4096 distance
matrices from four sets of input weights
gave 268435456 output bytes. I used the
distances and population parity to
reconstruct inputs to the store code.
All bytes were covered once at the
right value. Five fault cases failed
as intended.

I modeled the 16 paths for each chain,
including the top four candidates for
each expansion, the final edge with
coefficient four, the two thresholds
at 105 and 125, and the repair of
collisions in one block. The test
includes the two closing links to the
first group of four. I checked 24903680
expansion and repair scores using the
actual source expressions. All sixteen
permutations were complete. Twelve
additional synthetic matrices covered
ties, extremes and fallback. The model
caught five separate faults involving
indices, scores and missing assignments.

| Setup on the same sixteen matrices | Mean weighted bit saving | Six-term power estimate in W |
|---|---:|---:|
| Eight paths in 693ba1e5 | 210.902 | 1.84890 |
| Sixteen paths in 262ec355 | 211.620 | 1.93646 |

The first estimate uses the original
233 total weight. The second uses the
six coefficients in section 9 of the
[power study](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md).
The predictions cannot establish a
power or throughput gain on the runner.
They help check the implementation
independently of the official timing.

## Native comparison

| Toolkit | Identical kernels | Bytes changed in L34 for two, eight and sixteen blocks |
|---|---:|---|
| CUDA 13.4.92 | 54 of 57 | 2, 3, 12 |
| CUDA 12.8.93 | 54 of 57 | 2, 3, 10 |

I compared the encoded instructions and
resource counts against both parents.
Every changed closing kernel matches
the eight-band version byte for byte.
Both compilers show zero frame and local
allocation. Every integer tensor instruction
retains saturation. The register pairs
of all 1948 and 1820 checked multiplies
use opposite parity.

The startup model passed 73101 cases.
I verified two sets of 512 reference
digests. The second used the modeled
permutations above. Eight standard inputs,
six intermediate prefixes and three
additional Rust digests also matched.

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
