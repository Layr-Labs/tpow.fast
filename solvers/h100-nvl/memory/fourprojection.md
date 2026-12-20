# Sharing the two short runs in the projection

## Prediction before changes, 2026-12-19 UTC

On the proposed [shorter projection](shortprojection.md), four independent
blocks spend half their time on the third layer and half on the last
hidden layer with the projection. Each pair shares its input read. [The
timing probe](shortcycles.md) put the last block between 20 and 58 µs
behind the producers. A single four-block cluster can fit alongside the
seven main clusters and eight pairs according to the [residency
check](residency.md). Use one multicast for the activation of all four
blocks. Alternatively, cover two rows and two columns at once so each
weight has two readers. That can save 32 KiB of weight traffic per block
per stage, at the cost of more frequent column changes. Try sharing with
four blocks on only one of the two layers as well. If the last launch
catches up without slowing the other 128 blocks, expect 0.15 to 0.4
percent on the pair. Keep the 248 main steps and the side reader repair
path.

For the two-row version handle the odd row with four separate iterations
on all four blocks. Keep the two activation broadcasts and issue a private
weight copy for each block on that row. Keep the existing empty-slot
destinations on those iterations too so that reusing a slot always waits
for the same set of peers. Check both bias banks and every retained
operand through that change of shape. Compare the complete projection
buffer and recheck timing of both short launches before considering any
worker changes.

## Cases

Use the arrangement in [the short projection](shortprojection.md) with two
rows of lead, 31 rows in the independent portion, and default weight
directions. In a use a 1 by 4 group on both launches. Use two rows at once
on the third layer in b, on the last hidden layer in c and on both in d.
In e and f submit the group of four first, with the schedule of a or d. In
g and j handle row 317 before the others in d and c respectively. In h and
i use one notification per block in place of three in a and d. Use groups
of five or three pairs in k and l instead of fifteen pairs in d. In m and
n group the rows by eight and four instead of the full 31 in a. In o and p
walk the rows in the same direction at each change of column in d and a.
w, x, y and z use the same forced misses as in the previous screen with
the shapes from d, a, b and c. Each version with two rows at once still
uses 124 iterations. For three or five pairs in sequence repeat all eight
column groups before going to the next set.

For each of 20 versions verify all 35 layouts on the host. Check the
activation and weight ranges, bias bank, retained values, sharing masks,
bytes, peers, coverage, row placement and recovery suffix. The failures
count below is the number of forced failure cases checked, all passed.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos98.cpp -o pos98 && ./pos98
cases 700 tiles 23654400 stages 378470400 peers 311091200 failures 1213324 replay checks 154674944 OK
```

With the same [probes](shortcycles.md) add ch98e, b, c, d, f, g, m and i
using a, b, c, d, f, g, h and i respectively. Keep cp96l and m from the
previous tests as timing controls. Use the same initial conditions and
random comparison buffers. Keep the clocking code out of the speed
comparisons.

Use CUDA 12.8.93 with the [same flags](shortprojection.md) for all 28
modules. In the disassembly checks all five kernels per module were free
of local loads and stores, spills, C751 diagnostics and suspected polling
conflicts. Register counts for the main, first short, second short,
independent and replay kernels were 158 to 160, 156 to 160, 154 to 156,
155 to 156 and 154 respectively.

## Device verification

Same board as [the full worker](shortworker.md), stock H100 NVL at default
310 W, driver 595.112.07, EPYC 9374F 32-Core, 2026-12-19 UTC. The
placement check selected 0124563 on all ten observations. In the first
CUDA graph comparison both inputs matched the complete reference of
25952256 bytes on every one of the 565 entries. There were 1124 side
replay counts over the two observations, all zero.

```
timeout -k3 62 /workspace/scope/weights8 10 6 947537 1 48 > data
args=(prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0)
for o in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for k in fh98a fh98b fh98c fh98d fh98e fh98f fh98g fh98h fh98i fh98j fh98k fh98l fh98m fh98n fh98o fh98p; do args+=("${k}_${o}_8_0"); done
done
VERIFY=1 RAND=987392 timeout -k2 98 /workspace/scope/rd98 1 1 1 "${args[@]}"
VERIFY=1 RAND=984407 timeout -k2 84 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd98 1 1 1 prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98a_0124563_8_0 fh98b_0124563_8_0 fh98c_0124563_8_0 fh98d_0124563_8_0 fh98e_0124563_8_0 fh98f_0124563_8_0 fh98g_0124563_8_0 fh98h_0124563_8_0 fh98i_0124563_8_0 fh98j_0124563_8_0 fh98k_0124563_8_0 fh98l_0124563_8_0 fh98m_0124563_8_0 fh98n_0124563_8_0 fh98o_0124563_8_0 fh98p_0124563_8_0 fh98w_0124563_8_0 fh98x_0124563_8_0 fh98y_0124563_8_0 fh98z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=985045 timeout -k2 50 /workspace/scope/rd98 1 4 1 prhead0_0124563_8_0 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98a_0124563_8_0 fh98b_0124563_8_0 fh98c_0124563_8_0 fh98d_0124563_8_0 fh98e_0124563_8_0 fh98f_0124563_8_0 fh98g_0124563_8_0 fh98h_0124563_8_0 fh98i_0124563_8_0 fh98j_0124563_8_0 fh98k_0124563_8_0 fh98l_0124563_8_0 fh98m_0124563_8_0 fh98n_0124563_8_0 fh98o_0124563_8_0 fh98p_0124563_8_0 fh98w_0124563_8_0 fh98x_0124563_8_0 fh98y_0124563_8_0 fh98z_0124563_8_0
```

The 25 versions including verification controls passed both inputs under
memcheck without errors and all five inputs in direct launches. The w, x,
y and z versions replayed 1, 244, 0 and 111 rows respectively on all seven
inputs. No unforced replays here. The ten builds with timing code and
their independent reference also agreed on the complete output buffer
across all five inputs.

## Timing the short runs

```
VERIFY=1 RAND=985219 timeout -k2 47 /workspace/scope/rd96p 1 4 1 prhead0_0124563_8_0 cp96l_0124563_8_0 cp96m_0124563_8_0 ch98e_0124563_8_0 ch98b_0124563_8_0 ch98c_0124563_8_0 ch98d_0124563_8_0 ch98f_0124563_8_0 ch98g_0124563_8_0 ch98m_0124563_8_0 ch98i_0124563_8_0
STAMPS=1 RAND=985237 timeout -k2 47 /workspace/scope/rd96p 9 12 1 cp96l_0124563_8_0 cp96m_0124563_8_0 ch98e_0124563_8_0 ch98b_0124563_8_0 ch98c_0124563_8_0 ch98d_0124563_8_0 ch98f_0124563_8_0 ch98g_0124563_8_0 ch98m_0124563_8_0 ch98i_0124563_8_0 >data
```

| Test | Group | Samples | Start | End | Cycles | Max cycles | MHz | Last vs first |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| ch98b | 0 | 12 | -0.0 | 13197.4 | 51090.2 | 51092.3 | 960.0 | 0.0 |
| ch98b | 1 | 12 | -0.3 | 13155.1 | 50922.0 | 50924.0 | 959.5 | -42.4 |
| ch98b | 4 | 12 | 0.4 | 13182.3 | 50933.1 | 51002.9 | 959.0 | -19.0 |
| ch98b | 5 | 12 | 1.0 | 6519.7 | 50422.0 | 50422.6 | 959.0 | -6684.7 |
| ch98b | 6 | 12 | 6524.3 | 13186.3 | 51555.5 | 51556.2 | 960.0 | -20.3 |
| ch98c | 0 | 12 | -0.1 | 13198.3 | 51102.5 | 51104.9 | 960.0 | 0.0 |
| ch98c | 1 | 12 | -0.4 | 13156.1 | 50935.4 | 50937.5 | 960.0 | -42.2 |
| ch98c | 4 | 12 | 0.6 | 13176.7 | 50947.4 | 51017.1 | 959.5 | -20.8 |
| ch98c | 5 | 12 | 0.9 | 6522.5 | 50641.8 | 50642.6 | 959.5 | -6640.3 |
| ch98c | 6 | 12 | 6527.8 | 13115.6 | 51019.2 | 51020.0 | 960.0 | -61.7 |
| ch98d | 0 | 12 | -0.1 | 13193.5 | 51081.8 | 51084.9 | 960.0 | 0.0 |
| ch98d | 1 | 12 | -0.2 | 13151.4 | 50910.7 | 50912.7 | 960.0 | -42.3 |
| ch98d | 4 | 12 | 0.7 | 13177.6 | 50925.6 | 51005.5 | 959.5 | -21.7 |
| ch98d | 5 | 12 | 1.1 | 6513.9 | 50401.5 | 50402.2 | 959.5 | -6682.5 |
| ch98d | 6 | 12 | 6518.9 | 13109.7 | 51045.6 | 51046.2 | 959.0 | -86.8 |
| ch98e | 0 | 12 | -0.1 | 13195.2 | 51098.7 | 51103.5 | 960.0 | 0.0 |
| ch98e | 1 | 12 | -0.4 | 13153.1 | 50929.5 | 50941.3 | 960.0 | -42.2 |
| ch98e | 4 | 12 | 0.4 | 13170.0 | 50946.8 | 51003.0 | 960.0 | -23.1 |
| ch98e | 5 | 12 | 0.9 | 6525.0 | 50716.5 | 50716.9 | 960.0 | -6633.2 |
| ch98e | 6 | 12 | 6529.2 | 13182.2 | 51599.0 | 51599.6 | 960.0 | 7.4 |
| ch98f | 0 | 12 | -0.1 | 13197.9 | 51096.4 | 51099.3 | 960.0 | 0.0 |
| ch98f | 1 | 12 | -0.1 | 13155.7 | 50924.6 | 50927.0 | 960.0 | -42.2 |
| ch98f | 4 | 12 | 1.0 | 13175.2 | 50936.7 | 50998.9 | 959.5 | -23.6 |
| ch98f | 5 | 12 | 0.6 | 6513.0 | 50454.6 | 50455.3 | 959.0 | -6685.2 |
| ch98f | 6 | 12 | 6518.0 | 13106.2 | 51048.6 | 51049.1 | 960.0 | -83.6 |
| ch98g | 0 | 12 | -0.1 | 13194.5 | 51086.2 | 51089.0 | 960.0 | 0.0 |
| ch98g | 1 | 12 | -0.1 | 13152.1 | 50917.2 | 50919.4 | 960.0 | -42.1 |
| ch98g | 4 | 12 | 0.6 | 13173.9 | 50931.5 | 51012.0 | 960.0 | -18.4 |
| ch98g | 5 | 12 | 0.8 | 6492.8 | 50289.0 | 50289.6 | 959.5 | -6700.0 |
| ch98g | 6 | 12 | 6498.1 | 13098.0 | 51088.0 | 51088.3 | 960.0 | -95.7 |
| ch98i | 0 | 12 | -0.1 | 13191.0 | 51102.2 | 51104.5 | 960.0 | 0.0 |
| ch98i | 1 | 12 | -0.4 | 13148.5 | 50932.9 | 50934.8 | 960.0 | -42.2 |
| ch98i | 4 | 12 | 0.6 | 13169.9 | 50939.6 | 50999.9 | 960.0 | -21.6 |
| ch98i | 5 | 12 | 0.8 | 6498.4 | 50422.4 | 50423.4 | 960.0 | -6677.0 |
| ch98i | 6 | 12 | 6502.8 | 13098.8 | 51056.6 | 51057.1 | 960.0 | -90.9 |
| ch98m | 0 | 12 | -0.0 | 13192.7 | 51095.4 | 51097.0 | 960.0 | 0.0 |
| ch98m | 1 | 12 | -0.4 | 13150.4 | 50926.9 | 50928.5 | 960.0 | -42.2 |
| ch98m | 4 | 12 | 0.4 | 13174.7 | 50936.0 | 50998.4 | 960.0 | -22.4 |
| ch98m | 5 | 12 | 1.1 | 6535.2 | 50784.1 | 50785.0 | 959.5 | -6631.0 |
| ch98m | 6 | 12 | 6541.0 | 13202.3 | 51568.9 | 51569.2 | 960.0 | 27.8 |
| cp96l | 0 | 12 | -0.0 | 13194.0 | 51092.9 | 51095.6 | 960.0 | 0.0 |
| cp96l | 1 | 12 | -0.3 | 13151.8 | 50923.3 | 50925.2 | 960.0 | -42.0 |
| cp96l | 4 | 12 | 0.8 | 13171.3 | 50935.9 | 51009.5 | 960.0 | -18.6 |
| cp96l | 5 | 12 | 0.9 | 6519.9 | 50668.4 | 50668.9 | 960.0 | -6651.4 |
| cp96l | 6 | 12 | 6524.9 | 13217.7 | 51879.0 | 51879.5 | 960.0 | 39.0 |
| cp96m | 0 | 12 | -0.1 | 13138.3 | 51108.8 | 51111.7 | 964.5 | 0.0 |
| cp96m | 1 | 12 | -0.4 | 13096.1 | 50940.4 | 50942.2 | 964.5 | -41.9 |
| cp96m | 4 | 12 | 0.5 | 13113.7 | 50946.3 | 51011.6 | 964.5 | -22.7 |
| cp96m | 5 | 12 | 0.8 | 6515.0 | 50594.9 | 50595.8 | 961.5 | -6613.3 |
| cp96m | 6 | 12 | 6519.4 | 13169.9 | 51790.9 | 51791.5 | 967.5 | 26.7 |

On the cp96l and m controls the medians on the group of four were 39.0 and
26.7 µs later than the main producers. On ch98d they were 86.8 µs earlier,
while the independent group of sixteen finished 21.7 µs early. The second
launch consumed 51046 cycles per iteration instead of 51879 for cp96l. The
cases with two rows on the second launch all ran it in fewer than 51100
cycles per iteration. This moved the latest completion to the producers.
Test the original versions without probes to see if the shorter delay
improves throughput.

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1670.5 TOPS. No CPU samples.

`RAND=986430 timeout -k3 156 /workspace/scope/rd54 18 16 1 rf85a_0124563_8_0 rf85h_0124563_8_0 sc95a_0124563_8_0 sc95h_0124563_8_0 fh98a_0124563_8_0 fh98b_0124563_8_0 fh98c_0124563_8_0 fh98d_0124563_8_0 fh98e_0124563_8_0 fh98f_0124563_8_0 fh98g_0124563_8_0 fh98h_0124563_8_0 fh98i_0124563_8_0 fh98j_0124563_8_0 fh98k_0124563_8_0 fh98l_0124563_8_0 fh98m_0124563_8_0 fh98n_0124563_8_0 fh98o_0124563_8_0 fh98p_0124563_8_0`

450 samples, 1005.0 MHz, 308.40 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fh98a_0124563_8_0 | 993.27 | 59.46 | 1.27 | +0.445 | 0.088 |
| fh98m_0124563_8_0 | 991.89 | 59.38 | 1.99 | +0.399 | 0.119 |
| fh98p_0124563_8_0 | 992.01 | 59.38 | 1.72 | +0.390 | 0.053 |
| fh98b_0124563_8_0 | 993.00 | 59.44 | 1.32 | +0.357 | 0.101 |
| fh98n_0124563_8_0 | 992.19 | 59.39 | 2.02 | +0.336 | 0.125 |
| sc95a_0124563_8_0 | 992.12 | 59.39 | 2.17 | +0.332 | 0.136 |
| fh98h_0124563_8_0 | 992.71 | 59.43 | 2.19 | +0.325 | 0.139 |
| fh98l_0124563_8_0 | 988.98 | 59.20 | 1.66 | +0.304 | 0.121 |
| fh98e_0124563_8_0 | 990.96 | 59.32 | 2.04 | +0.277 | 0.077 |
| sc95h_0124563_8_0 | 992.11 | 59.39 | 1.63 | +0.273 | 0.175 |
| fh98g_0124563_8_0 | 989.25 | 59.22 | 2.24 | +0.200 | 0.161 |
| fh98f_0124563_8_0 | 991.80 | 59.37 | 1.83 | +0.148 | 0.167 |
| fh98j_0124563_8_0 | 988.19 | 59.16 | 1.70 | +0.093 | 0.131 |
| fh98i_0124563_8_0 | 986.76 | 59.07 | 1.86 | +0.076 | 0.125 |
| rf85h_0124563_8_0 | 988.10 | 59.15 | 1.91 | +0.010 | 0.124 |
| fh98o_0124563_8_0 | 988.62 | 59.18 | 1.88 | +0.009 | 0.144 |
| rf85a_0124563_8_0 | 988.36 | 59.17 | 1.59 | +0.000 | 0.000 |
| fh98c_0124563_8_0 | 987.86 | 59.14 | 2.07 | -0.056 | 0.164 |
| fh98k_0124563_8_0 | 987.15 | 59.09 | 2.44 | -0.087 | 0.199 |
| fh98d_0124563_8_0 | 984.19 | 58.92 | 2.04 | -0.146 | 0.144 |

The strongest delay reduction came from the two-row variants, but d
trailed the projected pair by 0.146 percent. It appears that a second row
changes what the other blocks have to wait for, including competition for
shared resources. The highest point estimates came from three versions
that only share the activation. Repeat those three, b and d with rf85a and
sc95a.

## Repeat

`RAND=982784 timeout -k3 118 /workspace/scope/rd54 26 24 1 rf85a_0124563_8_0 sc95a_0124563_8_0 fh98a_0124563_8_0 fh98m_0124563_8_0 fh98p_0124563_8_0 fh98b_0124563_8_0 fh98d_0124563_8_0`

329 samples, 1005.0 MHz, 308.38 W, 70 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sc95a_0124563_8_0 | 991.89 | 59.38 | 2.87 | +0.206 | 0.090 |
| fh98m_0124563_8_0 | 989.91 | 59.26 | 2.03 | +0.123 | 0.090 |
| fh98p_0124563_8_0 | 990.00 | 59.26 | 2.19 | +0.071 | 0.230 |
| fh98a_0124563_8_0 | 989.27 | 59.22 | 1.79 | +0.020 | 0.234 |
| rf85a_0124563_8_0 | 987.43 | 59.11 | 3.26 | +0.000 | 0.000 |
| fh98b_0124563_8_0 | 988.18 | 59.15 | 1.95 | -0.066 | 0.168 |
| fh98d_0124563_8_0 | 984.42 | 58.93 | 1.88 | -0.387 | 0.153 |

## Decision

Reject the change to two rows at once. The repeated loss for d outweighed
the reduction in the finishing delay. Sharing the activation alone also
gave no clear advantage over the smaller cluster. On the second sample the
strongest variant was the unchanged sc95a at 0.206% with standard error
0.090 against rf85a. The [full build](pairedworker.md) comparison includes
this control. Check it before updating the projected pair.
