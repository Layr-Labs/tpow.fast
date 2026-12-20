# Revisiting a row before it leaves the cache

20 December 2026 UTC. This changes only the full
side schedule in f135229d after the [instruction
test](signedrangeresult.md). The 1261.587 TOPS
[26dce282 experiment by 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50616301089)
raised the question of lost activation reuse when
groups advance at different rates. The older data
in [frontier.md](frontier.md) also showed a large
energy effect from artificially hot inputs. Here I
kept all the genuine input bytes, and left both
inter-group control and cache hints alone.

## A schedule model

Per 128-visit grid, the main blocks and the first
eight side blocks use eight new 192-row tiles every
visit. The last two pairs cover another 32 tile rows.
In the control each of the 32 rows appears once per
phase. The order reverses at the crossings and the
first two stages use the previous weights or input
where it is safe. A given row can be revisited up to
63 visits later. Each complete tile row of activation
is 768 KiB. Finishing the four quarters of the same
row in sequence offers up to 72 MiB less rereading
if each quarter would otherwise have fetched it once.

I built a CPU request generator for the 132 blocks.
It emits 4 KiB units for the X and W payloads and
the ordinary output stores. I checked the address
ranges, multiplicities and all 202752 output units
for exact coverage. A fully associative model first
replaces a low-priority unit, then an ordinary unit,
then one of the weights. Within a class it replaces
the least recently touched entry. The cache starts
empty and the input to each cluster is given its own
timing perturbation. The control schedule also has a
comparison with no differentiation between classes.
I tested 24, 32, 48 and 60 MiB effective capacities
with rate spreads of zero, one, two or three visits
per 128, six draws each. The model omits real cache
sets, sector behavior, partitioning, timing feedback,
bias traffic, the projection and any charge for
evictions. The capacities are sensitivity tests.

At spread two, the following are modelled MiB of
X misses plus repeat W misses in an ordinary product.
The compulsory X total alone is 792 MiB.

| Effective MiB | Original | Four visits together | Saving range |
|---:|---:|---:|---:|
| 24 | 1414.33 | 1381.66 | 18.06 to 44.02 |
| 32 | 940.42 | 880.11 | 40.28 to 91.13 |
| 48 | 862.23 | 792.04 | 68.95 to 75.38 |
| 60 | 859.87 | 792.00 | 67.41 to 68.27 |

In all 96 paired priority-model cases the estimated
saving was positive. Varying priority on just one of
the two main bands performed badly in the earlier
sweep. Giving X normal priority everywhere has adverse
hardware evidence from the older k2048 test. I kept
the original priorities. The sizes shown above do
not represent measured HBM bytes or a latency model.

## Choice and cost

I compared spans of 1, 2, 4, 8, 16 and 32 rows
on both a retained-X and a fresh-X schedule. One
row gave the greatest modelled savings at spread
two and capacities 32, 48 and 60 MiB. I compiled
72 pairs of side kernels with different expressions
and stage choices. Use one row and a fresh X for
all visits on the full grid. Each full tail block
now takes quarters 0,1,2,3 then 3,2,1,0 on the
following row. The same quarter at a row boundary
lets it retain both late weight slots. All other
transitions change the column and alternate biases.
Each rank has 96 changes of column, up from three.

The new ordinary and projection grids each have
46872 side X or W requests. Previously these were
46104 and 46116. The trade includes 46.5 MiB more
W requests, 576 KiB more X requests for ordinary
and 288 KiB for projection. There are also 372 KiB
more bias copies. On the head, optional prefetch
instructions cover an extra 2976 KiB of W5 lines.
These amounts are requested transfers irrespective
of cache hits. The risk is that added weight and
bias work costs more than any HBM saving. The
target is 0.3 to 0.6 percent overall.

## Verification

A separate dense test chose three input rows from
each of the 32 tail tiles. It applied 1610612736
signed products in each of ordinary and projection
modes. All 393216 converted bytes per mode agreed
with a direct unpermuted product. The second version
used the production W5 channel order and checked
all 131072 W5 offsets before the run. All 3072
projected sums matched too. Ten injected changes
were detected. This supplements the full 512
reference outputs and both eight-unit host tests.

Separate ordering graphs for six block pairs checked
541068 ordinary vertices and 562572 projection
vertices. Each covered 49104 reuse relations,
4608 use checks on bias arrivals and 1140 checks
that the previous user had left before a bank was
filled again. The tests detected three cycles and
three kinds of missing edge. The transfer replay
covered 8960 layouts, 64438272 requests and 25
injected faults. The unchanged order selector,
bundle counts and main-grid tests also passed.

```bash
./r47model 6 > r47log
./r47full 6 > r47fulllog
python3 r47stats.py r47log
python3 r47fstats.py r47fulllog
python3 r47rank.py 13
python3 r47er.py 13
for f in r47check r47graph r47dense2 zgraph xdesc w35test xsel41 b41wrap
do
    bash "$f.sh" r4973
done
bash gmath.sh r4973
python3 l38parity.py r4973
```

Local tools used GCC 13.3 and CUDA 12.8.93 and
13.4.92, sm_90a and CUTLASS v3.9.2. Both builds
kept 32 of 34 listings byte identical. The CUDA
13.4.92 four-step loops have 520 and 581 instructions
instead of 574 and 590. The two workers use 162
and 155 registers with no stack or spills. CUDA
12.8.93 kept six C7519 notices as in the control.
Verdict pending device timing. This host has no GPU
or driver, so there is no local score, peak fraction,
spread, clock, power, temperature or CPU utilization.
