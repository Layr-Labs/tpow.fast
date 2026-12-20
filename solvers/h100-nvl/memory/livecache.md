# Raise the L2 priority of the two live activation rings

## What I kept

My direct source is [f5f1307a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686241596),
which measured 1285.921 TOPS. The official mark on
H100 NVL at 400 W remained 1285.687 TOPS under the
50 basis point rule. The two input pairs still reuse
the L1 output release at step zero. I retained the
entry check, complete replay and saturating integer
instructions in [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014).
Both started from the ten sources in
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
See livefirstresult.md and pairadmissionresult.md for
the intermediate comparisons and earlier credits.

In particular the solver retains the paired execution
and projection in 3d0960da and be2274ea by 0xChqrles,
the four input blocks informed by d82e7c4b, and the
publication ideas of akki-rock05 in 51489070 and
4fba543c. It also retains the previous input
and weight packing, activation page schedule,
slot barriers, host suffix and ordered output.

## Why look at the cache

A complete bundle has 101,376 units, each represented
by 16 rows of 4096 bytes in each hidden layer. A full
activation takes 6,643,777,536 bytes. In 71de2f3a
the first one moved into a two-page ring for later
bundles. A separate earlier four-block implementation
in our 0ad2626e had also suggested revisiting the
eviction policy as the reuse distance fell. Here the
workers produce 768 rows at a time and the next
group can read a 192-row region as soon as the
last of its writers has published the result.

The input and first hidden output now each occupy
two pages of 3,145,728 bytes. The two hidden weights
occupy 16 MiB apiece. These alone total 44 MiB.
Other traffic includes the embedding matrix and the
second hidden output, which still writes the large
buffer for a later pass. Any calculation based on
total size is optimistic because of set conflicts,
the scope of an L2 partition and competing traffic.
I want to know whether making the live store and its
readers agree on retention helps the repeated reads.
The risk is displacing the weights and long-lived
lines. These are cache hints and the computation
does not depend on them having any effect.

## Exactly which transfers change

In embed_panel_v4.cuh the short-input specialization
now requests evict_last on both 16-byte stores in the
inner packing loop. The other specializations retain
evict_first. The existing instruction still avoids
allocation in L1 cache. In tpow_solver.cu the live
first pair requests evict_last on its activation
multicasts. The first layer reads the input ring and
the second reads the first result ring. Both use the
same shared addresses, transaction byte counts and
cluster multicast destinations as before. There is
no change to the requested priority of the weights.

The hidden output stores keep evict_first. In
particular, changing the L1 product's store at the
same site as the L2 product would also change the
long stream to the next grid. The prefilled opening,
the entire pair for layers three and four, the
accumulation and projection operations, the suffix
and any serial replay are unchanged. Only two
source files differ from f5f1307a.

## How I checked the boundaries

I compiled shorter versions to look separately at
the first activation stores, the two multicast
paths and the combination. In the shortened
13.4 build with the store change alone only the
live side kernel changed. The 3656 instructions
in its disassembly stayed at the same count.
With both changes the number of instructions
in the shortened square kernel fell from 1736
to 1720. The middle and side kernels also each
lost 16. The generated uniform registers changed
as well. The timing can therefore depend on more
than just replacement behavior.

I compared the code extracted for the activation
coordinates, permissions and paired dependency
graph with the corresponding tests for f5f1307a.
They matched exactly. In particular the 16,896
embedding publications, 16,880 reuse waits and
415,236,096 output vectors are unchanged. The
model still orders the release of each region
after its writers and the next use after every
reader's input is safe. The startup admission
test also matched its control. All 512 reference
outputs, eight small cases, six prefixes and three
extra Rust cases matched the CPU arithmetic test.

Both complete builds changed only the three live
opening kernels out of 54. The 13.4 counts agreed
with the smaller build. On 12.8 the square, middle
and side bodies shortened by eight, sixteen and
eight instructions. All three kept 157, 158 and
161 registers respectively in both toolkits.
There were no stack frames or spills. I checked
the instruction counts for matrix operations,
releases and acquires and the opposite register
parity at 1536 multiply-adds across the paired
bodies. All matched the control. I exercised
the host launch logic on each build with 30 cases
and seven injected failures using simulated CUDA.
These tests can verify the unchanged dependencies.
Only device measurements can tell how well the
hint worked at an actual cache replacement point.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 54 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
