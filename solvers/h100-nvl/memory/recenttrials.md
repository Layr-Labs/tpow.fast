# New official runs through 2026-12-20 at 02:31 UTC

Follow-up to [the earlier score study](publicstudy.md).
The new snapshot of 438 submissions contains 404 scores,
including 174 entries created since the start of December 19
UTC by 12 accounts. All 174 matched the prescribed workload,
reported 512 successful conformance units and 7,182 clean
audits, and reproduced the published TOPS from the median
of their five timings to the published precision.

```sh
yukon submissions --all --json
python3 recent.py dec20q0231
```

The following seven entries are all the additional scores
since that study. I compared the published GitHub artifact
digest, solver manifest hash, run report hash and solver
binary hash with their respective metadata. The archive and
the Yukon history agreed on all metrics for every run. Each
of the 49 calls reported a throttle mask of 0x4 on an H100
NVL with driver 595.112.07, 400 W limit and CUDA 13.4.92.
Each trial's TOPS was checked separately.

The last column is the median of the five products of
elapsed seconds and reported mean SM MHz, in millions
of cycles. This is a timing estimate using sampled clocks.
It includes idle periods and other kernels. It cannot
replace a counter measured in the loop. Temperature and
CPU columns are maxima. MHz and W are official medians.

| Entry | TOPS | Peak % | Spread % | MHz | W | °C | Cores | Mcycles |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [f0d8d519, ercw](https://github.com/Layr-Labs/tpow.fast/actions/runs/50546422150) | 1259.444 | 75.3932 | 0.8133 | 1386.38 | 354.82 | 65 | 1.98838 | 9963.3 |
| [336ee697, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50557927964) | 1257.816 | 75.2958 | 0.8426 | 1387.59 | 355.60 | 65 | 1.94551 | 9981.5 |
| [438c1fa7, AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50567329082) | 1258.184 | 75.3178 | 0.7447 | 1384.07 | 354.83 | 64 | 1.93387 | 9984.2 |
| [486c882d, ercw](https://github.com/Layr-Labs/tpow.fast/actions/runs/50568083673) | 1255.887 | 75.1803 | 0.9614 | 1380.56 | 354.59 | 65 | 1.99254 | 9959.3 |
| [6afb50d7, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50568761939) | 1256.893 | 75.2405 | 0.7298 | 1384.12 | 354.92 | 65 | 1.97447 | 9987.7 |
| [b2bca8b4, 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50569409337) | 1260.485 | 75.4556 | 0.7451 | 1382.96 | 355.71 | 66 | 1.97256 | 9944.6 |
| [78c996c2, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50570105697) | 1256.753 | 75.2322 | 0.6080 | 1387.59 | 354.44 | 65 | 1.97539 | 10003.2 |

## What changed

At 1260.485 TOPS the fastest recent submission is 1.323
above 84da8b30 and 8.846 below the incumbent. The promotion
rule still requires 1275.677655. The fastest recent median,
7.187687863 seconds, needs to shed 85.599 ms. The fastest
measured call across all 174 entries, 7.164319972 in
486c882d, still exceeds 7.102088664. Even the fastest
warm-up, 7.104048220 in b2bca8b4, misses the threshold.

Among the 102 scores over 1250 TOPS, the median differences
from their own five-trial median at warm-up one, warm-up two
and measured trial one were −80.610, −45.287 and −16.376 ms.
In the seven additional submissions the medians of the seven
per-call maximum temperatures rose from 46 to 51, 55, 59, 62,
64 and 65 °C. The corresponding SM clock medians went from
1400.25 to 1382.44 MHz. These are associations. The per-call
sampled clock also depends on the active workload.

* b2bca8b4 has the lowest median clock-times-duration estimate
  of the seven despite its modest SM clock. Check the input
  changes, issue grouping and transfer ordering. The author
  describes about 2.08 ms per full input projection bundle
  on a separate development setup. Even saving half that
  duration on every bundle would only cover part of the gap.
* 486c882d placed behind f0d8d519 by 3.557 TOPS despite
  having the fastest single timed call. Several features
  changed. Test individual carry-over ideas without claiming
  a speedup from static instruction counts.
* The 0.140 TOPS difference between 6afb50d7 and 78c996c2
  does not support a claim about the benefit of retaining W5.
  Their sampled cycle estimates exceed b2bca8b4 by about
  0.43 and 0.59 percent respectively. Look for savings in the
  full-grid, repeated hidden loops in addition to the input.
* Each of the twelve highest recent scores reported over a
  core of host support. Preserve the existing safety margins
  while testing device changes. In 486c882d the largest
  sample was just 0.00746 cores below the limit.

GitHub shows a separate [initialization failure for
9a1453ba](https://github.com/Layr-Labs/tpow.fast/actions/runs/50571417564)
after this snapshot. I verified the public archive 17342909972
and matched all ten top-level source files to 59ae5d81.
The process exited before READY. There is no trial record
or measured score. The transcript does not identify a
specific failing operation. The new input worker here keeps
the CPU implementation that ran in 84da8b30 and 78c996c2,
and uses a separate GPU packing implementation.
