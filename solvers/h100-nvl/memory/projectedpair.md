# Rolling activation buffer before projection

2026-12-19, fdb2f20 and the middle-layer pair. The checks using `python3
tools/check-repo.py`, TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh
solvers/h100-nvl tests/vectors/tpow-v1.json 2, the 35-case placement test
and TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a
build/middle50-sm90a passed. The staged build's cuobjdump -sass and the
certified 12.8 binary matched after dropping identifier lines and
normalizing the path-dependent anonymous namespace token. SHA256 of
normalized disassembly
55f09cfa2f9a810c047ed557316205d0d46649cfbf4c5df996fbba15124a6107.

Hypothesis before edits. Rolling columns saved 1.4% on two ordinary middle
products in isolation. If the second product projects its outputs,
bypassing one write and read to HBM for 594 of 1056 rows should still save
about 60–180 us per 202752-row batch. The second product does extra work
and could become the bottleneck, so measure paired vs consecutive
schedules including the entire projection and clearing all partial sums.
Keep all 16 columns of products and the signed modular accumulation. Check
the full 25952256-byte projection buffer using arbitrary fresh inputs
before comparing throughput. Use separate scratch storage for credits.
Hold the final A stage through the projection bulk read, including for all
multicast peers. Sweep the return lag, lead and multicast variant to
measure sensitivity.

## Checks and rental

Compiled rd54 and ten sm_90a modules using 12.8.93 and 13.4.92, with -O3
-std=c++17 -arch=sm_90a -lineinfo, the same include paths as the earlier
probes, --cudart shared and -Xptxas=-v. The modules use
--expt-relaxed-constexpr -Xcompiler=-fPIC -shared. All had zero spills and
zero stack frames, no C7519. Used only 12.8.93 on this NVL. Cooperative
register counts were 158 or 159 there. The C++ placement test (g++
-std=c++17 -O3 -Wall -Wextra -I solvers/h100-nvl links54c.cpp -o links54c
&& ./links54c) checked 210 layout / buffer combinations. All passed,
covering 7096320 tiles, 113541120 stages and 32256000 peer checks
including the producer / consumer dependency order and output bounds.

NVIDIA H100 NVL at 310 W, driver 570.195.03, EPYC 9454. All results here
are development probes. Untouched fdb2f20 worker first, `REPS=1
UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u
/workspace/mirror.py orig`. The two independent full calls gave 1033.9296
and 1001.7215 TOPS, median 1017.826 (60.93% of peak), spread 3.164%,
median 997.5 MHz, 308.69 W, 79 C max, mask 0x4, 0.008 cores max. `timeout
-k3 62 /workspace/scope/weights8 10 6 545623 1 48 > data` picked 0145236
on ten of ten repeats.

The control prhead0 runs two ordinary products. The suffix uses projection
in every module. prhead1 uses the 20-column intermediate of
combinedpair.md, four trailing columns held at credit return, two rows of
lead per reader. prhead2 uses eight trailing columns. prhead3 and prhead4
use one row of lead with four and eight trailing columns respectively.
prhead5 posts once per CTA. prhead6 relays the last weight. prhead7
changes the split of activation panels. prhead8 changes inner unrolling.
prhead9 uses two whole rows of buffering per reader. The projection buffer
is cleared inside each call. Every variant matched the entire projection
on five fresh inputs, including the initial comparison.

`VERIFY=1 RAND=548132 timeout -k2 50 /workspace/scope/rd54 1 4 1 prhead0_0145236_8_0 prhead1_0145236_8_0 prhead2_0145236_8_0 prhead3_0145236_8_0 prhead4_0145236_8_0 prhead5_0145236_8_0 prhead6_0145236_8_0 prhead7_0145236_8_0 prhead8_0145236_8_0 prhead9_0145236_8_0`

Timing uses the same hidden-only numerator for every variant. It includes
projection time in the denominator. The table shows median TOPS, percent
of 1670.5, full range as a percentage of the median, mean change in
consecutive forward / reverse pairs and standard error of these paired
differences in percentage points. CPU and official spread are not
available for a CUDA event probe.

First screen shows a noisy loss on all nine. Before the instrumentation
change, test whether extra projection work on the consumers induces credit
stalls. Compare the cycles in the main producer and consumer groups to
each of the consecutive layers and the twenty side blocks. A difference of
500 cycles per iteration across 200 iterations would correspond to about
100 us here. Sample both cycle and time counters for each block away from
the output and do not include instrumentation in worker code.

`RAND=541728 timeout -k3 87 /workspace/scope/rd54 24 12 1 prhead0_0145236_8_0 prhead1_0145236_8_0 prhead2_0145236_8_0 prhead3_0145236_8_0 prhead4_0145236_8_0 prhead5_0145236_8_0 prhead6_0145236_8_0 prhead7_0145236_8_0 prhead8_0145236_8_0 prhead9_0145236_8_0`

244 samples, 945.0 MHz, 300.53 W, 85 °C, mask 0x25.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0145236_8_0 | 921.15 | 55.14 | 14.04 | +0.000 | 0.000 |
| prhead9_0145236_8_0 | 921.37 | 55.16 | 14.68 | -0.387 | 0.455 |
| prhead4_0145236_8_0 | 918.97 | 55.01 | 18.82 | -0.518 | 0.792 |
| prhead7_0145236_8_0 | 921.19 | 55.14 | 16.19 | -0.537 | 0.860 |
| prhead3_0145236_8_0 | 919.21 | 55.03 | 16.54 | -0.694 | 0.465 |
| prhead5_0145236_8_0 | 911.09 | 54.54 | 16.17 | -0.791 | 0.417 |
| prhead1_0145236_8_0 | 897.03 | 53.70 | 17.40 | -0.932 | 0.758 |
| prhead6_0145236_8_0 | 909.60 | 54.45 | 16.40 | -1.138 | 0.472 |
| prhead8_0145236_8_0 | 916.56 | 54.87 | 18.37 | -1.184 | 0.554 |
| prhead2_0145236_8_0 | 906.86 | 54.29 | 18.06 | -1.612 | 0.635 |

`VERIFY=1 DIRECT=1 RAND=5491821 timeout -k2 82 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd54 1 1 1 prhead0_0145236_8_0 prhead1_0145236_8_0` passed with zero direct-launch memcheck errors. With `VERIFY=1 RAND=549332 timeout -k2 36 /workspace/scope/rd54 1 2 1 prhead0_0145236_8_0` followed by all 35 orders in schedule order, each with prhead1, prhead7 and prhead9 as NAME_ORDER_8_0, all 105 placements matched the control on all three comparisons.

`RAND=544710 timeout -k3 101 /workspace/scope/rd54 40 18 1 prhead0_0145236_8_0 prhead1_0145236_8_0 prhead7_0145236_8_0 prhead9_0145236_8_0 prhead4_0145236_8_0`

322 samples, 810.0 MHz, 276.51 W, 85 °C, mask 0x25.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0145236_8_0 | 824.41 | 49.35 | 11.53 | +0.000 | 0.000 |
| prhead9_0145236_8_0 | 821.12 | 49.15 | 9.39 | -0.782 | 0.184 |
| prhead1_0145236_8_0 | 814.97 | 48.79 | 18.15 | -0.822 | 0.250 |
| prhead7_0145236_8_0 | 813.35 | 48.69 | 20.54 | -0.828 | 0.452 |
| prhead4_0145236_8_0 | 816.85 | 48.90 | 9.30 | -1.205 | 0.170 |

## Instrumented cycles

`STAMPS=1 RAND=542559 timeout -k2 44 /workspace/scope/rd54clk 15 14 1 prtime0_0145236_8_0 prtime1_0145236_8_0 prtime7_0145236_8_0 prtime9_0145236_8_0 >data`

Each prtime module is the matching prhead module with a thread-zero cycle
counter and global timer pair at tile boundaries. The diagnostic driver
compared their projection buffers as usual. The control includes both
consecutive products. The other probes record just the cooperative kernel
and side blocks. Numbers are medians over fourteen repeats and all
relevant groups. Columns after the group name are number of samples, mean
tile cycles, slowest block's mean cycles, first and second interior mean,
first tile, median tile, p99 tile and MHz inferred from cycles and local
wall time.

```
prtime0 control 98 50358 50360 49807 50887 53798 50350 51522 959
prtime0 side 14 50340 50406 49770 50872 54378 50410 51517 958
prtime1 C 42 53183 53184 53194 53192 54362 53138 54598 1005
prtime1 P 56 53413 53416 53180 53190 53817 53156 54339 1005
prtime1 side 14 50906 50956 50879 50884 55464 50874 51347 1004
prtime7 C 42 53266 53266 53284 53280 54327 53250 54394 1005
prtime7 P 56 53484 53487 53260 53250 54044 53240 54326 1004
prtime7 side 14 50910 50963 50886 50887 55366 50876 51388 1004
prtime9 C 42 51000 51000 50976 51015 53956 50956 52448 975
prtime9 P 56 51226 51229 51170 51162 53828 51170 53350 975
prtime9 side 14 50914 50966 50877 50898 56338 50874 51340 974
```

Dead end for this schedule. Every mean comparison was negative in both
timing runs. This NVL throttled at 85 C, so avoid inferring precise
effects on the ranked board. The ordinary main groups needed 49807 and
50887 cycles in the two interior segments. Even prtime9 had producers
around 51170 cycles and consumers around 51000 cycles. The short rolling
schedules ran at higher measured frequency but cost approximately 53200
cycles in the interior, enough to offset the apparent frequency gain.
Their side blocks still took about 50900 cycles. Keep separate projection
and retain only the middle pair in the worker. Further tests should
address the dependence between publication and the last projection stage
or change the distribution of work.

## Repeat on a second board

The new NVL from [embeddingpair.md](embeddingpair.md) ran the same 12.8
binaries on 570.195.03 with a lower peak temperature and no 0x20 flag. The
order selected by the weight probe was 0145623. Revisit the initially
negative result here. `VERIFY=1 RAND=548903 timeout -k2 15
/workspace/scope/rd54 1 4 1 prhead0_0145623_8_0 prhead1_0145623_8_0
prhead7_0145623_8_0 prhead9_0145623_8_0 prhead4_0145623_8_0` passed five
full comparisons. The same 18 measured rounds as above used 49 instead of
40 launches per round.

`RAND=543761 timeout -k3 121 /workspace/scope/rd54 49 18 1 prhead0_0145623_8_0 prhead1_0145623_8_0 prhead7_0145623_8_0 prhead9_0145623_8_0 prhead4_0145623_8_0`

332 samples, 1050.0 MHz, 308.25 W, 68 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead7_0145623_8_0 | 1006.80 | 60.27 | 2.07 | +2.131 | 0.128 |
| prhead1_0145623_8_0 | 1007.21 | 60.29 | 1.09 | +2.048 | 0.076 |
| prhead4_0145623_8_0 | 1003.73 | 60.09 | 2.12 | +1.846 | 0.099 |
| prhead9_0145623_8_0 | 1003.29 | 60.06 | 1.18 | +1.598 | 0.071 |
| prhead0_0145623_8_0 | 986.70 | 59.07 | 1.44 | +0.000 | 0.000 |

This reverses the earlier conclusion for this board. The highest mean gain
over the two independent products was 2.131%, SE 0.128. The difference
between prhead7 and prhead1 is small. They differ only in activation
senders. Use the on-board timing of the middle product pair to assess
whether allocating the shared layer to the final pair could help.

Same session, `VERIFY=1 RAND=555842 timeout -k2 12 /workspace/scope/rd46 1
3 0 pairfour_0145623_8_0 trio0_0145623_8_0 troll12_0145623_8_0` passed
four complete comparisons, followed by the same middle-layer probes from
[rollingcolumns.md](rollingcolumns.md).

`RAND=559745 timeout -k3 74 /workspace/scope/rd46 51 16 0 pairfour_0145623_8_0 trio0_0145623_8_0 troll12_0145623_8_0`

191 samples, 990.0 MHz, 308.61 W, 66 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| troll12_0145623_8_0 | 992.90 | 59.44 | 1.35 | +0.522 | 0.087 |
| pairfour_0145623_8_0 | 987.30 | 59.10 | 1.08 | +0.000 | 0.000 |
| trio0_0145623_8_0 | 986.16 | 59.03 | 1.58 | -0.030 | 0.097 |

All four projected variants were faster in all nine pairs on this board.
With the middle pair ahead by only 0.522% on the same board, a full-worker
comparison of the two placements is warranted. Repeat the functional
checks on any worker candidate. These tests are isolated products.
