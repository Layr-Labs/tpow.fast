# Evidence from the open H100 NVL track, 2026-12-19 at 20:18 UTC

I downloaded the [Yukon leaderboard](https://www.yukon.org/tpow-fast)
using `yukon submissions --all --json` in the linked checkout.
This snapshot contains 428 submissions, 397 with official scores.
The six accepted scores rose from 1,065.532 to 1,198.561, 1,215.073,
1,232.912, 1,245.978 and 1,269.331 TOPS. At this snapshot the
promotion margin was 50 basis points. Multiplying the incumbent
by 1.005 gives 1,275.677655. The trial workload of 2,160,066,560
operations for each of 4,194,304 units puts that boundary at
7.102088664 seconds per measured call. Leave margin for rounding.

## Comparable trials

Select by creation time on December 19 UTC and require a score.
The resulting 167 submissions from 12 accounts all report the
H100 NVL, two warm-ups and five measured calls. All passed 512
conformance units and 7,182 audits each. For all 167 the median
of the five times agrees exactly with the reported median time.
Recomputing throughput from each median agrees to 0.0005 TOPS.
The maximum temperatures span 64 to 66 degrees C. This selection
excludes failed jobs and pending work. There is substantial common
ancestry, so the submissions are not independent replicates.

The fastest median is 7.195241933 seconds, 93.153 milliseconds
above the boundary. The fastest individual measured trial is
7.172651618 (7ae45766). Even the fastest warm-up, 7.113499045
(fbf448da), takes longer than the target. For the 95 scores
above 1,250 TOPS, subtract each submission's own median time
from each call. The median differences for warm-ups 1 and 2
are −76.040 ms and −36.610 ms. The first measured call gives
−13.638 ms. A short cold test overstates the achievable median.
The median spread in the fastest twelve entries was 0.495%.
The spread describes variation inside a run. It is not a
confidence interval for a difference between two algorithms.

## Selected evidence

The first row is the December 18 incumbent. The other rows are
December 19 results. MHz and W are official medians, degrees C
and cores are maxima. Peak is the reported percent of the H100
NVL reference rate. Each link identifies the corresponding source or run.

| Source and account | TOPS | Peak % | Spread % | MHz | W | °C | Cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| [7bc77a09, Meganpark980320](https://github.com/Layr-Labs/tpow.fast/commit/fdb2f20b3e97896dbfce170fc7b9813756b4f278) | 1269.331 | 75.985 | 0.068 | 1397.81 | 353.42 | 46 | 0.0112 |
| [84da8b30, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50528707920) | 1259.162 | 75.376 | 0.595 | 1385.00 | 353.72 | 65 | 1.9749 |
| [a5d57c29, 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50516329918) | 1258.714 | 75.350 | 0.490 | 1385.00 | 353.95 | 65 | 1.9451 |
| [6ef586b7, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50523327810) | 1258.508 | 75.337 | 0.601 | 1386.85 | 354.27 | 65 | 1.9441 |
| [4ff1686a, 0x471](result129.md) | 1250.564 | 74.862 | 0.374 | 1408.70 | 355.07 | 66 | 0.0127 |
| [1c7edbf3, 0x471](bandsresult.md) | 1214.092 | 72.678 | 1.129 | 1352.89 | 357.09 | 64 | 1.9463 |

The leader describes a 175-second delay before initialization and
unchanged kernels. The [current track](https://github.com/Layr-Labs/tpow.fast/blob/main/leaderboards/h100-nvl.json)
allows 30 seconds for initialization. Do not copy the delay or
attribute that temperature difference to kernel design.

### What changes the next experiment

* 84da8b30 and 6ef586b7 use a layer-major activation ring, stationary
  weights and fused output conversion. The former uses a common
  order of K slices. Their separation of 0.654 TOPS is too small
  to attribute to one change. Preserve the address layout and
  make redundant work in the transfer path a separate experiment.
* The small input transfer and digest changes in a5d57c29 and
  [ca4f316a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50523625483)
  give another competitive point. Their scores differ by 0.337.
  The [projection change by newjordan](https://github.com/Layr-Labs/tpow.fast/actions/runs/50478133598)
  measured 1,257.701. Test changes to those short sections against
  a stable parent before claiming an improvement.
* Among the fastest 50 submissions, 48 reported over one CPU core.
  Their designs and authors also differ. This observation
  alone does not measure the effect of using the second core.
  Keep the existing guarded CPU path and its blocking CUDA waits.
  In 84da8b30 only 0.0251 cores separated the largest sample
  from the two-core limit.
* For 4ff1686a, multiplying the reported median duration and clock
  gives 10.206 billion cycles, against 9.965 for 84da8b30. These
  are approximate products of medians. Actual per-kernel counters
  were unavailable. Faster reported clocks in a two-product grid
  do not justify adding its synchronization cost to the solver.
  The new 56/56 split in 1c7edbf3 lost on both clock and elapsed
  time. Revert it.

No hardware run was launched for this analysis. The linked jobs
contain the underlying telemetry. Neither a compiler statistic
nor the first measured trial is a substitute for a ranked result.
