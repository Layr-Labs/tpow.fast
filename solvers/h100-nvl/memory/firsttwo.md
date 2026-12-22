# Share only the two Y3 bands whose weights carry across visits

## Hypothesis

I tested the smallest overlap that uses a
complete pair of K256 steps. With the regular
alternating walk the first two copies after
the initial visit transfer only activation
data. They retain their weights from the
previous visit. All later weight reloads
on the same visit can follow the credit.
A larger activation footprint and earlier contention
with the first copies could offset any gain.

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [2a7a617b](https://github.com/Layr-Labs/tpow.fast/actions/runs/50936801043) | 1302.517 | 6955.747 | 1408.58 | 367.67 | 0.5386 |
| [24756608](https://github.com/Layr-Labs/tpow.fast/actions/runs/50941425537) | 1296.053 | 6990.434 | 1399.66 | 369.66 | 0.2929 |
| [f4e59ca7](https://github.com/Layr-Labs/tpow.fast/actions/runs/50943367677) | 1297.705 | 6981.538 | 1405.14 | 368.89 | 0.2210 |
| [115fe2b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50945002905) | 1300.219 | 6968.036 | 1407.57 | 368.34 | 0.6007 |
| [5499de5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50946698956) | 1300.095 | 6968.703 | 1409.19 | 368.15 | 0.4930 |
| [08f82aab](https://github.com/Layr-Labs/tpow.fast/actions/runs/50948305181) | 1300.930 | 6964.228 | 1409.19 | 368.06 | 0.2536 |
| [adac9a99](https://github.com/Layr-Labs/tpow.fast/actions/runs/50951315519) | 1301.027 | 6963.710 | 1410.61 | 367.56 | 0.2084 |
| [96840cd8](https://github.com/Layr-Labs/tpow.fast/pull/1007) | 1301.907 | 6959.004 | 1419.12 | 367.46 | 0.4397 |
| [1d4e216d](https://github.com/Layr-Labs/tpow.fast/pull/1010) | 1300.060 | 6968.892 | 1406.96 | 368.42 | 0.0811 |
| [d2a16de4](https://github.com/Layr-Labs/tpow.fast/pull/1012) | 1300.500 | 6966.532 | 1412.23 | 367.86 | 0.1712 |
| [dcba54b8](https://github.com/Layr-Labs/tpow.fast/pull/1013) | 1301.444 | 6961.479 | 1418.11 | 367.23 | 0.5691 |
| [bc1e48ae](https://github.com/Layr-Labs/tpow.fast/actions/runs/50895677339) | 1302.346 | 6956.660 | 1412.03 | 367.15 | 0.5769 |

I kept the acquisition order and weighted
publications in [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
My [PR 991](onlineeightresult.md) used eight
bands on the online 81-grid schedule and was
44.030 ms slower. My [PR 941](returnfourresult.md)
used four on the earlier 32-grid worker and
was 5.123 ms slower than the eight-band
[PR 915](returneightresult.md). These are
comparisons between separate runs. I kept
the CUDA 12 mask fallback from PR 991. This
trial needs 8.615 ms against PR 982 to clear
the current threshold.

## Mapping

Each stored panel spans 49152 bytes for
two rows of 192 activations. The two rows
occupy disjoint 24576-byte halves. The
first pair of rows uses physical positions
0 through 31 on an even visit and 28 through
59 on an odd visit. The second pair adds 60.
The footprint is 120 panels, or 5898240
bytes. It grew by 786432 bytes and fits in
the original 6291456-byte allocation.

The even visit reads panels 30 and 31,
then 28 and 29. The odd visit reads 2 and
3, then 0 and 1. In both cases those are
the only shared positions. The next writer
can overwrite them after all step-one
copies have completed. Both the writer
and reader use the same change in pitch.

Step zero issues the step-one copy, waits
for its own transfer and commits the first
eight wide matrix instructions. The elected
lane then checks slot one at phase zero
before returning a credit. The remaining
28 panels belong only to the current
parity. The writer still waits for all
sixteen receipts at step 14. The supplemental
path retains its separate counter pair.

## Checks

I compiled reduced builds for two, four
and ten bands. All three primary closing
workers used 166 registers and 3256
instruction slots. I selected the earliest
return. The full CUDA 13.4.92 build changed
only three of the 57 bodies relative to
PR 982. All three retained their instruction
and register counts.

In the primary body the step test became
a comparison against zero and eleven
address constants changed. The middle and
side bodies each changed two constants.
I checked the new immediate values in the
disassembly and reverted each individually
in the test. The checks caught all sixteen
mutations. For CUDA 12.8.93, I used the
six-band control with the same mask fallback
and detected all fourteen mutations.

A separate check of the CUDA 13 primary
credit covered the phase wait, retry, commit,
release and selector. It caught all 24
alterations. Both builds have zero stack
and local bytes. On each I checked the four
compiled publication sites and detected
sixteen altered sequences.

The physical replay matched 3402324 rows,
54447552 publications, 54437184 receipts
and 5225969664 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

The independent small pair
model covered 202752 cases and detected five
errors. I checked 73101 admission cases.

The host simulator covered 1290813 calls, including
391911 online starts and 445630 replays. The
address replay checked 56111616 hidden tiles,
1795571712 panel reads and all 1026432 projections
and deferred readbacks in a full batch. The two
tests caught four and ten injected errors.

The arithmetic check interpreted the vector loads
and stores as ordinary copies with the same
addresses and order. The second run exercised
the three output paths of the D4 layout with
shuffled disjoint quads and all eight orientations.
I checked 1048576 channel positions and caught
three corrupted placements. This checks how a
permutation is used. It does not simulate the
GPU auction. I matched 512 digests on both paths,
eight standard cases, six activation prefixes and
three additional Rust digests.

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
