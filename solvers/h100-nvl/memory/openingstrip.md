# Return the shared half of the opening strip with independent visit counters

## What changed

I changed the online path from the
first to the second hidden layer of
[PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915).
The two adjacent visits can use the
same 1.5 MiB after the reader finishes
its first eight K256 transfers. The
hypothesis is that the smaller set of
dirty lines can reduce evictions. The
number of reads and writes stays the
same. The writer also has to wait for
the preceding visit one turn sooner.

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
| [efc9d94c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50814000260) | 1297.716 | 6981.477 | 1404.12 | 368.63 | 0.2695 |

In my earlier [opening test](sharedopeningresult.md)
the credit followed the step seven
matrix commit and a single cumulative
counter combined publication and
return. That entry lost 15.579 ms
to 8f1f10ea. I also measured only
1298.865 TOPS for [separate cumulative
page counters](evencountersresult.md)
with the full data pages. Here I use
the original separate arrays indexed
by row and visit from 693ba1e5.

Dadon reported 1292.159 TOPS on
[PR 848](https://github.com/Layr-Labs/tpow.fast/pull/848)
with two 3.75 MiB rings. The follow-up
4ac7cb6a restored full opening pages
and measured 1298.799 TOPS. That result
suggests testing an earlier release
with less overlap. My current control
needs a 13.748 ms reduction to reach
the 1305.887955 TOPS gate. The first
two runs in the table have identical
solver sources and differ by 3.174
TOPS, so a small change in either
direction is hard to interpret.

## Physical order

The four groups of 192 rows are arranged
in pairs. A panel spans 384 rows of 128
bytes. Within a pair, an even visit starts
at panel 16 and an odd visit at zero. The
next pair starts 48 panels later. The
existing tile offset already adds 32
panels per pair. The extra shift adds
16 per pair and 16 on even visits.

The K256 index for transfer t is t on
even visits and t XOR 14 on odd visits.
The first eight transfers use physical
panels 16 through 31 in both cases.
The second half uses panels 32 through
47 on even visits and 0 through 15 on
odd visits. This puts a complete new
output outside the unfinished reads.
Only 96 panels are touched, exactly
4718592 bytes. The allocation remains
large enough for the prefilled case.

## Publication and return

Each regular writer contributes three
releases after storing its output. The
reader waits for all 48 contributions
in its row. At step six the elected
reader has acquired the first seven
bands. It waits for the step seven
transfer on slot one, phase one, then
releases one credit to the matching
visit. The common data now resides in
shared memory, where the normal slot
barriers protect the matrix operations.
The step fourteen wait for the final
transfer is still present.

Each writer checks all sixteen returns
at step thirteen for the preceding
visit before it can store its output.
There is no check on visit zero. A
reader reaching the next visit has
already waited for the previous final
transfer. This also protects the private
half before reuse two visits later.
The paired reader, middle cluster and
main clusters use the same release
point. The prefilled schedule still
waits for the visit two turns back.
Both input sweeps and the entire
closing exchange retain their controls.

## Checks

I compiled the candidate helper and
schedule into an independent address
test. I tagged 207618048 writes at
128-byte granularity, starting each
following visit as soon as the common
bands were read. Both slice widths
saw the expected tags in 415236096
reads across 8448 visits. There were
103796736 adjacent replacements.
All eight faults were detected,
including an early credit and a
missing second panel.

The opening graph at 32 grids included
429361152 events and 734129456 edges.
The closing graph had 415472640 events
and 727808346 edges. Both finished
without cycles or mismatches at one,
eight and 32 grids. The one-grid
negative suite detected all eighteen
faults. The paired return test covered
202752 threads and caught five faulty
versions. The admission test checked
73101 inputs.

I compared both CUDA images against
the PR 915 build. Only three online
opening kernels changed in each.
In CUDA 13.4.92, the 4 by 4, 4 by 2
and paired kernels use 162, 156 and
162 registers. Their sizes in native
instructions are 4400, 1672 and 8088.
In CUDA 12.8.93 they use 168, 157 and
162 registers and 3448, 1680 and 8584
instructions. Both images have zero
stack and local bytes. All 1948 and
1820 inspected multiply pairs use
opposite register parity.

Two CPU reference checks each matched
eight standard digests, six intermediate
prefixes, three Rust digests and 512
small test digests. The second included
the selected channel permutations.
The models and compiler checks cannot
establish hardware timing or progress.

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
