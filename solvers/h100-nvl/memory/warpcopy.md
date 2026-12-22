# Copy the starting word into groups of four registers after projection

## Hypothesis

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
It takes 128 starting words per lane to initialize
the next hidden product. In the regular closing
block each warp already has the sixteen words per
lane of the completed projection. I reuse adjacent
pairs as the left operand in a 16 by 8 by 16 signed
integer warp operation. With zero on the right and
four equal accumulator inputs, the instruction
writes four copies of the input word per lane.

Eight operations can replace 32 scalar moves per
lane. The goal is to reduce instruction issue time
during the sixteen global reductions. This adds
eight short operations per warp to a heavily used
matrix pipeline and could easily cost more than
the issue time it saves. There is no change in
useful work. The original control needs a further
8.615 ms to cross the current promotion threshold.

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
| [cff88071](https://github.com/Layr-Labs/tpow.fast/actions/runs/50947799465) | 1301.638 | 6960.444 | 1410.41 | 367.75 | 0.6146 |
| [20856cda](https://github.com/Layr-Labs/tpow.fast/actions/runs/50948875313) | 1299.015 | 6974.498 | 1406.15 | 368.37 | 0.4112 |

I restored the sixteen 32-bit reductions of
PR 982 after PR 996, and the original barrier
assignment after PR 999. PR 1000 changes only
the permutation header among the top-level files.
I kept the PR 982 header. PR 1002 changed host
work and kept its GPU source. I retained the
host work of PR 982. I dropped the extra
asynchronous group and both constant panels of
[PR 1003](constantstartresult.md) after the first
full warm-up failed. This version uses the
original 0x2a8000 value on every path and
does not add any shared storage or descriptors.

## Order and correctness

The original block waits for the projection,
releases its shared stage and issues sixteen
global reductions per lane. For each even
reduction index i the warp instruction reads
projection words i and i+1 without changing
either. It writes the four starting words at
4i through 4i+3. Odd indices copy the
corresponding four words with scalar moves.
All indices additionally initialize words
64+2i and 65+2i. The last 32 words use
the original early scalar assignments.
All threads in the warp execute each of
the eight instructions.

I extracted both loops, the offset and operands
and verified the inline instruction constraints.
For 4096 simulated warps I used random words
and three fixed byte patterns, including the
signed extrema. I reconstructed the integer
fragments, checked 4194304 products and checked
all 16777216 reset words. Six damaged inputs
or assignments failed the test.

## Compiled paths

I tried twelve combinations of operand and
destination choices. When both multiplicands
were constant the compiler combined multiple
operations into one and added scalar copies.
With the projection on the left and zero on
the right, each pair already occupies the
required consecutive registers. The right
operand compiles directly to the zero register.

| CUDA | Regular closing slots before | After | Registers | Warp operations |
|---|---:|---:|---:|---:|
| 13.4.92 | 3256 | 3232 | 166 | 8 |
| 12.8.93 | 3352 | 3192 | 168 | 8 |

The closing body has 100 immediate moves for
this reset, including four to initialize R80
through R83. Every new instruction reads these
same four inputs, including the final one which
reuses them as outputs. The projection uses
R56 through R71. I checked the order of every
reduction, source read and overwrite, and the
coverage of R24 through R151 on each build.
The instruction checker detected all 134
mutations per build. I corrected the checker
to distinguish a future assignment from a
previous overwrite. Only the closing body
changes on CUDA 13. On CUDA 12 I also kept
the fallback route masks from PR 991, which
remove the parent's 40-byte frame. Both
builds have zero stack and local bytes.

## Schedule checks

The host loop, address replay and dependency
model extract identically to the six-band
controls. The dependency check drained at one,
eight and 81 grids and detected 27 errors.
The projection uses the same wait before
release.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

The six-band counter and address replay through
length 81 checked 3402324 rows and 5225969664
panel reads. The test detected eleven injected
errors.

I checked the four compiled weighted publication
sites on each build and caught 16 incorrect
sequences per build. The independent small pair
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
