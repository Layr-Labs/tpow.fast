# Keeping weight panels in distributed shared memory

## Hypothesis before editing, 2026-12-19 UTC

The ordinary 4 by 4 stationary kernel reuses 4 of 32 weight panels between
tiles. Each column has four blocks issuing 16 KiB weight halves per K256
visit and sharing them. With K128 and 2 slots of 56 KiB, there is space
for another 96 KiB of weights per block. Use this to retain 12 whole
panels in the four blocks of a column, three in each. Four rows per
cluster means the activation transfer can still reach all four
destinations if rows request different panels. For the twelve resident
panels schedule the four rows to visit different K values by XOR with
their local index. A permutation of four senders can supply one 32 KiB
panel per row by shared-to-shared bulk copies, with a choice of direct
access on three of the visits. As in the original loop keep the last two
slots of weights for the first two steps of the next tile. In steady state
the fraction of weight panels reaching the main kernel from global memory
would fall from 28/32 to 18/32, saving 80 KiB of L2 reads per block per
output tile. This might help the power-limited run by a percent or more if
distributed transfers, shorter stages and more frequent waits are cheap
enough.

Prior [K128 tests](frontier.md) on two rows lost over 1%. [Moving
activations between products](peerbulk.md) lost about 10% on two rows,
with different weight sets every other product, a different communication
geometry and no persistent weights. Here the weights stay fixed on four
rows and the same output layout, offset, load masks and empty
notifications as the four-row control are used. Include the two-slot
control with no persistent panels to measure the cost of the new schedule
by itself. Compare cycles and output bytes on the ordinary hidden product
before considering other layers.

## Panels, placement and checks

Use two shared slots of 56 KiB, each with a 24 KiB activation matrix and
32 KiB of weights, followed by up to three saved weight panels. For visit
t from 0 to 31 use panel (t+2) mod 32, XOR 2 on odd tile numbers. This
exchanges the panels of the first and last two visits on each turn. The
first 4g visits starting at t=2 for g saved panels per rank get an
additional XOR with the local rank within the column. This leaves each set
of four visits complete, even on odd tiles. Add the normal phase modulo 32
last. For a saved weight, the sender uses the same slot number on all four
ranks and sends the panel to its own rank XOR the low two bits of the
panel number before adding the phase or the rank. Otherwise keep the
normal four-way multicast in 6 and 8 KiB slices for X and W respectively,
with a weight reuse on the first two visits of subsequent tiles. X always
travels by multicast. The same 7 ranks acknowledge each slot.

```
g++ -std=c++17 -Wall -Wextra -O3 check80.cpp -o check80 && ./check80
OK 262144 tiles 8388608 stages 1376256 shared transfers 196608 local 520192 slot reuse
```

All even phases, all 128 tiles per rank, zero through three saved panels
per rank, both with and without direct access to the local panel. Checked
by reconstructing each receiver's activation and weight panel from the
senders and the two prior slot values, checking equality, arrival byte
counts, local indices and the full mask of visits for each tile.

Built as for [sharedend.md](sharedend.md) using CUDA 12.8.93, with sx0
from [weightgroups.md](weightgroups.md) for all but the main launch of the
ordinary product. The other 20 blocks still use K256. There were no
spills, C751x diagnostics or suspected uniform register conflicts at
waits. Every main loop has four integer matrix instructions per unrolled
step. The default unroll factor is four and the third warpgroup keeps two
steps in flight on even steps. Local means the rank that owns the panel
uses it in place. Otherwise it sends a bulk copy even to itself.

| rw80 suffix | Panels per rank | Local | Registers | Change |
|---|---:|---|---:|---|
| a | 0 | n/a | 156 | Two-slot control |
| b | 3 | No | 155 | All transfers |
| c | 3 | Yes | 158 | Default |
| d | 1 | Yes | 157 | Four shared panels |
| e | 2 | Yes | 158 | Eight shared panels |
| f | 3 | Yes | 155 | Drain every step |
| g | 3 | Yes | 156 | Second and third keep two steps |
| h | 3 | Yes | 158 | Request weights first |
| i | 3 | Yes | 154 | Unroll twice |
| j | 3 | Yes | 161 | Unroll eight times |
| k | 3 | No | 157 | Request weights first |
| l | 3 | No | 154 | Drain every step |

## Device checks

H100 NVL at the default 310 W, driver 595.112.07, Xeon Platinum 8452Y. No
clock or power adjustments. Started with fdb2f20 built for sm_90a using
CUDA 13.4.92. All KATs passed. Rates were 993.374 and 992.937 TOPS, median
993.156, 59.45% of nominal, spread 0.044%, 982.5 MHz, 308.27 W, 45 C
maximum, mask 0x4, maximum 1.7415 cores. The 48-visit placement test
selected 0124563 on all ten passes.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 809956 1 48 > data
args=(sx0_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356;do
    for k in rw80a rw80b rw80c rw80d rw80e rw80f rw80g rw80h rw80i rw80j rw80k rw80l;do args+=("${k}_${o}_8_0");done
done
VERIFY=1 RAND=805923 timeout -k2 60 /workspace/scope/rd9 1 1 0 "${args[@]}"
VERIFY=1 RAND=808010 timeout -k2 53 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd9 1 1 0 sx0_0124563_8_0 rw80a_0124563_8_0 rw80b_0124563_8_0 rw80c_0124563_8_0 rw80d_0124563_8_0 rw80e_0124563_8_0 rw80f_0124563_8_0 rw80g_0124563_8_0 rw80h_0124563_8_0 rw80i_0124563_8_0 rw80j_0124563_8_0 rw80k_0124563_8_0 rw80l_0124563_8_0
VERIFY=1 RAND=808016 timeout -k2 28 /workspace/scope/rd9 1 2 0 zl76v_0124563_8_0 tm80a_0124563_8_0 tm80b_0124563_8_0 tm80c_0124563_8_0 tm80f_0124563_8_0 tm80g_0124563_8_0
```

All 420 cases passed full-size output comparisons on all 830472192 bytes.
One more input matched under memcheck with no errors and the instrumented
versions matched on two further inputs.

## Cycle measurements

The instrumented builds tm80a, b, c, f and g used 154, 155, 158, 156 and
156 registers with no spills or C751x diagnostics. Use the same timestamp
method as [frequency.md](frequency.md), this time with consecutive
launches and no pauses. The control zl76v from
[resetloads.md](resetloads.md) is the original instrumented four-row main
kernel vb1. This measurement is for diagnosis only. Keep the
uninstrumented kernels for the throughput comparison.

Medians with columns for sample count, graph time in ms, main effective
MHz, main mean, minimum and maximum cycles per tile, then mean cycles for
the next 8 blocks, 8 more and final 4. Each graph timestamp is from the
final launch of a group of 19. The time column measures the average graph
time across that group.

```
RAND=804729 timeout -k3 48 /workspace/scope/rd80 19 12 0 zl76v_0124563_8_0 tm80a_0124563_8_0 tm80b_0124563_8_0 tm80c_0124563_8_0 tm80f_0124563_8_0 tm80g_0124563_8_0 >data
tm80a 12 6.8 914.7 50596.1 50459.4 51081.8 49739.6 49771.0 49789.2
tm80b 12 7.3 1062.3 59995.5 59841.3 60276.0 49743.9 49768.9 49790.5
tm80c 12 7.2 1084.9 59478.7 59244.9 59887.1 49745.3 49769.4 49790.5
tm80f 12 7.5 1046.0 59017.4 58890.6 59261.1 49770.6 49774.1 49791.1
tm80g 12 7.4 1076.4 60576.1 60393.5 60883.0 49742.5 49765.5 49790.2
zl76v 12 6.7 915.0 49842.6 49807.6 49876.0 49750.1 49799.1 49856.7
```

Even a, with cross-block transfers only by multicast, needs 753.5 extra
cycles on the main group compared with zl76v. With three panels retained
per rank and direct local use, c takes 8882.6 cycles more than a. This
exceeds the expected benefit by a wide margin. During these gaps the main
group has a much higher effective SM clock, so the cycle count alone
overstates the wall time loss.

## Ordinary product throughput

Use the uninstrumented kernels and CUDA events with alternating randomized
and reversed orders. Report the median rate, range over median, and
arithmetic mean and standard error of paired sums ratios minus one against
sx0. SE is in percentage points. No worker CPU accounting.

`RAND=805121 timeout -k3 65 /workspace/scope/rd9 24 20 0 sx0_0124563_8_0 rw80a_0124563_8_0 rw80b_0124563_8_0 rw80c_0124563_8_0 rw80d_0124563_8_0 rw80e_0124563_8_0 rw80f_0124563_8_0 rw80g_0124563_8_0 rw80h_0124563_8_0 rw80i_0124563_8_0 rw80j_0124563_8_0 rw80k_0124563_8_0 rw80l_0124563_8_0`

251 samples, 1110.0 MHz, 307.89 W, 55 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sx0_0124563_8_0 | 1004.38 | 60.12 | 6.56 | +0.000 | 0.000 |
| rw80a_0124563_8_0 | 974.02 | 58.31 | 5.36 | -3.228 | 0.258 |
| rw80d_0124563_8_0 | 965.86 | 57.82 | 9.01 | -4.240 | 0.371 |
| rw80e_0124563_8_0 | 952.66 | 57.03 | 5.25 | -5.977 | 0.349 |
| rw80j_0124563_8_0 | 943.24 | 56.46 | 5.27 | -6.388 | 0.538 |
| rw80f_0124563_8_0 | 945.18 | 56.58 | 7.24 | -6.628 | 0.545 |
| rw80l_0124563_8_0 | 940.59 | 56.31 | 8.38 | -6.712 | 0.519 |
| rw80c_0124563_8_0 | 930.67 | 55.71 | 8.17 | -7.165 | 0.601 |
| rw80g_0124563_8_0 | 935.32 | 55.99 | 6.86 | -7.303 | 0.538 |
| rw80b_0124563_8_0 | 932.82 | 55.84 | 7.19 | -7.459 | 0.499 |
| rw80i_0124563_8_0 | 931.44 | 55.76 | 7.42 | -7.838 | 0.371 |
| rw80h_0124563_8_0 | 909.37 | 54.44 | 4.58 | -9.513 | 0.376 |
| rw80k_0124563_8_0 | 905.13 | 54.18 | 6.21 | -10.222 | 0.557 |

Reverted. The two-slot version a without the shared copies lost 3.228%
against the regular kernel. The best distributed weight version d lost
4.240%, and using two or three sets cost more. The spread is large on
mixed clocks and none of these differences is a worker measurement.
Combined with the substantially worse cycle counts, this does not support
working on the projection or a full worker with this design.
