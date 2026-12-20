# Tracing the combined handoffs

## Before measurement, 2026-12-19 UTC

Measure the full worker with Nsight Systems before changing code. The
[opening](tworeleases.md) now uses several dependent streams twice, and
both pairs can issue retries that should finish in a few microseconds when
no reader times out. Test for lost concurrency, especially at the final
group of each layer and during auxiliary work. A lost 100 µs per 12672
units could amount to roughly 0.4% on the full worker. Use one fresh
request per build with a common input and compare all output bytes to
ready43. This profiler run is for launch order, shape, kernel overlap and
relative timing within each grid. Use the independent rotating comparison
for actual throughput.

NVIDIA H100 NVL, default 310 W, driver 595.112.13, AMD EPYC 9654,
2026-12-19 UTC. On the same allocation as the [combined
worker](tworeleases.md). CUDA 12.8.93 except o88a and o88h with 13.4.92.
Nsight Systems is installed with the 2025.1.1 tools.

```
python3 - <<'PY' > request
import secrets
print("PARAMS d=4096 L=4 e=64 h=32 m=16")
print("RUN",secrets.token_hex(32),secrets.randbelow(1<<40),304128)
PY
export PATH=/opt/nvidia/nsight-compute/2025.1.1/host/target-linux-x64:$PATH
nsys --version | head -1
for f in ready43 p128a86 o128a88 o128f88 o128h88 o88a o88h; do
    echo "$f"
    timeout -k3 35 nsys profile --cuda-graph-trace=node --sample=none --cpuctxsw=none --trace=cuda --export=sqlite --force-overwrite=true -o "$f" /workspace/bin/"$f" <request > "$f.raw" 2> "$f.stderr" || { tail -5 "$f.stderr";exit 1; }
done
```

## Results

All seven runs had the same complete 304128-unit output, SHA-256
`509e618892ad01feedae844ebf8ac1fad8ad2e47624fe81be998be498ff5ba02`. For
each worker identify the final 24 grids by the start of feed_first. The
last 23 used a graph for the remaining work after the cooperative opening.
In the first one the weight waits require direct calls.

All values are medians in µs over those 23 graph grids, except next over
the 22 intervals. Grid starts at feed_first and ends at the last layer's
final kernel. Gap totals uncovered time within a grid on the primary and
side streams. Next is the interval to the following feed_first call,
including any digest work there. Columns 0 through 5 give durations of the
112-block grids in execution order. Lead is the time by which the 20 side
blocks finished before the central 112, positive when the side finished
first.

| Worker | Grid | Gap | Next | 0 | 1 | 2 | 3 | 4 | 5 | Opening lead | Last lead |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ready43 | 25057.59 | 7.42 | 10.66 | 6657.07 | 6078.44 | 6088.20 | 6220.97 | – | – | – | – |
| p128a86 | 25086.36 | 10.24 | 10.30 | 6591.47 | 6034.56 | 765.16 | 11197.85 | 443.81 | – | – | -14.91 |
| o128a88 | 24798.55 | 32.70 | 11.41 | 851.34 | 10896.34 | 750.86 | 751.02 | 11008.57 | 437.22 | 45.79 | -11.39 |
| o128f88 | 24958.45 | 35.58 | 11.95 | 855.66 | 11023.45 | 755.69 | 755.27 | 11063.99 | 438.69 | 46.24 | -11.26 |
| o128h88 | 24917.74 | 33.57 | 12.11 | 855.88 | 10978.81 | 754.76 | 754.86 | 11068.92 | 438.76 | 46.02 | -11.23 |
| o88a | 24918.95 | 30.88 | 11.34 | 855.85 | 10962.93 | 755.24 | 754.12 | 11091.80 | 437.93 | 45.92 | -9.82 |
| o88h | 24983.97 | 35.07 | 11.17 | 856.49 | 11005.01 | 756.01 | 754.82 | 11095.51 | 438.79 | 46.05 | -9.12 |

The control launched feed_first then three ordinary hidden products. The
projection worker launched feed_first and an ordinary product then the
prefix, concurrent group and suffix of layers three and four. The others
used the 17-step feed, cooperative pair, 16-step ending and the same three
launches for the last two products.

The two side launches started within 2.21 and 0.80 µs of the main grid by
the median. On the combined versions the opening side group finished about
46 µs early and the last side group about 9 to 11 µs late. No long
retries. Maximum times for again16, clear_suffix and finish on the
combined workers were 1.8, 3.3 and 1.6 µs over all 24 grids.

On some bundle boundaries the auxiliary digest started concurrently with
feed_first and took 948 to 965 µs. For one of these events in o128a88 the
embedding on the side began 103 µs after feed_first, and feed_side began
252 µs after it. The next cooperative group started about 1024 µs after
feed_first. Between other bundles the digest started 101 to 122 µs before
feed_first and occupied about 106 to 125 µs. Both formats can be seen with
the same worker. Wall time for a digest includes intervals when
higher-priority kernels are active. It cannot be counted directly as extra
work.

No evidence of serialized grid launches. The extra gaps and occasional
late side prefill could cost part of a percent, with no sign in this trace
that either one accounts for a large difference in worker speed. Keep
direct launches for the opening.
