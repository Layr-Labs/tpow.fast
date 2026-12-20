# Selecting four-row groups with warm weights, 2026-12-20 UTC

## Hypothesis

Four of the seven 16-block clusters share identical 768-row
bands while the other three share a different band with the
two smaller launches. The ce089314 and f70e021d results from
the leaderboard suggest a better assignment is worth looking
for. Return to the method in [bundles.md](bundles.md), which
used vector loads of the initialized weights. That test used
112 and 20 blocks. The newer schedule has a middle cluster.
Compare the same 35 routes with 112, 8 and 12 blocks and the
same dependency graph as the hidden product. The old transfer
test took 4.526 ms per sweep with a large gap between the two
fastest assignments on the earlier development NVL. Try to
spend less than 40 ms on layout selection and recover 0.3 to
0.8 percent on timed products if the old choice was poor.
This test also includes the smaller projection change from
[slicedprojection.md](slicedprojection.md). A single total
timing will not separate the two effects.

## l2901, l2902 and l2927

The new setup starts after the synchronized disposable model
warmup and before graph capture. It uses no hardware identifiers.
The same two warm weight arrays, 16 MiB each, are read in
each test. Compare the candidate layouts by assigning one array
to each band. Within a band each group of 16 readers covers
one copy of its array. The last twenty readers use the second
array. Each block reads 1 MiB six times with 16-byte loads.
Its per-thread word goes to the first activation page after
the warm products are finished. The 202,752-byte output
fits easily. The host checks use a separate digest buffer.

Order the four clusters in the first band and the other
three in the second band by ascending physical block
index. There are 35 choices. Use CUDA events covering the
three grids, one discarded sweep, then five more. Rotate
the start and reverse direction between sweeps. Use the
fastest median if it wins at least three paired
comparisons against 0124563 by sweep and its median is
less than 98 percent of the old one. Otherwise, or if
either setup, the time values or large-cluster support
are unavailable, keep 0124563. After launch starts, API
errors return failure. Only the chosen permutation is
retained. All later grids keep the four-row weights,
activation panels and zero phase from 3f595331.

l2901 adds the warm transfer comparison to g2375.
l2902 also splits projection issue after five slices.
Both compiled with an eight-byte stack in the full
4 by 4 projection with CUDA 13.4.92. CUDA 12.8.93
showed this for l2902 as well. In a separate screen
of 36 projection builds, 12 had spill traffic. The
most direct solution was to shuffle the mapped block
number from lane zero before using it. In l2905 this
applies to all grids. In l2927 it applies only to
4 by 4. The launch size is always 384 and no lane has
exited at this point. It gives the compiler a uniform
value outside the loops.

With l2927 the two complete builds each have 34
kernels, none with local or stack storage. Twenty-three
of the parent kernels match in every instruction.
The six projection and two 4 by 4 ordinary kernels
changed. Three new kernels are used in initialization.
On CUDA 13.4 the first small matrix instruction starts
at position 164 on the main path, 163 on the middle
and 160 on the side, relative to the first conversion.
All are issued after 80 conversions per lane. All
three have two register fences and one dependency
wait for the projection. On both compilers the 32
packed input registers and 16 output registers are
distinct and no other operation in the issue sequence
refers to an already issued operand before the final
wait. The CUDA 12.8 diagnostic C7519 count of six is
the same as in the g2375 build. No C75 diagnostics on
CUDA 13.4. Both retain the parent unused-variable
warnings. sm_90a used CUTLASS 3.9.2.

## Independent tests

The CPU adaptation compiled the selector, events and
all three weight reads with substitute CUDA calls.
It verified 1,816,657,920 vector reads and 1,774,080
thread results across all 35 choices, including the
extra four blocks reading the first four slices of
the second array. It compared 210 timing cases with
an independent choice, including ties, missing times
and outliers. All 2,566 injected API failures had the
expected outcome and no event leaks. Nine source
mutations were caught. During development the test
initially expected the old layout when it was slower
in three trials after winning the other two. I corrected
that expectation before collecting the final results.

The grid test enumerated 8,960 combinations of order,
length and cluster support, 76,231,680 produced tiles
and a separate 64,438,272 transfer requests. All fifteen
negative controls were detected. Both dependency graphs
were acyclic with four deliberate cycle controls. The checks also covered
368,640 descriptor pairs, 98,304 masks, 229,376 coalesced
sender positions and 811,008 stream schedules. All ten
stream fault tests failed as intended. The projection
test compared 100,663,296 signed products, all 393,216
cumulative partials and seven negative controls again.
This includes the five-plus-three split and all sixteen
projection slices of 256 inputs each.

## Developer reproduction

```bash
python3 lgen.py
python3 lrefine.py {2903..2938}
for a in l{2903..2938};do bash jprobe.sh "$a" 13;done
python3 jscan.py single/projl29??-13/asm
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/l2927" sm_90a "$v/v12/l2927-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/l2927-art/build.sh" rf129
python3 lverify.py l2927
bash lsel.sh l2927
bash lcheck.sh l2927
bash ugraph.sh l2927
bash jclose.sh l2927
python3 sstreamgen.py l2927
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -Ipower -Il2927 -Ihdiag -fopenmp -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all l2927stream.cpp -o l2927stream
./l2927stream
bash gmath.sh l2927
```

The test programs are development fixtures in a separate
directory. GCC 13.3, both CUDA toolkits, no local GPU or
driver. The separate replay matched all 512 public outputs,
eight smaller digest tests, six activation prefixes and
three additional Rust digests. Both sandbox host suites
passed eight units each. The independent CUDA 12.8 build
of the staged directory reproduced all 34 kernel bodies.
Performance and hardware telemetry await an official run.
