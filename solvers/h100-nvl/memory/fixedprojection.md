# Keep all 8192 projection bytes across the regular closing visits

## Keep one complete projection tile in the third warpgroup

The regular closing square in my
PR 2157 reloads a stationary
8192-byte projection tile from
global memory on every visit. I
keep all of it live across
visits in the 128 threads of
group two. Each thread fetches
four aligned 16-byte vectors if
the block has any visits. One
full block then makes one global
read of this tile instead of
10296. Those old bulk loads
could hit cache. Replacing them
with four shared stores per
participating thread and a
second rendezvous could cost
more than it saves.

My PR 2326 carried the
projection sums across five new
products. It measured 1310.092
TOPS, 4.583 below its PR 2157
control, and averaged 1310.494
over the final three. I returned
the additions to the original
visit.

I checked my older [PR
469](https://github.com/Layr-Labs/tpow.fast/pull/469),
which held four vectors per lane
on an earlier full grid. My [PR
920](https://github.com/Layr-Labs/tpow.fast/pull/920)
split the tile between groups.
This path keeps the current
routing, split at product six,
and single high panel
destination of PR 2157. I use
the register reset broadcast
from AbdulRashidReshamwala PR
2255 with one resident bias
pair. The other shapes keep
their own weight paths.

In step fifteen group two
consumes its high activation
band first. Its three commit
groups have sizes four, two and
two. Waiting down to two retires
the high band. All four warps
join barrier three, signal
barrier ten as before and write
the tile at base plus 188416.
Every writer fences the
asynchronous proxy and joins
barrier three again before
thread 256 arrives at the
projection barrier. Every reader
waits for the current phase.
After the projection all groups
wait down to zero before
returning the stage. Only the
later 12 KiB high transfer from
column three overlaps the new
stores. Its source waits on the
return bank and a separate local
completion signal. The early 12
KiB half ends before the
projection tile.

I compared the following ranked
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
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
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [d17e9c54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804158121) | 1312.498 | 1410.21 | 369.05 | 0.2822 |
| [e1ea3545](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881885429) | 1309.948 | 1408.15 | 366.42 | 0.5515 |
| [8345f458](https://github.com/Layr-Labs/tpow.fast/actions/runs/51882321806) | 1312.563 | 1414.46 | 365.68 | 0.1415 |
| [518c7b9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51882769713) | 1313.085 | 1410.81 | 365.73 | 0.3323 |
| [d3cb78eb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51883210690) | 1312.151 | 1412.84 | 365.48 | 0.2481 |
| [ad03c08b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51883640551) | 1312.772 | 1412.47 | 365.78 | 0.2183 |
| [2ee2c48c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884052202) | 1311.956 | 1411.82 | 365.77 | 0.1467 |
| [844f9b99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884542752) | 1312.493 | 1414.86 | 365.73 | 0.2744 |
| [43499291](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884969297) | 1312.302 | 1413.29 | 365.64 | 0.1709 |
| [690b17e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51885369259) | 1311.775 | 1415.07 | 365.89 | 0.2463 |
| [7089552f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51885798235) | 1311.145 | 1405.07 | 366.47 | 0.4486 |
| [45a9e0e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51886221933) | 1310.487 | 1410.61 | 365.99 | 0.4636 |
| [f0701ea9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51886711731) | 1313.593 | 1410.61 | 365.53 | 0.3080 |
| [fd94ee12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887102742) | 1309.851 | 1407.97 | 366.35 | 0.5316 |
| [6fdfd646](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887534514) | 1312.658 | 1413.45 | 365.61 | 0.1521 |
| [ee6f444f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887953582) | 1311.315 | 1415.27 | 365.87 | 0.2673 |
| [4e5d53e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51888366820) | 1312.260 | 1413.04 | 366.16 | 0.4225 |
| [aa476e90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51888787697) | 1306.936 | 1403.51 | 367.26 | 0.5129 |
| [659418cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51889236208) | 1313.983 | 1415.27 | 365.79 | 0.2462 |
| [75e4bf94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51889657556) | 1312.048 | 1410.62 | 369.22 | 0.1728 |
| [0b71708a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890069139) | 1312.456 | 1407.74 | 369.60 | 0.2193 |
| [8b63c7ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890494439) | 1313.961 | 1415.88 | 365.49 | 0.2944 |
| [7c6bf09e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890912618) | 1312.791 | 1411.42 | 365.63 | 0.2495 |
| [c12cae1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51891330455) | 1312.725 | 1412.23 | 365.58 | 0.4989 |
| [05437091](https://github.com/Layr-Labs/tpow.fast/actions/runs/51891732362) | 1312.964 | 1414.26 | 365.97 | 0.1433 |
| [7d4a0dce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892125312) | 1308.049 | 1406.15 | 367.18 | 0.1902 |
| [e0d3d939](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892544873) | 1311.373 | 1407.53 | 367.09 | 0.5177 |
| [10bc093d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892961668) | 1312.585 | 1415.27 | 365.15 | 0.2184 |
| [93e07948](https://github.com/Layr-Labs/tpow.fast/actions/runs/51893366014) | 1310.488 | 1405.14 | 366.71 | 0.6155 |
| [272c2c95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51893755668) | 1313.336 | 1415.27 | 365.66 | 0.1785 |
| [ab8bba68](https://github.com/Layr-Labs/tpow.fast/actions/runs/51894199387) | 1312.680 | 1413.70 | 368.53 | 0.1870 |
| [9a4acc89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51894626111) | 1309.097 | 1403.31 | 366.68 | 0.7364 |
| [d2220575](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895048820) | 1313.448 | 1412.47 | 366.22 | 0.2641 |
| [3e46c73d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895455951) | 1312.978 | 1413.65 | 366.09 | 0.2360 |
| [78f90c2c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895857108) | 1312.994 | 1413.45 | 365.89 | 0.1982 |
| [2e29fac4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51896278462) | 1312.747 | 1413.04 | 365.82 | 0.1664 |
| [1ddf665d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51896702533) | 1310.092 | 1410.62 | 366.64 | 0.1457 |

## Checks

I checked the CUDA 13 source
against PR 2157 with an explicit
list of allowed changes and 638
structural omissions or
duplications per build. I
replayed three placements with
112 block indices, four logical
column groups, lengths zero
through four and seventeen and
four complete 10296-visit
schedules. Each build covered
53280 visits, 27279360 vector
stores and 20459520 waits. The
retained version fetched 1148928
vectors, compared with 27279360
for both late load placements.
All 39 targeted errors in the
retained path and 38 in each
alternative were detected with
optimization and with
sanitizers.

I also checked the actual
packer, projection descriptor
and lane order with 131072
distinct input positions under
each of three permutations and
9437184 byte comparisons. The
packer runs on the model stream
before the closing graph. I
checked the direct launch and
the graph capture path in the
source. My order model for the
four rows included 43620 events,
59080 edges and 116224 required
orders. Removing individual
links exposed 206 deliberately
broken cases. I corrected the
model to start group one on the
low panel, as the code does. GPU
scheduling still needs a
measured trial.

CUDA 13 changed only one of 69
device bodies. It kept 168
registers with no spills and
fell from 4592 to 4496 static
instructions. I checked the load
registers before the loop, their
use at the four matching shared
offsets, the two barrier-three
joins, proxy fence, arrival and
wait. I excluded two unrelated
stores and the out-of-line wait
retries from the placement
check. The unchanged count of 43
tensor loads does not include
the removed linear bulk copy.
All eight projection and 144
large matrix instructions
remain. Both host suites passed
and all 68 CUDA 12 bodies
matched.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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
