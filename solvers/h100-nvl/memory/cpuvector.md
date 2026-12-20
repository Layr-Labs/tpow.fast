# Vector support for CPUs without AMX

## Hypothesis before changes, 2026-12-18

The public work in 2e5107d9, 8cb39266 and 3b359556
describes exact CPU assistance using VNNI and a
bounded suffix. The AMX check in b273646b did not
enable the current helper on the official device, as
expected from its CPU usage of 0.0126 cores maximum.
A non-AMX CPU might contribute enough units to omit
at least 10 to 20 of the roughly 42,000 99-unit steps.
That corresponds to about 0.02 to 0.05% end to end
before setup and dispatch overhead. This is small.
Measure the maximum possible benefit before adopting
any changes to the worker or paying for more trials.

On a development EPYC 9654 with AVX-512 VNNI, measure
ordinary 4096 by 4096 weight products, with 256 rows in
a group. Use exact 32-bit accumulations applied to
unsigned input bytes and signed weights. This estimates
an upper bound for a layout that would also need to
apply the bias correction for the unsigned input,
convert the output and perform the initial and final
steps. Use one thread on the development CPU,
on its own with no simultaneous GPU benchmark.
The reference for an adoption decision is the
existing worker with the helper inactive.

The first EPYC screen reached about 0.46 TOPS on
one thread with eight rows, 32 columns and software
prefetch of the next panel. Check if using more of
the 32 vector registers helps. Keep 32-column weight
panels, and pack activations in groups of 24 rows to
compare 8, 12 or 6 rows with a single activation layout.
Measure a 192-row layer to keep the groups integral.
Include a 16-row, 16-column alternative in a separate
32-row layout if useful. Keep the CPU time under the
same limit for every test.

### Development CPU results

AMD EPYC 9654, Linux x86-64, GCC 13.3.0 with
native AVX-512 VNNI, on the host from
[pairedinput.md](pairedinput.md). These are isolated
CPU matrix products. No GPU telemetry, peak or audited
scores apply. The test uses a single calling thread.
Each set ran four sweeps in alternating directions,
six products per timing after a separate initial call.
The first variant in each executable matched 4,096
randomly sampled scalar dot products. The sums of all
output words agreed for the other variants too.

```
g++ -O3 -std=c++17 -Wall -Wextra -march=native check32.cpp -o check32
timeout -k2 25 ./check32 > data
g++ -O3 -std=c++17 -Wall -Wextra -march=native p32.cpp -o p32
timeout -k2 25 ./p32 > data
g++ -O3 -std=c++17 -Wall -Wextra -march=native p32b.cpp -o p32b
timeout -k2 25 ./p32b > data2
```

The first set kept the AMX order of 32 activation rows
by 64 bytes, the other two used 24 rows per group.
PF requests the next 32-column panel at L2 and spreads
its prefetches across the row blocks. In the 64-column
variant the same displacement reaches only the second
panel in the tile. The columns give median milliseconds,
TOPS per wall second and per thread second, full spread
relative to the median rate, and maximum thread time
divided by elapsed time on the rounded samples.

| Set | Tile | ms | TOPS | Thread TOPS | Spread % | Cores |
|---|---|---:|---:|---:|---:|---:|
| 1 | 8x32 | 19.139 | 0.44881 | 0.44883 | 0.120 | 0.99995 |
| 1 | 4x64 | 23.155 | 0.37097 | 0.37098 | 0.046 | 0.99996 |
| 1 | 8x32 PF | 18.795 | 0.45703 | 0.45708 | 0.315 | 1.00000 |
| 1 | 4x32 | 26.114 | 0.32895 | 0.32895 | 0.447 | 1.00000 |
| 2 | 8x32 | 14.331 | 0.44956 | 0.45000 | 0.552 | 1.00000 |
| 2 | 12x32 | 30.853 | 0.20881 | 0.20883 | 0.297 | 0.99997 |
| 2 | 8x32 PF | 14.345 | 0.44912 | 0.44922 | 0.227 | 0.99993 |
| 2 | 12x32 PF | 29.282 | 0.22002 | 0.22002 | 0.218 | 1.00000 |
| 3 | 8x32 | 14.353 | 0.44886 | 0.44888 | 0.844 | 1.00000 |
| 3 | 6x64 | 29.846 | 0.21585 | 0.21587 | 0.686 | 1.00000 |
| 3 | 8x32 PF | 14.332 | 0.44951 | 0.44954 | 0.752 | 1.00000 |
| 3 | 6x64 PF | 29.859 | 0.21576 | 0.21578 | 1.363 | 1.00000 |

The existing weight layout is suitable for the 8 by 32
approach with 16 accumulators. The alternatives with 24
accumulators lost over half the throughput. With 1.77
cores, a proportional extrapolation of the best
single-thread result is 0.81 TOPS before overhead. The
benefit would be less than 0.07% overall at 1,269 TOPS.
An extra model transfer of roughly 64 MiB could eat
most of this gain if it delayed the critical path.
Measure the cost of preparation separately. No operator
has changed in the ranked submission.

