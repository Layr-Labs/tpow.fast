# Initialize half the projection resets with a constant matrix product

## Hypothesis

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
Its projection epilogue reduces sixteen partials per
lane and fills 128 accumulator registers per lane for
the next visit. The [earlier proposal](frontier.md)
suggested generating the starting value 0x150000 with
an unsigned matrix product. I used that idea on the
first 64 registers only. The other 64 use four scalar
resets per reduction.

This trades scalar issue slots for one extra
64 by 128 by 32 operation per warpgroup, or
1/256 of the arithmetic in that group's 128
hidden 64 by 256 by 32 operations. It adds
nothing to the reported useful work. This can
help if enough of the product runs during
projection retirement and the global reductions.
The parent needs 8.615 ms less time to reach
the current promotion threshold.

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

I restored the sixteen 32-bit reductions of
PR 982 after PR 996, and the original barrier
assignment after PR 999. PR 1000 changes only
the permutation header among the top-level files.
I kept the PR 982 header. The earlier
[offset study](offsettraces.md) is a reason to
treat the change from 0x2a8000 as an additional
source of uncertainty.

## Layout and arithmetic

Every routed projection block uses the regular
L4 branch. Its bias occupies bank zero. Before
the initial cluster barrier the first warp
writes two 256-byte arrays into bank one.
The first 16 lanes write 192 in each byte and
the other 16 write 224. Each writer performs
an asynchronous proxy fence before the barrier.
The arrays at offsets 0x38440 and 0x38540 end
before the head barrier at 0x38840.

I used the interleaved K-major layout in the
[NVIDIA PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#asynchronous-warpgroup-level-matrix-shared-memory-layout).
The leading offset encodes 128 bytes. The
outer stride is zero so each group of eight rows
uses the same bytes. Each half row is 16 bytes.
The new unsigned product has no accumulator
input. All its outputs equal 32 times 192 times
224, or 1376256. The hidden signed products
remain saturating and have magnitude at most
4096 times 16384, even at any intermediate
step. Both offsets leave those sums in signed
32-bit range. Both bias paths subtract the
new offset for layers one through four before
multiplication modulo 2 to the power 32.

I extracted the stores, descriptors and constants
into an independent host check. At 30 aligned
bases in a 256 KiB address model I checked
15728640 operand addresses, 245760 products,
and preservation of every byte outside the two
panels. At 2097152 prefixes of random and
extreme signed dot products I checked the offset
and bias against both the direct calculation
and the parent. Seven corruptions were detected.

## Retirement

The first committed group performs the same
eight signed projection operations. The
second uses disjoint registers. A wait for at
most one group precedes all uses of the
projection and its stage return. A full wait
protects the first 64 reset words before reuse.
Only the regular closing projection runs this
second group. The first visit still starts
with scalar constants.

## Compiled paths

I compared six variants. Four spilled in at least
one probe and another incurred a serialization
warning. In the first full build I caught a
missing architecture guard on the new inline
instruction. The guarded version passes both
toolchains and uses the same feature test as
the signed instructions.

| CUDA | Regular closing slots before | After | Registers | Reductions before full wait |
|---|---:|---:|---:|---:|
| 13.4.92 | 3256 | 3224 | 166 | 12 |
| 12.8.93 | 3352 | 3184 | 168 | 16 |

I verified that both builds use R24 through R87
for the constant product, R88 through R103
for the projection, and R104 through R135 for
the eight source fragments. I checked the
reduction addresses, the remaining 64 scalar
moves and the release gate. The instruction
checker rejected 84 mutations on each build.
The number of signed matrix instructions is
unchanged in every body. Both builds have zero
stack and local bytes.

## Schedule checks

The schedule, host loop, address replay and
dependency model extract identically to the
six-band controls. The dependency check drained
at one, eight and 81 grids and detected 27
errors. Its events include the projection wait
before release. The extra product uses only
private persistent storage and has its own
completion check above.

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
