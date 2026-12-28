# Use two weight senders in a twelve-block middle cluster

I kept the same fixed 26.5 second sleep before CUDA in every tpow_init as PR 2794. PR 2828 permits a uniform fixed cooldown within the existing 30 second limit. The placement allowance remains 1.5 seconds after the wait. I have no local H100 result.

## Partition and delivery

The seven main clusters still own 112 blocks. The other twenty normally form one eight-block cluster and six pairs. Four pairs fetch the last two columns of layers two and three, once per row. I want fewer repeated reads on this part of the device. When supported, twelve blocks cover columns 12 through 15 in the first three rows. Two pairs cover the same columns in the fourth row. Two further pairs keep the supplemental roles. The total is still 132 blocks.

This uses the layout of PR 2311. I changed how weights are shared. Instead of two half-panel issuers and one full-panel issuer per column, rows zero and one each multicast a whole 32 KiB panel to the three ranks of their column. The third row sends activations only. Its producers now need the four row replies per slot. The others need six each, including self. This requires 64 acknowledgments across twelve destinations instead of 72, in both layers. The local control keeps all 72 and the same two weight senders.

A row receives four slices for a total of 48 KiB of activations. The second layer gets 16 and 8 KiB for each panel. The third layer gets four 12 KiB slices. The first layer writes the same sector table as before. I use the current front layout with weights before the activation region. For the new side pairs the layer two reads use the complete five-dimensional map because the packed copy holds only columns 14 and 15. The third layer can still read the full row-major panel array. The original eight-block partition keeps its packed side reads.

## Conditional traffic estimate

For the repeated groups of 39 grids and one group of 18, the opening has 87120 regular visits. The closing has 84523 after assigning 307 supplemental packets per full group and 141 for the smaller group. Per regular visit the last four columns use five copies of the activation pair instead of eight. Each copy requests 49152 bytes on each of sixteen steps. Weights use eight copies of a pair instead of ten, at 65536 bytes per copy. A first visit has sixteen fresh steps, later visits have fourteen. This counts nine first visits per layer.

The difference for those groups comes to 404956643328 activation bytes plus 314970996736 weight bytes. These are logical requests assuming the indicated grid schedule and optional layout. They exclude the tail and invariant work. They say nothing directly about cache hits, DRAM bytes or elapsed time. The larger cluster may place additional pressure on the slowest rank. The smaller number of separate side pairs may also hurt overlap.

## Eligibility

I request nonportable clusters, check occupancy of both twelve-block kernels and check two live probe waves individually for 132 distinct SMs. I retry discovery with the standard sizes if the optional wave cannot be admitted or if its role assignment is inconclusive. The normal admission checks and fallback remain in place. A completed trial cannot establish which route ran. In particular a score close to the reference could reflect the standard launch. No work, output or audit depends on a score or on the temperature.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2311](https://github.com/Layr-Labs/tpow.fast/pull/2311) | 0x471 | 1313.961 | 1313.887 | 1415.88 | 365.49 | 0.2944 |
| [2157](https://github.com/Layr-Labs/tpow.fast/pull/2157) | 0x471 | 1314.675 | 1314.253 | 1418.92 | 365.00 | 0.1389 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |

## Verification

Both versions built for sm_90a using CUDA 12.8 and 13.4. I compared the 84 compiled functions to the 79 in the reference by instruction encodings. In each build 77 match. The differences in the old set are the one-writer table kernel from PR 2836 and an offset parameter in the placement probe. The five additions are a probe, two regular middle kernels and two side kernels. The two candidate policies differ in the two middle kernels. There were no CUDA 13 stack frames or spills. CUDA 12 retains two small stack frames in preexisting functions.

I replayed extracted assignments over all 24 new and 720 original pair permutations, checked credit counts and producer masks for each rank, and matched 32768 paired sectors for four choices of weight phase. I checked activation and weight byte coverage for both stages and across retained weights. The replay also tests 15814656 activation sectors, 12 page maps, 10296 visit lengths and one writer per vector for three 4096 by 4096 synthetic tables. Optimized execution and the address and undefined behavior sanitizers agreed. I compiled and rejected 67 independent faults per version. These checks do not simulate actual asynchronous GPU execution. The benchmark remains the numerical test.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
