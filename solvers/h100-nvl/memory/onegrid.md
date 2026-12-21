# Limit the separate embedding pass to one grid on the eight-band worker

## Reduce the amount of work done separately at startup

In [PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
the first three grids get a separate embedding
pass when the startup graph is available. The
remaining full grids generate the same activations
in the concurrent opening. I shorten the separate
pass to one grid and keep 32 grids per full
bundle. This moves 25344 units of work into
the paired pipeline. The executable change is
one constant in tpow_solver.cu.

The initial pass still overlaps model setup.
My hypothesis is that some of its later
work is exposed. Each grid moves 792 MiB
through the standalone array in each direction.
The new division avoids standalone writes
and reads over 1584 MiB each. Some of these
accesses could have hit the cache. The four
embedding blocks on the concurrent path take
the extra work, so even fully avoiding those
memory transfers would not guarantee a gain.
The arithmetic, output and amount of input
remain the same.

I checked the development timings in
[Rian-T's PR 924](https://github.com/Layr-Labs/tpow.fast/pull/924).
In two four-repeat tests at full length, K32L1
was 0.007 percent ahead in 9101 and 0.043
percent behind in 9102. The earlier two-repeat
test 31010 had it ahead by 0.056 percent.
Those results are mixed. Even 0.056 percent
would save only about 3.9 ms on this parent.
The target at 1299.391 TOPS with the half
percent promotion rule is 1305.887955,
requiring about 13.748 ms. I am testing
this in isolation before combining it with
other changes.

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
| [86447364](https://github.com/Layr-Labs/tpow.fast/actions/runs/50812889267) | 1297.022 | 6985.214 | 1402.70 | 369.38 | 0.3657 |
| [3214f2d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/50882112223) | 1301.466 | 6961.359 | 1410.41 | 367.90 | 0.3247 |
| [2efe105c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50885343330) | 1300.774 | 6965.064 | 1405.95 | 368.02 | 0.1812 |
| [535b645c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50886618513) | 1298.453 | 6977.517 | 1402.09 | 368.89 | 0.4062 |
| [2337f263](https://github.com/Layr-Labs/tpow.fast/actions/runs/50888652382) | 1299.981 | 6969.312 | 1404.93 | 368.30 | 0.1928 |
| [db783c8e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50891340826) | 1298.418 | 6977.706 | 1400.07 | 368.63 | 0.4995 |

The first two runs used identical source
and differed by 17.049 ms. Any small
difference here needs cautious interpretation.
In 2efe105c, 535b645c and db783c8e I found a
one-grid start together with other changes.
In 2337f263 I checked the separate approach
of doing even the first pass online. In
86447364 the extra steady capacity came with
less measured CPU work. I kept the original
capacity and all host worker code.

## Keeping the arrays separate

A full standalone grid has 202752 rows.
The paired startup path puts precomputed
input in slot one and the result of L2
in slot zero. Each slot contains 1056 rows
of tiles of 192 by 4096 bytes. Input and
output are disjoint by construction. The
same constant controls the starting pointer
of the embedding output and both kinds of
L1 readers. The captured call uses exactly
one grid. A failure at admission keeps
the existing replay from the saved input.

In the regular part the 256 visits for
a grid use four tile rows each. The extra
visit handles rows 1052 through 1055.
The supplemental pair covers 28 rows
starting at 1024, taking eight visits per
row with two columns per visit. This gives
257 regular and 224 supplemental visits.
The four smaller regular pairs get the
same extra visit as the main and middle
groups. The outputs of L2 occupy exactly
the corresponding coordinates in slot zero.
The count, transfers and row mapping of
the following online bundles are unchanged.

## Before timing

I extracted the reads, outputs, slot
selection and bundle address expressions.
The bounds and undefined behavior checks
covered 16896 input and 16896 output tiles,
574464 panel addresses and all 65537
possible suffix lengths on a full trial.
I tested 381137 schedules in all, including
requests ending at the upper boundary of
the unit domain. The model saw 219086
separate starts and 6893827 later or
ordinary launches. I injected ten changes
to the offsets, supplemental rows, last
visit, slot, range and deferred work.
It caught all ten.

I separately adapted the event model for
the prefilled activation path. It uses
fixed suppliers in the low two rows,
publishes the previous result at step two
and checks the next page at step thirteen.
I counted every publication and return
and checked for cycles at both widths.

| Prefilled grids | Events | Edges | Publications | Returns | Checked reuse paths |
|---:|---:|---:|---:|---:|---:|
| 1 | 13161984 | 22653904 | 49512 | 16504 | 49116 |
| 3 | 39114240 | 67938768 | 148200 | 49400 | 147804 |

Both graphs completed with the expected
counts. A delayed signal and an opposing
dependency produced cycles. A dropped
credit and a duplicated one produced
count errors. The paired transfer test
covered 202752 threads and detected five
faults. The admission checks passed
73101 cases.

On both CUDA 13.4.92 and 12.8.93, 55
of 57 kernels matched the parent byte
for byte. The only changes were in the
two prefilled readers. At 13.4 the
paired reader still uses 160 registers
and 3208 slots, and the large reader
159 registers and 1824 slots. At 12.8
the pair uses 164 registers and 3264
slots, eight fewer slots. The large
reader stays at 161 and 1872. Neither
toolkit reports a stack or local bytes.
The 1948 and 1820 checked register pairs
retain opposite parity and the integer
tensor operations keep saturation.

The two separate CPU calculations matched
512 reference digests each, eight standard
inputs, six intermediate prefixes and three
additional Rust results. The second used
pooled channel ordering on sixteen matrices.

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
