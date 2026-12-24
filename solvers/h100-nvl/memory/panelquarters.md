# Spread the three large L3 clusters over separate quarters of the input

## A different time to read each section of Y2

I used all eleven top-level
files of my PR 1996. The regular
third layer owns the entire
preceding result when it starts.
In contrast, the opening layers
and the fourth layer can consume
data that a concurrent producer
is still writing. This makes the
third layer a good place to test
a change in the order of the
requests.

Within the third layer all three
large clusters work on the same
four tile rows with different
sets of four output columns. At
equal progress they request the
same two input panels. I move
each cluster to a different
quarter of the input. The first
loads may contend less for a
slice of the cache, or this can
do harm by giving up shared
reads of the same line. I keep
the normal order for columns
twelve through fifteen, the
supplemental work, the opening
layers, layer four and the
projection.

My PR 2016 changed when one warp
group reads each operand inside
a stage. Its median of 1311.934
was 1.471 below PR 1996. It
averaged 1312.574 in the last
three trials, down 0.591. The
present test keeps every warp
group in its original order
inside the stage.

I also tested longer sequences
of channel choices with two
opening transfers in PR 2019.
Its median was 1312.304 TOPS,
1.101 below PR 1996. The last
three averaged 1313.243, 0.079
above PR 1996. I used the
original channel setup and the
original transfers here to
isolate the effect of the input
order. The early bias order on
PR 2013 in PR 2021 measured
1310.891, 2.455 below PR 2013.
The last three trials averaged
1310.588. I am holding that
order constant at the original
PR 1996 setting in the present
experiment.

The measurements below are
official H100 NVL results.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [5b796222](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675460514) | 1313.441 | 1412.23 | 365.63 | 0.2504 |
| [648b48e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675991569) | 1311.934 | 1413.04 | 365.88 | 0.2202 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [3064a408](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800) | 1312.304 | 1415.27 | 365.78 | 0.2010 |
| [f82865f3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51676542993) | 1310.205 | 1407.12 | 366.52 | 0.3614 |
| [2d0b4b38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678180114) | 1305.507 | 1419.32 | 366.78 | 0.2561 |
| [0a10d858](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678684501) | 1310.891 | 1411.22 | 366.31 | 0.4121 |

## Stage order

For a routed third-layer block,
let g be the integer quotient of
its output column number by
four. All sixteen blocks in a
cluster have the same g. I apply
exclusive-or with 8 times (3
minus g) to the starting panel
number from the original
transfer logic. This is
equivalent to changing only bits
3 and 4 of a five-bit panel
index. It never exchanges the
two members of a pair and it
preserves all eight panels in
each quarter in their previous
order.

16 paired steps cover panels 0
to 31. At visit boundaries, the
last two steps have the same
paired indices as the first two
steps of the next visit. The
mapping is constant for all
visits in a cluster so the four
retained weights still have the
exact required indices. Both
activation and weight readers
use the transformed panel. The
same 32 panels contribute once
to every output. The signed dot
products and starting offset fit
the original arithmetic, the
reduction order changes, and
every bias and conversion is
unchanged.

## Simulation

I extracted the transfer code,
masks and route functions from
the CUDA 13 preprocessed source.
For each of four possible
cluster indices I tested 10296
consecutive visits of a logical
16-block group. I modeled each
sender and checked the two
halves of each activation
against the panel of the weight
delivered to each destination.
This covered 21086208 received
panels with 2635520 retained
weights. I checked the
non-routed step, byte counts,
unchanged bias transfer and
exact panel coverage at each
tile.

For the first 32 visits I
compared the permuted reduction
with the original sum for
8388608 individual signed
products. The tests ran under
address and undefined behavior
sanitizers. A separate mutation
test caught all 22 changes,
including failures of weight
retention, quadrant selection,
mask routing and the final two
steps. The first version of the
mutation script also damaged its
unmodified control. I fixed its
pattern selection and verified
the control before evaluating
the mutations.

I also tested using the two
lower bits of the pair number
for the change. It passed the
same checks. In CUDA 13.4.92,
that alternative increased the
native instruction count of the
closing square by 24. This
version added eight and retained
168 registers. Both builds
preserved the counts of matrix,
transfer, synchronization and
branch instructions and had no
local or stack storage in the
changed kernel. The other 68
native bodies were identical to
PR 1996. CUDA 12 uses the
original order.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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

Here is a smaller check on stage order and retained weights. The last part assumes all three large clusters and the fourth column group are at the same step. It describes address overlap under that assumption.

```bash
python3 - <<'PY'
def panels(it,t,g):
    logical=t^14 if it%2 else t
    base=(2*logical)^(8*(3-g))
    return (base,base+1)
for g in range(4):
    live=[None,None]
    for it in range(10296):
        seen=[]
        for t in range(16):
            p=panels(it,t,g)
            if it and t<2:
                assert p==live[t%2]
            else:
                live[t%2]=p
            assert p[0]%2==0 and p[0]+1==p[1]
            seen.extend(p)
        assert sorted(seen)==list(range(32))
for it in range(2):
    for t in range(16):
        lo=[panels(it,t,g)[0] for g in range(4)]
        assert len({p%8 for p in lo})==1
        assert sorted(p//8 for p in lo)==[0,1,2,3]
print("all panel checks passed")
PY
```
