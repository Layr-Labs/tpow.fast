# Keeping an activation strip within one cluster, 2026-12-20 UTC

## Public evidence and motivation

I compared three recent H100 NVL reports from 0xChqrles.
The GitHub run archives matched their published hashes and
the ten top-level source files for each matched its manifest.
These are independent submissions with fresh trial inputs.
All three passed 512 conformance checks and 7,182 audits.
The GPU limit was 400 W, the driver was 595.112.07 and the
throttle mask was 0x4.

| Submission and run | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| [b2bca8b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50569409337) | 1260.485 | 75.4556 | 0.7451 | 1382.96 | 355.71 | 66 | 1.97256 |
| [cdd72e2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50572264857) | 1259.488 | 75.3959 | 0.9955 | 1386.48 | 353.58 | 65 | 1.97404 |
| [2b631d65](https://github.com/Layr-Labs/tpow.fast/actions/runs/50573657094) | 1258.643 | 75.3453 | 0.8165 | 1389.26 | 354.88 | 65 | 1.97258 |

The second uses four by four groups and the third returns
to two by eight. Both discuss assignment to cache domains.
Both timed medians are within 0.15 percent of the first.
Neither comparison establishes that placement saves time.
The 1278.442 TOPS warm-up of cdd72e2a is also outside the
scored five. I used the idea of keeping work local, with
no topology measurement or reliance on physical identifiers.

The [mixed schedule](mixedgroups.md) and
[balanced schedule](balancesquares.md) retained multiple
groups reading the same activation rows. Test a new way to
combine four-way multicast in both dimensions with a smaller
working set for each input strip. The earlier j2 on SXM
used the traversal idea from abbde692 and 7e634061. The
result in [campaign.md](campaign.md) was a regression. The
number of publishers, synchronization and device power
regime here differ. Target a reduction of at least one
fifth in X plus W source bytes in the 112 main blocks.
Check for excessive activation refills as capacity changes.

## Geometry

Start at s1971, the [integer reset control](orderstreams.md)
with the W0 order and four input stages. Preserve every
input, dense multiply, bias, permutation and quantizer.
Full grids only change their tile schedule, issue and W5
staging. All 132 blocks still compute 128 tiles each.
Each tile represents 192 rows and 256 columns.

Number the seven main groups from zero. On visit i the
four row indices for group g start at 28 floor(i / 4) + 4 g.
Each group uses four columns at a time starting at 4 q.
The quadrant q follows 0, 1, 2, 3, 3, 2, 1, 0 and repeats.
This covers all sixteen columns of those four rows before
the next four visits. The 112 blocks cover rows 0 to 895.
The fallback splits each group into two four by two
clusters. Both clusters retain their logical indices.

An eight-block cluster covers the first eight columns of
rows 896 to 1023. Four two-block clusters sweep the same
rows in the remaining eight columns. The last two pairs
cover rows 1024 to 1055 with the original four passes.
Short grids retain the original 2 by 8 or 2 by 4 and 1 by 2
schedule, including the zero-length final pairs when needed.

Each rank of a four by four group multicasts 12 KiB to
its row and 16 KiB to its column on a cold stage. Together
the four publishers in each dimension deliver 48 KiB of X
and 64 KiB of W. Use the same seven release destinations
even on an omitted load. Keep the two X slots on moves
across a row and both W slots on a turn onto a new row.
The odd X slot must reload in the projection as its storage
was used by W5 and the reductions. XOR the local K pair
with 14 on odd visits. This aligns both retained pairs
with the first two requests of the next visit. Bias is
loaded on stage two into bank q modulo two on column
changes and on the first visit. W5 is fetched according
to the current column. We no longer hold a single W5 panel
in registers for the full main grid.

## Traffic sensitivity

The source byte counts exclude bias and W5. The ordinary
main grid now requests 2,554,331,136 bytes of X and
3,644,325,888 bytes of W. The total is down 22.45 percent
from 7,993,294,848. Projection requests 2,686,451,712
bytes of X. The complete ordinary grid including the other
20 blocks requests 3,484,876,800 bytes of X and
5,417,730,048 of W, down 16.65 percent in total. The
ordinary bias traffic now totals 12,730,368 bytes.

I used weighted recency lists to compare 48 KiB activation
and 64 KiB weight packets with different allocations and
skews. There were 42,336 cases covering seven schedules,
six group assignments, two products, three policies,
seven capacities, three skew ranges and eight repeats.
The request totals of the sweep matched the independent
transfer replay in both products. Model limitations include
aggregation of each multicast, an assumed shared domain
for the last 20 blocks, imprecise timing and no sector,
writeback or real cache policy simulation.

The entries below are median refills of X and W in MiB
per full ordinary grid over four of the two-domain splits.
For these splits three of the seven main groups share the
domain of the last 20 blocks. Capacities are per domain.
The second and third rows reserve 16 MiB for weights.
All rows exclude output writes from cache occupancy.

| MiB and policy | 2 by 8 | Fixed 4 by 4 | Four visits | Two visits |
|---|---:|---:|---:|---:|
| 30 shared | 1446 / 32 | 1629 / 32 | 866 / 607 | 1465 / 425 |
| 30 reserved | 1447 / 32 | 1630 / 26 | 894 / 32 | 1521 / 32 |
| 24 reserved | 1507 / 32 | 1631 / 26 | 1958 / 32 | 2154 / 32 |

The result depends on the assumptions. Without preferential
retention of W at 30 MiB, most of the modeled improvement
in X goes into additional W refills. With 24 MiB including
the W reservation the sweep loses on X too. Preserve
evict-last for W. Use normal priority for X and evict-first
on the final column visit. Hardware counters would be
needed to test these estimates.

## Code generation and checks

The original a2024 used all eight low descriptor words of
each operand in each projection grid. All three full
projections spilled. The CUDA 13.4.92 builds had 16, 12 and
12 bytes of spill stores and the same loads. CUDA 12.8.93
needed 16-byte frames in all three. I tested 32 combinations
of hoisting zero, two, four or eight words on each side and
of broadcasting the multicast masks. On 13.4.92, 24 had
clean code for all three full projections. Seven selected
versions also built without spills on 12.8.93.

a2040 broadcasts both masks and moves two low X descriptor
words and all eight W words out of the projection loop.
The ordinary kernels keep all sixteen. I then tried 32
variants of deriving the next request directly from a single
index g equal to 16 times the tile visit plus the local
request. The full four by four group has 2,048 requests per
block. The other shapes use the reference calculation.
The upper bits of g select the four-row band, quadrant and
direction. A new band skips both weight requests at the
start except at the beginning of the grid. Keeping the same
two slots fixes the barrier parity. a2077 keeps bias at
stage two and normal priority on X before the last visit.
a2079 gives those X packets the priority of W.

Measured code sizes below count slots in the whole
function and in the smallest backward loop enclosing
the 32 wide tensor instructions in the unrolled body.
These are static sizes with 13.4.92 for sm_90a.

| Full main grid | Ordinary slots | Projection slots | Ordinary loop | Projection loop |
|---|---:|---:|---:|---:|
| a2040 | 1496 | 1600 | 659 | 711 |
| a2077 | 1376 | 1544 | 568 | 653 |
| a2079 | 1368 | 1512 | 559 | 626 |
| a2095 | 1392 | 1560 | 553 | 637 |

The 32 arithmetic versions and 24 further constant-table
variants built without spills in the two main kernels
on 13.4.92. All 24 tables passed the exact request replay.
a2095 uses a 16 KiB plan for each product. The modest change
in static counts does not justify adding a dependent load.
All versions missed my 575-slot projection target.
Prefer a2077 to keep the policy from the cache study.
The two full builds on each compiler for a2040 and a2077
use no stack or local memory. Exactly the two full four by
four kernels changed. CUDA 12.8.93 reports inserted arrivals
in projection. Both staged builds reproduced all 31
corresponding 12.8.93 kernels and passed both host suites.

The direct request check on a2077 matched all 229,376
requests per product in the main group. It included source
byte offsets, bias banks, reloads, counts and policy choices.
The general replay covered both full launch widths, including
the middle and last blocks, and 4,356,096 short tiles with
3,903,062,016 short address checks. Each replay caught all
nine of its deliberately incorrect controls. The empty
barrier check from [the earlier study](balancesquares.md)
established 428,060,704 dependencies directly and 7,767,256
via the reverse chain, leaving zero unresolved.

I checked the extracted launch order with the additional
requirement that each stream observe the input-ready event
when input order is enabled. The model passed 811,008
schedules and 55,148,544 grid launches and caught all ten
negative controls. Extracting this code from a2077 gave the
same dispatch as a2040. These models cannot certify device
progress, races outside their assumptions or throughput.

The development host has GCC 13.3.0, CUTLASS 3.9.2 and no
local GPU or driver. Score, peak fraction, clock, spread,
power, temperature and CPU usage remain unmeasured.
I used these commands in the isolated staging copies.
Both arithmetic replays matched eight public digests, six
intermediate activation prefixes and three additional Rust
comparisons. The complete CPU replays agreed with all 512
public digests. The verdict on device performance is open.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
```
