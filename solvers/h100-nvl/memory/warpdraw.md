# Keep every L4 bias word accessible in registers on the square cluster

## Hypothesis

Each visit uses the same 256 bias
words when a closing block has a
fixed column. The six pairs that
each lane keeps across visits are
duplicated in eight sets of lanes.
The rest cost 26 shared loads per
thread during quantization. I used
some of that duplication to keep
all 256 words available through
a warp. This trades the shared
loads for more instructions with
short register dependencies.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [71800a97](https://github.com/Layr-Labs/tpow.fast/actions/runs/51113301578) | 1306.004 | 1407.77 | 367.26 | 0.3141 |

I compared PR 1210 by 0xChqrles
against PR 1195. All ten source
files matched byte for byte.
The medians differed by 0.097 TOPS.
The last three trials averaged
1306.876 and 1306.998. The earlier
release in my PR 1198 reached
1307.442 by this comparison. I
cannot infer a reliable difference
from these few runs.

My PR 1209 reached 1307.292 on
the last three trials. I kept the
two original W4 sources, earlier
gate ten and dense ring in PR 1198.

The longer polling hints in PR
1211 reached 1306.004. I kept
all original empty-stage waits
for this independent test.

## Register layout

Only tpow_solver.cu differs.
The change is limited to the
square closing worker on CUDA
13 or later with persistent bias.

Denote the column group by p
from 0 to 31 and the lane by l
from 0 to 31. Each group covers
eight channels. Each thread uses
the two bias words starting at

    8*p + 2*(l & 3)

Slots zero and one still provide
the first two groups directly.
For j from zero to three, slot
two plus j now holds the pair at

    64*j + 2*l

For any group p from two onward
take j equal to p divided by eight,
rounded down. The pair comes from

    owner = 4*(p & 7) + (l & 3)

Substitution gives the original
two indices, including for the
last group and lane. The original
odd and even word swap is applied
after selection.

I used the [PTX indexed shuffle](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-shfl-sync).
The segment mask in 0x31f keeps
the low two lane bits. The index
operand supplies the high three.
The largest selected lane is
28 plus the low two bits, within
the bound of the same value.
Every lane in a warp uses the
same group number and full mask.
The wrappers keep all 384 threads
in this epilogue for a given tile.

## Verification

I extracted the offset, preload
loop, selection, multiply and
packing expressions. I substituted
host functions for shared loads,
shuffle routing and byte permutes.
I checked the exact two inputs
and the top byte of each multiply
and add against independent scalar
indexing. I included all lanes
of all twelve warps at the first
three and last visits. In between
I rotated one full warp per visit.
I used 16645 fixed-column visits
and checked 65 visits on each of
three fallback paths.

The selected layout covered
69562368 products and 32042880
shuffle results. Each of eight
layouts caught nine injected faults
in the loads, retained values,
mask, source or component. I also
regenerated coverage, walk, dirty
buffer, host and row graph checks
from PR 1183, credits from PR 1160
and address and D4 checks from
PR 1181. Those matched after
normalizing paths.

## Native inspection

I compared ordinary shuffle indices
against the immediate field. Loads
count shared pair loads after L4
drains. Shuffles include any issued
just before that drain. The last
column counts same-parity sources
in 128 L4 multiply and add sites.

| Layout | Registers | Slots | Loads | Shuffles | Same |
|---|---:|---:|---:|---:|---:|
| PR 1198 | 168 | 3776 | 26 | 0 | 0 |
| Last eight | 168 | 3808 | 19 | 16 | 16 |
| Last sixteen | 168 | 3816 | 12 | 32 | 32 |
| Last 24 | 168 | 3832 | 5 | 48 | 22 |
| All | 168 | 3824 | 0 | 64 | 8 |
| Last eight, field | 168 | 3792 | 19 | 16 | 16 |
| All, field | 167 | 3808 | 0 | 64 | 10 |
| One direct, field | 167 | 3816 | 0 | 62 | 14 |
| Two direct, field | 168 | 3808 | 0 | 60 | 8 |

I chose the last option for the
fewest shuffles with no repeated
shared loads. The extra slots and
eight same-parity pairs could cost
more than the saved loads. I checked
the source register, field and
index of each shuffle against the
layout, all 96 pack sites, both
gates, W5 acquisition and the
projection drain and return.

On CUDA 13.4.92 the remaining 62
bodies match PR 1198. There are
no spills or frames, 1190 plain
matrix sites and 1928 mixes at
opposite parity. All 63 bodies match PR
1198 on CUDA 12.8.93, including
the 24 and 56 byte frames.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
