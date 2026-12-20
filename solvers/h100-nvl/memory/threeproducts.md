# Sharing two intermediate buffers across three products

## Hypothesis before editing, 2026-12-19 UTC

The independent [projection pair](projectedpair.md) and [middle
pair](combinedpair.md) each use the third layer. Test one simultaneous
schedule for layers 2, 3 and 4 and the full projection. A first full
activation buffer takes 792 MiB. Keeping two rows per wave in each of two
rolling buffers could remove a second round trip for roughly 44% of the
rows. If the second saving resembles the first one this could be worth
about 0.3 to 0.6% on the worker. There is substantial risk from a third 16
MiB weight matrix, fewer weight consumers in some clusters, the second set
of handoffs and a 386 or 387 step schedule compared to the ideal 384.
Measure against both the separate kernels and the established two-product
pipeline with a third kernel.

Use 48 blocks for three rows of the first product per cycle. The first two
rows continue directly to 32 blocks for the next product. The last row
joins the ordinary input for the tail. The second product feeds two rows
per cycle to the remaining 32 blocks in the 112-block grid. No credit
crosses to the side launches. Use two ordinary prefixes for the first two
layers, side work on the prefix regions of layers 3 and 4, and ordinary
tails for the latter two. Disjoint activation and return counters. Check
per-stage descriptors, partial sums, multicast masks, reused panels, row
coverage and the credit graph across all three layers before timing.

## Variations before the GPU check

The first four probes all compiled for sm_90a with no spill and 160
registers per thread in the cooperative kernel. The C++ placement test
passed all 140 cases with 7096320 tiles, 113541120 stages and 59028480
peer checks. Try also changing the read order of the three sets of
weights, by the three logical K offsets, the activation multicast from
five senders to four and the return point from the last four to the last
eight visits. The aim is to overlap weight demand with the data handoffs.
A 40 us reduction would amount to 0.2% on a group of three products. Keep
the 112-block launch, 234 production waves and ordered partial sums
constant.

The first prefix is 354 rows of 192 tokens. The next 234 rows go to the
tails. The remaining 468 rows use both rolling buffers with rows anchored
at 588 and 589. Prefix 2 rows cover every side and startup request for
layer 4. The side launches cover S and T rows of layers 3 and 4. The table
gives prefix and tail times in iterations on the large groups, side blocks
for layer 3, number of iterations of the second and third cooperative
groups, the predicted total number of iterations, K starting panels for
each group, number of activation senders for three-row groups, and number
of protected final visits.

| Module | Pre 1 | Pre 2 | Tail 2 | Tail 3 | Side | S | T | C | H | Sum | K | Senders | Protected |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|
| tri58a | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/16/0 | 5 | 4 |
| tri58b | 43 | 16 | 34 | 56 | 12 | 172 | 118 | 236 | 238 | 387 | 0/16/0 | 5 | 4 |
| tri58c | 43 | 22 | 35 | 50 | 8 | 117 | 172 | 235 | 236 | 386 | 0/16/0 | 5 | 4 |
| tri58d | 43 | 15 | 35 | 57 | 12 | 175 | 114 | 235 | 236 | 386 | 0/16/0 | 5 | 4 |
| tri58e | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/0/16 | 5 | 4 |
| tri58f | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/16/16 | 5 | 4 |
| tri58g | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/10/22 | 5 | 4 |
| tri58h | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/16/0 | 4 | 4 |
| tri58i | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/16/0 | 5 | 8 |
| tri58j | 43 | 16 | 34 | 56 | 12 | 172 | 118 | 236 | 238 | 387 | 0/16/0 | 5 | 8 |
| tri58k | 43 | 23 | 34 | 49 | 8 | 115 | 176 | 236 | 238 | 387 | 0/0/0 | 5 | 4 |
| tri58m | 43 | 22 | 35 | 50 | 8 | 117 | 172 | 235 | 236 | 386 | 0/16/0 | 5 | 8 |

Verify with `g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links58a.cpp -o
links58a && ./links58a` for the first four, substituting links58b for
links58a for the other eight. Check the real constexpr layout functions,
the occupied slots before every transfer, the projection addresses and all
forward and return dependencies. Include the input lookahead at the end of
each cycle and the return before the last L input transfers. Check that
the retained addresses remain disjoint from all incoming writes until the
next return.

The extra eight schemes passed all 280 host cases with 14192640 tiles,
227082240 stages and 118218240 peer checks. The controls trsep, trmid and
trlast couple the ordinary kernels with pairfour, troll12 and prhead1
respectively. This gives either three separate products, the worker's
middle pair followed by the projected product, or an ordinary product
followed by the projected pair. Every version clears all projection words
and includes the projection reduction in timing, with three 4096-square
products counted. Build modules as in
[projectedpair.md](projectedpair.md), adding the standalone driver

`nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Xptxas=-v rd58.cu -L "$root/lib" --cudart shared -ldl -o ../bin128/rd58`

The driver compares all 25952256 projection bytes with trsep across fresh
inputs, including new weights and biases, and poisons both intermediate
buffers independently before checking. All measurements here are
development probes.

Twelve sm_90a modules using CUDA 12.8.93. All had zero spills and no stack
frames or C7519. Register count 160 on the cooperative kernel except
tri58f and tri58k using 161. All had ten YIELD instructions. The static
check used for [the handoff](handoff.md) reported no suspect paths on
these builds.

## Measurements

H100 NVL at the provider's 310 W limit, driver 595.112.07, Xeon Platinum
8452Y. First ran the original fdb2f20 worker with `REPS=1 UNITS=4194304
WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`.
Median 984.810 TOPS, 58.95% of peak, spread 0.173% over two calls. Median
960 MHz, 308.74 W, maximum 46 C, throttle mask 0x4 and maximum 1.7418 CPU
cores with the host assist enabled. For the device tests `timeout -k3 62
/workspace/scope/weights8 10 6 582502 1 48 > data` picked 0124563 in all
ten passes.

Every scheme matched on the first input and five fresh inputs with graphs.

`VERIFY=1 RAND=588672 timeout -k2 30 /workspace/scope/rd58 1 5 1 trsep_0124563_8_0 trmid_0124563_8_0 trlast_0124563_8_0 tri58a_0124563_8_0 tri58b_0124563_8_0 tri58c_0124563_8_0 tri58d_0124563_8_0 tri58e_0124563_8_0 tri58f_0124563_8_0 tri58g_0124563_8_0 tri58h_0124563_8_0 tri58i_0124563_8_0 tri58j_0124563_8_0 tri58k_0124563_8_0 tri58m_0124563_8_0`

Tables use median effective TOPS, percent of 1670.5 peak, full spread as
percent of median and mean percent change of consecutive forward and
reverse pairs relative to the first module. SE is in percentage points.
CPU use is not sampled in the kernel tests.

`RAND=587632 timeout -k3 121 /workspace/scope/rd58 16 14 1 trsep_0124563_8_0 trmid_0124563_8_0 trlast_0124563_8_0 tri58a_0124563_8_0 tri58b_0124563_8_0 tri58c_0124563_8_0 tri58d_0124563_8_0 tri58e_0124563_8_0 tri58f_0124563_8_0 tri58g_0124563_8_0 tri58h_0124563_8_0 tri58i_0124563_8_0 tri58j_0124563_8_0 tri58k_0124563_8_0 tri58m_0124563_8_0`

423 samples, 945.0 MHz, 309.34 W, 57 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| trlast_0124563_8_0 | 997.51 | 59.71 | 3.20 | +0.278 | 0.281 |
| trsep_0124563_8_0 | 999.62 | 59.84 | 2.23 | +0.000 | 0.000 |
| trmid_0124563_8_0 | 994.19 | 59.51 | 2.89 | -0.023 | 0.194 |
| tri58d_0124563_8_0 | 926.48 | 55.46 | 2.70 | -7.033 | 0.215 |
| tri58k_0124563_8_0 | 927.69 | 55.53 | 2.37 | -7.072 | 0.190 |
| tri58g_0124563_8_0 | 925.02 | 55.37 | 2.67 | -7.144 | 0.115 |
| tri58c_0124563_8_0 | 923.22 | 55.27 | 2.48 | -7.183 | 0.114 |
| tri58a_0124563_8_0 | 922.53 | 55.23 | 2.12 | -7.253 | 0.155 |
| tri58e_0124563_8_0 | 922.97 | 55.25 | 2.11 | -7.321 | 0.177 |
| tri58f_0124563_8_0 | 921.46 | 55.16 | 2.53 | -7.326 | 0.165 |
| tri58b_0124563_8_0 | 922.86 | 55.24 | 2.62 | -7.356 | 0.169 |
| tri58h_0124563_8_0 | 920.85 | 55.12 | 1.87 | -7.505 | 0.160 |
| tri58m_0124563_8_0 | 919.49 | 55.04 | 3.52 | -7.655 | 0.176 |
| tri58j_0124563_8_0 | 909.88 | 54.47 | 3.01 | -8.381 | 0.240 |
| tri58i_0124563_8_0 | 909.41 | 54.44 | 1.71 | -8.523 | 0.191 |

Memcheck passed with zero errors for the initial and additional input. The
graph comparison using every arrangement also passed, covering 420
schedules and the ordinary reference.

```
VERIFY=1 DIRECT=1 RAND=584662 timeout -k2 50 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd58 1 1 1 trsep_0124563_8_0 trmid_0124563_8_0 trlast_0124563_8_0 tri58a_0124563_8_0 tri58b_0124563_8_0 tri58c_0124563_8_0 tri58d_0124563_8_0 tri58e_0124563_8_0 tri58f_0124563_8_0 tri58g_0124563_8_0 tri58h_0124563_8_0 tri58i_0124563_8_0 tri58j_0124563_8_0 tri58k_0124563_8_0 tri58m_0124563_8_0
args=(trsep_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for i in a b c d e f g h i j k m; do args+=("tri58${i}_${o}_8_0"); done
done
VERIFY=1 RAND=582402 timeout -k2 55 /workspace/scope/rd58 1 1 1 "${args[@]}"
```

Dead end. The best simultaneous three-layer schedule tri58d lost 7.033%,
SE 0.215, against three ordinary products, or 7.010%, SE 0.277 against the
middle pair followed by the last product. Return time, weight offsets and
sender count did not reverse that loss. Clock samples at 200 ms intervals
do not resolve 20 ms grids. Do not assign a specific number of cycles or
cache misses to the decline. Retain the middle pair.
