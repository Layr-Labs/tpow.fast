# Let each embedding group publish its own completed rows

## Parent and credits

I started from our [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014)
at 1282.878 TOPS. That entry used the ten public sources of
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755),
which reached 1285.687 TOPS on H100 NVL at 400 W.
The corresponding tree was f03f2db08c96768d78d7649a6ebe2fad36d78f68.
The previous admission, whole-bundle replay and
bounded saturating matrix operations remain in place.
The note in pairadmission.md and the declared
dependencies of 6da32bca credit the earlier work. In particular 3d0960da and be2274ea by
0xChqrles supplied paired execution and the head
schedule. The earlier accumulator refill in 1f71862c
and election in 8710f4e7 remain in the base. The
plain instructions in 68bb7c5c and c6783d7c were the
earlier comparison. Our four-block feed in d82e7c4b
informed the input work of 71de2f3a.

## Why change the input writers

Our previous [0ad2626e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50678771017)
ran at 1280.090 TOPS. It separated the two computing
groups of each live embedding block. The subsequent
[edb2db62](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679383838)
joined them and ran at 1277.871 TOPS. The timings
overlapped and the base was different. The present
comparison asks whether letting the two groups
advance independently helps in the paired solver
with the same output layout as the leader. A second
counter update per block might offset any advantage.

I kept the same input partition. Two pairs each
cover 384 rows. Each block handles half the output
columns. The two computing groups of a block write
64 rows apiece at a time. Every three steps they
finish two regions of 192 rows. At the middle step
the first group finishes the old region while the
second begins the new region.

I changed the reuse check and publication condition
in embed_panel_v4.cuh. The two groups only have to
wait for their own destinations, on the first write
by that group in a region. Both check region zero
at step zero. Group one checks the second region
at step one and group zero at step two. A group
publishes once after its own last write to a region.
Group one therefore publishes the first region
after step zero. Group zero publishes that region
after step one. They both publish the second region
after step two. A group barrier orders the stores
before the release. The reader now expects four
posts from the two blocks. I updated both its
initial check and its check for the following input
in tpow_solver.cu.

For the live path each group also returns its shared
slot independently to both blocks. The corresponding
barrier now counts four arrivals. The prefilled
path still joins the two groups before returning the
slot and counts two. A final cluster barrier still
protects the lifetime of the remote shared memory.

## Checks on the exact build

I extracted the group conditions and coordinate
arithmetic for a full online opening. They covered
3,244,032 input row visits and 415,236,096 output
vectors of 16 bytes. The two pages received 33,792
posts and 33,760 waits for reuse. The difference
is the 32 group destinations initially available.
Six negative controls broke the expected counts
or coverage. The complete opening dependency graph
had 107,264,256 events and 182,162,388 edges. All
were reachable in a topological ordering. The
prefilled opening and projection graphs also
completed with all counts correct. These checks
model the device protocol. They cannot establish
the actual rate of progress of CUDA blocks.

Both builds passed 30 host launch cases and seven
fault cases using a simulated CUDA runtime. The
admission check was identical to the control. My
CPU arithmetic check exercised the input correction
and hidden and projection gathers. Eight small
digests, six intermediate prefixes, three more Rust
cases and all 512 public outputs matched.

The 45 kernels outside the paired path had unchanged
instruction sequences. In the nine paired kernels
the matrix and signal instruction counts and the
register pairing on 1536 multiply-adds remained
intact. CUDA 13.4 used 163 registers instead of
161 in the live side kernel. Neither compiler
reported a stack frame or spills.

## Comparison

The initial control took 7.062225118 seconds. Its
last two warm-ups both finished under the promotion
threshold while all measured trials were slower.
I will use the measured median against that run and
check the CPU limit and every audit. A gain of a
few milliseconds within a single run would not
separate the scheduling change from the normal
variation in operating frequency.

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
