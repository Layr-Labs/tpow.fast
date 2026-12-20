# Digest and the following batch

## Before separate analysis, 2026-12-19 UTC

In the [combined timeline](combinedtrace.md) some digests occupied most of
a millisecond rather than the roughly 110 µs expected. The auxiliary work
can be delayed by other streams. It might still add more than 100 µs at a
batch boundary if it blocks part of the opening. The target would be at
most a few tenths of a percent. Estimate the cost by measuring from the
completion of the previous projection to the launch of the next concurrent
pair, including the 17-step opening prefill and any exposed digest.
Compare against the next three unencumbered prefills in the same worker.
Classify by actual overlap with feed_first. If there is no useful
difference, keep the current scheduling. Use exactly the existing traces
and the launch commands and hardware described there. No code change.

## Measurements

Use the last 24 feed_first launches and the six corresponding
head_digest_kernel calls per worker. For the last five bundles subtract
the finish time of the previous projected ends kernels from the next
co_pair start. Do the same for the three later grids within the bundle and
compare to their median. Start is the digest start relative to feed_first.
Wait is from projection completion to feed_first. Fill is from feed_first
to co_pair. Use medians in µs for all timings, including individual
differences.

| Worker | Digest start | Count | Digest | Start | Wait | Fill | Boundary | Within | Excess |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| o128a88 | before | 3 | 116.6 | -110.9 | 115.8 | 878.5 | 992.0 | 873.1 | 118.8 |
| o128a88 | during | 2 | 955.9 | 0.4 | 13.1 | 1015.9 | 1029.0 | 876.2 | 152.8 |
| o128f88 | before | 1 | 116.8 | -110.8 | 115.4 | 878.4 | 993.9 | 877.8 | 116.0 |
| o128f88 | during | 4 | 962.0 | 0.4 | 13.8 | 1024.7 | 1038.5 | 879.3 | 158.7 |
| o128h88 | before | 2 | 116.0 | -110.3 | 114.8 | 884.8 | 999.7 | 879.3 | 120.4 |
| o128h88 | during | 3 | 962.8 | 0.5 | 13.9 | 1021.8 | 1035.6 | 880.0 | 159.0 |
| o88a | before | 2 | 108.3 | -103.4 | 107.0 | 877.2 | 984.2 | 878.2 | 106.0 |
| o88a | during | 3 | 956.2 | 0.4 | 13.9 | 1013.9 | 1027.1 | 877.8 | 149.7 |
| o88h | before | 5 | 111.9 | -105.6 | 109.6 | 880.6 | 990.7 | 878.3 | 113.1 |

Across the 13 early starts the excess ranged from 98.5 to 122.1 µs with a
median of 115.2. For the 12 concurrent starts it ranged from 147.6 to
162.0 µs with median 156.4. The observed difference between medians was
41.2 µs per bundle of roughly 100 ms. Even if reproducible on other
devices this is less than 0.05% for the case where every start is
concurrent. No change. The data do not support treating the elapsed time
of the longest digest as an eligible saving.
