# Let warp eight publish all three groups of the previous result on large clusters

## Publish three credits together

This test targets two producer loops.
Each block has three groups of 128
threads. In the 693ba1e5 control, each
group's first thread signals that the
previous result is ready after its own
local synchronization. I want to reduce
the number of global release operations
while keeping the producer of the next
transfer free to issue work.

I learned the three-credit addition from
dadon’s [PR 706](https://github.com/Layr-Labs/tpow.fast/pull/706).
I verified all ten sources in its archived
manifest and recomputed its measured median.
That version used the first warp in L3
and changed the projection schedule as well.
My test uses the first warp in group two
for both L1 and L3 on sixteen-block clusters.
It keeps every end-of-loop publication and
the smaller clusters' paths intact. L3 uses
the existing cumulative return protocol.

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
| [26eae169](https://github.com/Layr-Labs/tpow.fast/actions/runs/50735387953) | 1296.829 | 6986.251 | 1403.31 | 369.36 | 0.2777 |
| [4f706d97](https://github.com/Layr-Labs/tpow.fast/actions/runs/50785932425) | 1296.477 | 6988.149 | 1401.49 | 369.15 | 0.3408 |
| [af01e894](https://github.com/Layr-Labs/tpow.fast/actions/runs/50791446971) | 1298.796 | 6975.675 | 1406.96 | 368.30 | 0.2696 |
| [2799ec0a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50802634360) | 1292.944 | 7007.248 | 1399.46 | 370.03 | 0.2728 |
| [c1e12310](https://github.com/Layr-Labs/tpow.fast/actions/runs/50809966448) | 1298.614 | 6976.648 | 1407.57 | 368.62 | 0.2579 |

The 4f706d97 test moved a shared slot
return to a different warpgroup. It lost
speed. I left slot ownership unchanged.
The af01e894 and 2799ec0a tests varied
the final stagger. I also left this timing
unchanged. The next visit's first commit
still precedes publication of the previous
result. The parent completed its median
in 6951.537 ms. About 13.748 ms would have
to come off for the 1305.887955 TOPS gate.
The first two controls above have identical
solver sources and differ by 3.174 TOPS.

## Ordering

After the first commit of the next visit,
eleven warps arrive at barrier five and
continue. Warp eight synchronizes at
barrier five, with the same count of 384.
Thread 256 then issues one GPU release
addition of three. All branches that
decide between arrival and synchronization
are uniform within a warp. The release
itself is predicated on one lane. I checked
the mixed forms and the constraints on
reuse in NVIDIA's [PTX barrier documentation](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-bar).

The original stores precede these arrivals.
The waiting warp cannot issue its release
before the twelve warps have all reached
the barrier. The same warp must subsequently
contribute to the local gate for slot zero.
The elected issuer of step two waits for
that gate before reusing the slot. Every
group observes the new transfer before it
can reach the next use of barrier five.
Thus the early arrivals cannot overtake
its reset. The final publication uses
the original three group barriers, one
credit per group. It has no following
visit to overlap.

For each regular row the opening has
sixteen three-credit additions per
interior publication. The closing has
twelve three-credit additions and twelve
single credits from the four remaining
columns. The count reaches 48 either way.
The 16 consumer returns in the closing
still follow the transfer of the last
shared band. The 64-credit interval and
the read threshold stay intact, including
the last visit. At the maximum bundle size
the model counts 540608 grouped posts in
the opening and 393264 in the closing.
This removes 1867744 global additions
compared with three separate releases.

## Evidence

I screened fifteen versions, varying the
waiting warp, waiting group, full-block
synchronization and uniform branch layout.
The full-block form reached a smaller
closing image, 3264 slots, at the price
of having every warp wait. I chose the
single waiting warp in group two so the
elected issuer in group zero can keep
working. The selected source keeps the
native WARPSYNC counts at 32 and 21.
Both bodies have one BAR.ARV and one
BAR.SYNC at barrier five, count 384.
I checked the thread comparison with
256, the value three, GPU memory barrier
and global addition in both bodies.

| Active body on CUDA 13.4.92 | Registers before | Registers after | Slots before | Slots after |
|---|---:|---:|---:|---:|
| Sixteen-block opening | 159 | 158 | 4400 | 4376 |
| Sixteen-block closing | 168 | 168 | 3272 | 3272 |

The other 55 bodies on CUDA 13 and all
57 on CUDA 12.8.93 are byte identical
to the parent. Both full builds have
zero stack or local allocations. All
integer matrix operations retain saturation
and the 1948 and 1820 checked multiply
pairs respectively retain opposite parity.

I extracted the PTX and checked all
384 thread paths. I shuffled the twelve
warps 8192 times and caught all eleven
injected faults. The separate paired
return model passed 202752 thread cases
and rejected all five faults.

I added an explicit collection event to
the dependency graph. Each event needs
three predecessors, and I traced its
ordering through the next slot return
and the transfer at step two. In the
initial fault harness I removed one input
but still granted the three credits. I
separated a missing edge from a missing
publication and an incorrect credit amount.
The final model detected all 21 deliberate
faults. The 1, 8 and 32 grid checks had
no cycle or mismatched count. The largest
checked 430307328 nodes in the opening and
416390368 in the closing.

The shuffled closing simulation checked
6489600 grouped posts and 6495744 singles,
830865408 reads including late readers,
and all 32 grid counts. It caught all
twelve faults. The admission test passed
73101 cases. Two independent CPU checks
each matched 512 reference digests, eight
standard digests, six intermediate prefixes
and three additional Rust digests. The
second used pooled permutations for sixteen
matrices. Device timing will determine
whether the local wait costs more than
the global traffic it removes.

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
