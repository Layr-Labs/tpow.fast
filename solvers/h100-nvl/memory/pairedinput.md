# Sharing the generation of input bytes within one producer pair

## Hypothesis before editing, 2026-12-18

The cooperative first product in [mixed.md](mixed.md)
has each producer independently generate the entire
384-row input band. Each thread of a 384-thread block
can generate one 32-byte input block, covering 192 rows.
Let each producer also send the same bytes to the other
one making up the band. With three consumer warpgroups
we can complete the entire band with two 192-row visits.
The input is generated once and read by both blocks in
the pair. The goal is to reduce the 43,582 cycles of
active producer work measured in [six.md](six.md) by
4,000 cycles or more, enough to approach the eight-
producer performance even using six. The latter saves
two of 138 steps of the regular product, worth about
0.35% overall if no new costs appear.

In [study.md](study.md) pe2 generated the same 192 rows
separately in each block. Also pe0 used a cluster-wide
barrier after each 128 rows. Both lost to the duplicated
two-warpgroup path on eight isolated SMs. Here use one
handshake per 384 rows in the cooperative first product,
while allowing independent progress of the other pairs
and the other eight or ten blocks of consumers. Keep two
24 KiB banks so the next generation can begin before both
consumers of the previous band finish. Each producer
publishes both its local stores and its remote stores
before arriving at a barrier with its peer. Each peer
has a barrier initialized before the existing cluster
rendezvous, with exactly two arrivals per phase and a
local parity wait. The next phase cannot complete
until both have waited for the current phase and
finished the current input. A separate handoff protects
the global ring of results. Validate the original reader
schedules and the new interval lifetimes on the host
before running any experimental binary. Test on eight
and six producers. Use the existing device control,
release checks and an instrumented version separately.

Vary whether precomputation and the exchange start
before the global credit for reuse is in hand. No global
output may change until both credits and local input
are ready. Try two consumers, three layouts for the
two halves of the new input, a shorter wait hint and
the 135-step case with the 164-tile side assignment
from [six.md](six.md). With fewer than three groups
the same number of input blocks is generated and sent,
but 128 rows are consumed per step.

### Change to the barrier protocol before device testing

Skip all of the first versions wa and wb. With one
two-arrival barrier per CTA, a faster peer could arrive
again before the other CTA waited successfully. The
next phase would remain incomplete, but even its first
arrival could be too early under the [PTX rule on
primary phases](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-primary-phase).
The two-warpgroup versions wa8 and wa14 also spilled
four bytes in each direction and the six instrumented wb builds with six producers each
spilled eight bytes. No wa or wb code executed on a GPU.

Use two independent one-arrival barriers, one per
24 KiB bank, in each block. The peer sends the single
release and waits for the corresponding release from
the other side using a local acquire. Before sending
release j+2 it must receive release j+1. The peer cannot
send release j+1 until it has successfully waited for
release j and consumed input j. This also protects
the bank from premature overwrite. Test the same
assignments and check phase and buffer safety for all
interleavings of the pair. One fewer arrival and one
additional parity bit should have little effect
on the cycle target.

### Coverage and progress checks

```
g++ -std=c++17 -DQUAD=1 -O3 -Wall -Wextra check31.cpp -o check31 && ./check31
g++ -std=c++17 -O3 -Wall -Wextra dag31.cpp -o dag31 && ./dag31
python3 phases31.py
```

All eleven distinct coverage and producer assignments
passed. Each enumerated 840 settings, 14,192,640 tiles,
227,082,240 stages, and 1,370,112 to 1,382,400 local
and remote copies of 16 bytes each. The order calculation
and the checks of 16 output panels and all input addresses
were unchanged by the fix to the handshake. The dependency
graph additionally makes the new band in either producer
depend on the previous band of both producers in a pair.
Each of 35 orders completed for every schedule.

The independent interleaving model used a write, a
send, a successful wait, and a consume step per block
per input. The first design admits a send of the second
iteration when the other block has sent once but has
yet to perform its first successful wait. With two
banks the model explored up to 171 iterations per
block and 4,097 states, with no phase error, blocked
state or premature write. The sender and receiver
use the bank given by the low bit of their local
iteration and the next bit for its parity.

The variants are

| Code | Difference |
|---|---|
| wd0 | Eight producers, three consuming groups per block, generate after global credit |
| wd1 | Generate and exchange before waiting for global credit |
| wd2, wd3 | Like wd0, wd1 on ua8, six producers and two narrow readers sharing weights |
| wd4, wd5 | Same but the narrow readers share activations |
| wd6, wd7 | Shorter wait hint on wd1, wd3 |
| wd8, wd14 | Two groups consume 128 rows per step on wd3, wd1 |
| wd9, wd10 | On wd3 alternate producer assignments every 128 input blocks, or every input block |
| wd11 | Increase ordinary ring to nine slots on wd3 |
| wd12, wd13 | 135 steps with 33 extra bands and 8 narrow bands on wd3, wd5 |
| wd15 | Six narrow bands with the assignment of wd5 |

The wd codes use the two-barrier protocol. In wd0
each producer generates a contiguous half of the 768
input blocks.

### Compilation

```
"$root/bin/nvcc" -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
python3 ../poll19.py wd{0..7}.sass wd{9..13}.sass wd15.sass we0.sass we1.sass
```

Compiler CUDA 13.4.92, sm_90a. Skip wd8 and wd14
which each spilled four bytes. Of the we diagnostic
builds we2, we3, we4 and we11 each spilled eight
bytes. Exclude these from device testing. The 14
remaining wd variants plus we0 and we1 compiled
with 168 registers on feed_first, no spill or C751
diagnostic and no findings from the limited check
for register overlap across polling paths.

### Hardware and fresh control

H100 NVL at the provider default of 310 W, AMD EPYC
9654, driver 595.112.13, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. The AMD CPU had no AMX.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 82 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q31ctl | orig | 2 | 982.972 | 58.84 | 2.05 | 982.5 | 308.13 | 54 | 0x4 | 0.0097 | +0.000 | 0.000 |


### GPU checks and counts

```
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=8745 timeout -k2 43 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 ua8_0124563_8_0 ua9_0124563_8_0 wd0_0124563_8_0 wd1_0124563_8_0 wd2_0124563_8_0 wd3_0124563_8_0 wd4_0124563_8_0 wd5_0124563_8_0 wd6_0124563_8_0 wd7_0124563_8_0 wd9_0124563_8_0 wd10_0124563_8_0 wd11_0124563_8_0 wd12_0124563_8_0 wd13_0124563_8_0 wd15_0124563_8_0
for head in 0;do
echo "head $head"
RAND=43155 timeout -k2 32 /workspace/scope/clk17 7 8 "$head" up0_0124563_8_0 up8_0124563_8_0 we0_0124563_8_0 we1_0124563_8_0 | awk -v head=$head '{print head,$0}' >> data
done
```

All 16 compared implementations matched ua0 across
all 830,472,192 output bytes on each of 12 fresh
weight and bias cases. All timers produced the same
checksum, `2db37de0456117c6`. The table uses the
cycle and global timer markers of [six.md](six.md).
For the first four groups the columns give mean cycles
per iteration and final time in microseconds, taking
the median of eight runs. For producers the split is
active and waiting cycles. In we1 the global-credit wait
is inside the active interval and cannot be separated
with those markers. The side columns give the start
and end of the 16-block group and the mean cycles
and end time of the other four. Times refer to the
start of the main grid.

| Code | Four rows | Two rows | Octet | Narrow | Active / wait | Producer end | 16 | 4 |
|---|---|---|---|---|---|---|---|---|
| up0 | 50811 / 6891.8 | 50967 / 6908.4 | 50899 / 6798.1 | — | 43401 / 19055 | 6852.2 | 331.0 / 6531.9 | 49686 / 6532.1 |
| up8 | 54254 / 6971.8 | 54578 / 7004.4 | 54158 / 7011.7 | 53714 / 6545.3 | 43598 / 5530 | 6951.0 | 320.4 / 6116.5 | 49776 / 6310.1 |
| we0 | 51008 / 6758.6 | 50947 / 6751.9 | 50921 / 6648.0 | — | 45006 / 17619 | 6704.4 | 322.9 / 6384.3 | 49688 / 6383.0 |
| we1 | 50916 / 7037.6 | 50868 / 7032.7 | 50887 / 6915.2 | — | 62298 / 240 | 6972.5 | 333.8 / 6662.4 | 49688 / 6650.9 |

we0 and we1 are instrumented wd0 and wd1. up0 and
up8 are the diagnostics from the earlier work.
These samples do not report audited TOPS. For the
shuffled and reversed timing sweeps below, use the
same rate, spread and paired error definitions as
[six.md](six.md). They include the side launch and
exclude the remaining three large products and the
digest. CPU usage is reported only for the fresh
control above.

`RAND=81701 timeout -k3 90 /workspace/scope/rd11 25 22 0 ua0_0124563_8_0 ua8_0124563_8_0 ua9_0124563_8_0 wd0_0124563_8_0 wd1_0124563_8_0 wd2_0124563_8_0 wd3_0124563_8_0 wd4_0124563_8_0 wd5_0124563_8_0 wd6_0124563_8_0 wd7_0124563_8_0 wd9_0124563_8_0 wd10_0124563_8_0 wd11_0124563_8_0 wd12_0124563_8_0 wd13_0124563_8_0 wd15_0124563_8_0`

378 sensor samples for the job, median 1050.0 MHz, median 308.23 W, maximum 63.0 °C, mask 0x4. Checksum `1fd8e42051d22303`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 947.93 | 56.75 | 3.17 | +0.000 | 0.000 |
| 1 | ua8_0124563_8_0 | 932.86 | 55.84 | 4.05 | -1.709 | 0.207 |
| 1 | ua9_0124563_8_0 | 936.27 | 56.05 | 4.20 | -1.291 | 0.171 |
| 1 | wd0_0124563_8_0 | 949.26 | 56.82 | 4.06 | +0.131 | 0.181 |
| 1 | wd1_0124563_8_0 | 948.28 | 56.77 | 4.83 | +0.026 | 0.189 |
| 1 | wd2_0124563_8_0 | 933.98 | 55.91 | 3.62 | -1.690 | 0.211 |
| 1 | wd3_0124563_8_0 | 934.35 | 55.93 | 2.99 | -1.465 | 0.311 |
| 1 | wd4_0124563_8_0 | 933.30 | 55.87 | 3.36 | -1.673 | 0.172 |
| 1 | wd5_0124563_8_0 | 938.69 | 56.19 | 3.33 | -1.136 | 0.143 |
| 1 | wd6_0124563_8_0 | 949.09 | 56.81 | 4.34 | -0.068 | 0.233 |
| 1 | wd7_0124563_8_0 | 938.36 | 56.17 | 3.29 | -1.057 | 0.258 |
| 1 | wd9_0124563_8_0 | 937.40 | 56.11 | 3.50 | -1.269 | 0.168 |
| 1 | wd10_0124563_8_0 | 938.75 | 56.20 | 3.05 | -1.283 | 0.275 |
| 1 | wd11_0124563_8_0 | 921.13 | 55.14 | 3.50 | -3.019 | 0.141 |
| 1 | wd12_0124563_8_0 | 938.63 | 56.19 | 3.08 | -1.111 | 0.175 |
| 1 | wd13_0124563_8_0 | 943.52 | 56.48 | 4.09 | -0.744 | 0.180 |
| 1 | wd15_0124563_8_0 | 945.42 | 56.60 | 3.10 | -0.483 | 0.144 |

`RAND=95303 timeout -k3 55 /workspace/scope/rd11 29 46 0 ua0_0124563_8_0 wd0_0124563_8_0 wd1_0124563_8_0 wd6_0124563_8_0`

206 sensor samples for the job, median 1005.0 MHz, median 308.46 W, maximum 64.0 °C, mask 0x5. Checksum `af07b1f60d608913`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 944.71 | 56.55 | 5.96 | +0.000 | 0.000 |
| 1 | wd0_0124563_8_0 | 950.28 | 56.89 | 6.21 | +0.217 | 0.212 |
| 1 | wd1_0124563_8_0 | 944.56 | 56.54 | 10.48 | -0.202 | 0.242 |
| 1 | wd6_0124563_8_0 | 947.20 | 56.70 | 8.88 | +0.271 | 0.349 |

Revert the six-producer implementations. The fastest
one reached -0.483%, SE 0.144 versus ua0. The fewer
input calculations did not reduce work on the critical
path. In the eight-producer variant the measured active
work actually rose from 43,401 to 45,006 cycles. wd0
did show a small positive difference in the two timing
runs, +0.131% and +0.217%. Inconclusive at this noise
level. Keep the independent expansion in the worker.

