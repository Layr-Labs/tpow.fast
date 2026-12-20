# Resident thread block clusters

## Hypothesis before measuring, 2026-12-18

The measured occupancy in [frontier.md](frontier.md)
supports seven large clusters, one of eight and six
of two blocks each in the test kernels. With four-row
clusters, the remaining 20 blocks still divide into
a 2 by 4 and six 1 by 2 pairs. This path can require
more cycles in the slowest group and about three
times as many unique bytes per stage for each of
the paired blocks. A 4 by 3 middle cluster would
use an extra four blocks in a larger multicast group.
It saves more than 150 KiB per stage on all-new
operands in those groups taken together, about
3% of the current aggregate traffic. This might
yield 0.1 to 0.3% on regular products. Another
possible layout uses clusters of ten.

First check feasibility on a development H100 NVL.
Use the CUDA occupancy API for an equivalent
384-thread block and the full 231,488-byte shared
memory reservation. Test independent grids with
the same mix of launch completion events, first
with the ordinary eight-block middle group and
then for feasible alternatives. Measure completion
overlap. A new group size is useful only if all
132 blocks can make simultaneous progress.
The diagnostic does not go into the worker.

Include two six-block groups as a way to place
twelve blocks across two 2 by 3 groups, and a
control with the full twenty blocks in pairs.
Collect all per-block start and finish times
during a millisecond of independent work. There
are no dependencies among the blocks.

## Results

The machine, software and control scores are listed
in [wires.md](wires.md). Compile the diagnostic with
the following settings. The clock readings refer to
device-wide elapsed time. All launches use a single
device with no changes to GPU settings.

```
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -Xptxas=-v --cudart shared cap30.cu -L "$root/lib" -ldl -o "$tmp/bin134/cap30"
timeout -k2 20 /workspace/scope/cap30
Fri Dec 18 21:02:17 UTC 2026
width= 1 active=132 blocks=132 cudaSuccess
width= 2 active= 66 blocks=132 cudaSuccess
width= 4 active= 30 blocks=120 cudaSuccess
width= 6 active= 17 blocks=102 cudaSuccess
width= 8 active= 15 blocks=120 cudaSuccess
width=10 active=  7 blocks= 70 cudaSuccess
width=12 active=  7 blocks= 84 cudaSuccess
width=14 active=  7 blocks= 98 cudaSuccess
width=16 active=  7 blocks=112 cudaSuccess
middle= 1x 8 side= 6x2 concurrency=132..132 all=16/16 us=1008,1009,1012
middle= 1x 2 side= 9x2 concurrency=132..132 all=16/16 us=1007,1009,1012
middle= 1x 4 side= 8x2 concurrency=132..132 all=16/16 us=1008,1009,1019
middle= 1x 6 side= 7x2 concurrency=132..132 all=16/16 us=1008,1013,1016
middle= 1x10 side= 5x2 concurrency=120..120 all=0/16 us=2001,2001,2002
middle= 1x12 side= 4x2 concurrency=120..120 all=0/16 us=2001,2002,2002
middle= 1x14 side= 3x2 concurrency=118..118 all=0/16 us=2001,2001,2002
middle= 1x16 side= 2x2 concurrency=116..116 all=0/16 us=2001,2001,2002
middle= 2x 6 side= 4x2 concurrency=126..126 all=0/16 us=2001,2002,2002
Fri Dec 18 21:02:18 UTC 2026
```

All configurations have seven 16-block clusters in
the first stream. The timing columns give the minimum,
upper median and maximum in microseconds of 16 runs
after one warm-up. The overlap count sweeps all 132
intervals. Each block runs its own one-millisecond
loop with nanosleep, recording its start and finish
in global memory. The diagnostic has no network
products, TOPS or CPU score.

Dead end. A single cluster of eight blocks was the
largest middle group of the tested configurations
to keep all 132 blocks concurrent. Adding a second
cluster of six left a full cluster waiting in all
16 trials. With a 12-block group only 120 blocks
overlapped and the overall time nearly doubled.
No change to the worker.

