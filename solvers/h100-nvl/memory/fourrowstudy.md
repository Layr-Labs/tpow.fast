# Revisiting a stationary four-row grid, 2026-12-20 UTC

## Official comparisons

The 04:06 UTC Yukon snapshot included 450 submissions,
413 scored. For all 183 scored runs submitted since the
start of December 19 I checked official status, function,
units, operations, conformance count, audits and the score
recalculated from the median of the five measured times.
The fastest single measured trial in this group was
7.14549255 seconds, in ce089314. The promotion margin
against 1269.331 requires about 7.102089 seconds.

The following runs used H100 NVL at 400 W with driver
595.112.07 and CUDA 13.4.92. I matched the public archives
to their SHA-256 values, checked the report, binary and
tree hashes against provenance, then checked all seven
times, 1,026 audits per trial with zero failures, and the
measured metrics against the CLI response. All had
throttle mask 0x4. Mcycles is the median of the five
products of duration and mean SM clock from the reported
samples, in millions. It is an estimate across the entire
call, including work outside the products.

| Entry | TOPS | Peak % | Spread % | MHz | W | °C | Cores | Mcycles |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [b2bca8b4, 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50569409337) | 1260.485 | 75.4556 | 0.7451 | 1382.96 | 355.71 | 66 | 1.97256 | 9944.6 |
| [cdd72e2a, 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50572264857) | 1259.488 | 75.3959 | 0.9955 | 1386.48 | 353.58 | 65 | 1.97404 | 9969.0 |
| [a0cbc12b, 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50575678065) | 1257.959 | 75.3043 | 0.6817 | 1383.56 | 354.99 | 65 | 1.97303 | 9951.3 |
| [ce089314, 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50577126864) | 1263.785 | 75.6531 | 0.5480 | 1390.50 | 354.78 | 65 | 1.97240 | 9975.6 |
| [712db4c6, 0x471](https://github.com/Layr-Labs/tpow.fast/actions/runs/50577825044) | 1233.840 | 73.8605 | 0.4182 | 1368.11 | 355.55 | 65 | 1.97492 | 10039.2 |
| [f70e021d, AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50578407540) | 1263.479 | 75.6348 | 0.5682 | 1388.81 | 354.86 | 64 | 1.96242 | 9958.7 |

For cdd72e2a, a0cbc12b, ce089314 and f70e021d all ten
top-level files matched the public manifests. The last two
both use four-row clusters. Their schedules, channel order,
device helpers and wire format match each other. Their host
and input implementations differ. They are related designs,
so the 0.306 TOPS difference cannot isolate any one change.
The only top-level source change from a0cbc12b to ce089314
enables a placement option. This comparison gives 5.826
more TOPS on the latter, with 6.94 MHz higher median clock
and about 24.3 million more sampled cycles. The observations
are consistent with some benefit in clock behavior. They
are independent runs with distinct seeds and temperatures.
No topology measurement or hardware identifier is in
the new implementation. The membership of the two bands
is selected by timing the actual dense product.

## Mapping

Follow up [the static layout](panels.md) and
[the four-visit experiment](fourvisitsresult.md).
The latter changed weight columns on most visits.
Restore a fixed column on each main and middle block
including the W5 slice. Seven 16-block clusters cover
all columns of a strip four rows tall and columns 0
through 11 of another. Each row has 192 activation
vectors. Four of the seven groups share the first
strip. The other three share the next strip with one
eight-block cluster on columns 12 and 13 and four
two-block clusters on columns 14 and 15. The last two
pairs sweep the extra rows as before. With portable
clusters one eight-block group covers the same two
columns of four rows throughout. No reassignment is
needed for the portable case.

Instead of two 32 KiB transfers, four senders divide
the two W panels into 16 KiB pieces. X now uses four
12 KiB transfers on the main grid and two 24 KiB
transfers on the middle grid. The two retained steps
apply to W between turns. For the main grid the
ordinary total of requested X and W bytes drops from
7,623 MiB to 5,827.5 MiB. The middle drops from 640.5
to 608.25 MiB. With the side, the total changes from
10,185.9375 to 8,358.1875 MiB excluding bias. That
is 17.94 percent fewer source bytes. The number of integer
products and the delivered payload of each
active block are unchanged. Cache-line hits, writebacks
and interconnect arbitration remain unmeasured.

## Timing actual layouts

In the existing zero-seed warmup, use one whole grid.
With its two activation pages, the third hidden product
takes page zero as input and page one as output. Replay
only that product with the same model. Each candidate
is a permutation of the whole clusters. The innermost
rank is unchanged for the multicast mask and remote
credit. CUDA events span all 132 blocks from the main
stream fork to its join with the two other streams.
The completed output goes to the same scratch page as
in warmup. Nothing touches the first host digests,
partial buffer or input-order workspace. Only the
chosen order word is used by subsequent calls.

There are 35 ways to choose four main clusters from
seven. Visit all of them in one coprime-stride sweep
and its reverse. Advance the four best remaining
candidates together with identity and the earlier
fixed 0124563 ordering from [panels.md](panels.md).
Time this set in four further sweeps. Select the least
sum of the middle two durations, breaking ties in
favor of the prior layout. The 94 full ordinary
products are part of initialization before graph
capture. Portable execution skips the search.

The extracted selector passed all 35 known-best
locations in two models including a late timing in
the final. It rejected errors at all 568 fallible
measurement calls exercised in the simulation. The
tie selected the prior layout and the fallback skipped
the event calls. In a separate check I added random
jitter, a linear slowdown and outliers. With an
assumed separation of 0.3 percent the method recovered
the best order in 97.67 percent of 4,000 synthetic
traces at 0.1 percent jitter and only 42.85 percent
at 0.3 percent jitter. This can miss small effects.
There is no deployment timing estimate in those tests.

## Compilation and exclusions

The first generation script expected another indentation
level in the descriptor setup. Corrected the match before
compilation. Screened 48 combinations of 4 by 4 joint
and independent issue, fixed or variable route,
0 or 16 panel shift between strips, descriptor broadcasts
and multicast mask handling. 23 passed the 13.4.92 check
on both main paths. Six additional 12.8.93 main builds
passed. Of 13 middle cases, eight passed the 13.4.92
screen. In particular f2349 would have been unsafe to
select by its main loop alone. The 4 by 2 projection
spilled one word in its full build. Do not select it.

f2373 is the joint issue version of f2337, with selection
during warmup, a phase shift of 16 for the second strip
and retained W5. f2374 applies selection to f2367, with
two issuers and a common phase. f2373 uses the same
release protocol as s1971. The main ordinary and projection
bodies have 465 and 507 static instruction slots for the
four-stage unroll on CUDA 13.4.92. Both toolchains report
161 and 168 registers. Both candidates have 31 kernels
and no stack or local memory. 12.8.93 inserts warpgroup
arrivals in projection. The 13.4.92 build reported no
C751x diagnostics. f2373 and s1971 have 23 common kernel
names of which 19 are byte-identical on each toolchain.
Eight entry names change with the new cluster shapes.

## Coverage

Host validation used GCC 13.3.0. No local GPU, driver,
score, peak fraction, clock, spread, temperatures,
power or CPU utilization are available. The auxiliary
checks ran in scratch directories outside the ranked
tree. I fixed a name collision with std::count and one
with std::empty and supplied the grid size constant to
the standalone test before the following checks.

The placement replay for f2373 covered all 35 assignments,
two launch modes and all 128 step counts. The 8,960
layouts produced exactly 76,231,680 distinct output tile
visits within their respective launches. The separate
transfer replay visited both epilogues and all 64,438,272
stage requests including 63,438,848 partial-grid requests.
It checked input and weight addressing, phase counts, bias
banks, multicast masks, W reuse, head reuse and coverage
of each receiver in 2 KiB units. It rejected all 12
injected errors. A dependency graph check on the joint
path counted 2,831,664 reuse edges, 891,344 copies
and 10,868,736 vertices for the projection. The separate
version had 3,070,624 reuse edges. All four cycle controls
were detected for each design. The extracted stream
schedule of f2373 covered 811,008 cases with ten caught
negative controls. The dense host calculation matched
eight public digests, six intermediate prefixes, three
Rust comparisons and all 512 public outputs.

```bash
yukon submissions --all --json
python3 recent.py dec20q0406 cdd q1972 ch2 v38 p2023 ch3 ch4 a2077 ab4
python3 readpublic20.py ch4
python3 readpublic20.py ab4
python3 f2325gen.py
bash fprobe.sh f2337 13
bash fmprobe.sh f2349 13
python3 f2373gen.py 2373 f2337
python3 f2373gen.py 2374 f2367
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/f2373" sm_90a "$v/v12/f2373-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/f2373-art/build.sh" rf129
g++ -std=c++17 -march=native -If2373 -O3 -fsanitize=undefined,bounds -fno-sanitize-recover=all fselecttest.cpp -o fselecttest
./fselecttest
bash fcheck.sh f2373 f2374
g++ -If2373 -DFJOINT -std=c++17 -march=native -O3 -fsanitize=undefined,bounds -fno-sanitize-recover=all fgraph.cpp -o f2373graph
./f2373graph
./f2373stream
bash fmath.sh f2373
```
