# Sharing the first layer's side transfers

## Hypothesis before changes, 2026-12-18

The regular products in [tailgroups.md](tailgroups.md)
use an eight-block group and twelve blocks in pairs.
The cooperative first product currently uses ten pairs
instead and has its own embedding launch on the side.
According to [six.md](six.md), these blocks finish
early. The effect of six extra tiles in balance.md
suggests that the best use of this margin might be
to share more inputs and weights at the same time.
A two-block weight-sharing pair can keep 32 KiB of W
traffic per new stage off the link to L2. A 2 by 4
group also replaces 24 KiB of input per block with
12 KiB, and a 4 by 2 group keeps 48 KiB of W off
that link. More distinct activation rows per iteration
could offset the saving. Aim to improve the first
product by 0.6% through reduced traffic.

Keep the unchanged 112-block cooperative part. After
the 20-block embedding uses the same range as before,
measure either ten pairs or an initial group of eight
and six pairs. In the latter case use a launch event
to admit the pairs after the octet and join both
streams before the subsequent product. Assign the
first 16 blocks to one, two or four rows of output
per visit, moving horizontally after 128, 64 or 32
iterations. For the other four, use one or two rows
per visit for 32 or 16 steps. Reverse the row
traversal for each horizontal step to preserve one
activation reuse opportunity.

The development wrapper starts its output at the
beginning of the side region, which is an even number
of 192-row tiles from the base. This makes the
relative address formula identical with or without
the 896-tile offset. Check the addresses in a host
enumeration and compare complete outputs with ua0.
Verify the instruction stream of the cooperative
part is unchanged.

### Static validation

```sh
g++ -std=c++17 -O3 -Wall -Wextra -Itg12 edge22.cpp -o check22 && ./check22
python3 ../poll19.py ua0.sass uv*.sass
```

The host model included the generated device addressing
function for each test. Each tile was compared with the
expected coverage bit mask, retention across successive
steps, activation offset with and without the side offset,
transfer sizes and multicast masks. It checked the
actual sequence of addresses on both panels, including
the final partial sets of columns. All 14 variants
passed on a total of 35,840 tiles, 573,440 stages
and 108,544 peer checks.

| Code | Rows in octet | Rows per pair in first 16 | Rows per pair in final 4 |
|---|---:|---:|---:|
| uv0 | — | 1 | 1 |
| uv1 | — | 1 | 2 |
| uv2 | — | 2 | 1 |
| uv3 | — | 2 | 2 |
| uv4 | 1 | 1 | 1 |
| uv5 | 1 | 1 | 2 |
| uv6 | 2 | 1 | 1 |
| uv7 | 2 | 1 | 2 |
| uv8 | 2 | 2 | 1 |
| uv9 | 2 | 2 | 2 |
| uv10 | 4 | 1 | 1 |
| uv11 | 4 | 1 | 2 |
| uv12 | 4 | 2 | 1 |
| uv13 | 4 | 2 | 2 |

All fourteen builds with CUDA 13.4.92, using the
command in [slices.md](slices.md), reproduced the
5,920 instructions of the cooperative part after
normalization, hash prefix `4cd04d8291a1b478`.
No C751 warning appeared. Skip uv7 because feed_side
had 32 bytes each of spill stores and reloads. All
other builds had zero spill diagnostics. First, octet
and side kernels then used 166, 155–158 and 158–163
registers respectively.

### Hardware and fresh control

H100 NVL at the provider default of 310 W, AMD EPYC
9374F, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. These and the other tests in
firstside.md, fourpair.md, hybridpair.md and prefill.md ran on the same board. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. This CPU lacks AMX.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q22ctl | orig | 2 | 996.301 | 59.64 | 1.10 | 982.5 | 308.54 | 49 | 0x4 | 0.0088 | +0.000 | 0.000 |


The control passed the initial 512-unit test. The
individual product tests below omit worker and CPU
costs. Use CUDA events and shuffled orders paired
with their reverse. Column conventions and driver
as in [six.md](six.md).

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=28917 timeout -k2 35 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 uv0_0124563_8_0 uv1_0124563_8_0 uv2_0124563_8_0 uv3_0124563_8_0 uv4_0124563_8_0 uv5_0124563_8_0 uv6_0124563_8_0 uv8_0124563_8_0 uv9_0124563_8_0 uv10_0124563_8_0 uv11_0124563_8_0 uv12_0124563_8_0 uv13_0124563_8_0
```

The order scan found 0124563 in nine of ten passes.
Its median time was 110.5 microseconds, ahead of
4051236 by a gap of 13.58%. All 13 variants matched
the control checksum `4ad7d04b68b32afc`. Every byte
of each of 12 fresh results agreed across the entire
830,472,192-byte output.

For all the isolated timings in this set, use
`python3 /workspace/scope/stats.py data0 "$ref"`
with the first module as ref. The table gives
median individual rates and range relative to
the median. For each adjacent forward and reverse
pair of rates, use the ratio of their sum to the
same sum for the reference, minus one and in
percent. Report the mean of these differences.
As in the previous isolated tests SE is the
population standard deviation of these pairs
divided by the square root of the pair count.
Use this as a measure of variation. Choosing
the best of many small changes requires a new
comparison on independent data.

`RAND=11891 timeout -k3 66 /workspace/scope/rd11 28 16 0 ua0_0124563_8_0 uv0_0124563_8_0 uv1_0124563_8_0 uv2_0124563_8_0 uv3_0124563_8_0 uv4_0124563_8_0 uv5_0124563_8_0 uv6_0124563_8_0 uv8_0124563_8_0 uv9_0124563_8_0 uv10_0124563_8_0 uv11_0124563_8_0 uv12_0124563_8_0 uv13_0124563_8_0`

262 sensor samples for the job, median 990.0 MHz, median 308.59 W, maximum 62.0 °C, mask 0x4. Checksum `88eb491890daba77`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 946.84 | 56.68 | 2.64 | +0.000 | 0.000 |
| 1 | uv0_0124563_8_0 | 947.50 | 56.72 | 3.19 | -0.096 | 0.258 |
| 1 | uv1_0124563_8_0 | 942.11 | 56.40 | 3.25 | -0.706 | 0.242 |
| 1 | uv2_0124563_8_0 | 946.24 | 56.64 | 2.02 | -0.227 | 0.129 |
| 1 | uv3_0124563_8_0 | 939.52 | 56.24 | 2.43 | -0.702 | 0.143 |
| 1 | uv4_0124563_8_0 | 947.47 | 56.72 | 2.53 | -0.038 | 0.294 |
| 1 | uv5_0124563_8_0 | 938.51 | 56.18 | 1.89 | -0.941 | 0.176 |
| 1 | uv6_0124563_8_0 | 950.81 | 56.92 | 2.51 | +0.221 | 0.116 |
| 1 | uv8_0124563_8_0 | 948.58 | 56.78 | 1.78 | +0.164 | 0.227 |
| 1 | uv9_0124563_8_0 | 936.05 | 56.03 | 1.81 | -0.900 | 0.192 |
| 1 | uv10_0124563_8_0 | 935.58 | 56.01 | 1.49 | -1.332 | 0.086 |
| 1 | uv11_0124563_8_0 | 929.59 | 55.65 | 1.90 | -1.831 | 0.125 |
| 1 | uv12_0124563_8_0 | 940.23 | 56.28 | 3.52 | -0.772 | 0.159 |
| 1 | uv13_0124563_8_0 | 932.40 | 55.82 | 2.12 | -1.683 | 0.138 |

Only two variants gave a positive paired mean, both
using a two-row octet. At +0.221% and +0.164% the
effects are close to the variation in eight pairs.
Repeat uv6 and uv8 with a different seed and
more pairs before considering a worker change.

### Repeat

Hardware and fresh baseline in [innerorder.md](innerorder.md).
Memory checks on uv0, uv6, uv8, uv9 and uv12 and the
control in the second rental all passed, with matching
whole outputs.

`RAND=15115 timeout -k3 51 /workspace/scope/rd11 38 42 0 ua0_0124563_8_0 uv6_0124563_8_0 uv8_0124563_8_0`

188 sensor samples for the job, median 1020.0 MHz, median 308.13 W, maximum 61.0 °C, mask 0x4. Checksum `21aa1e375ae7b26d`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 964.79 | 57.75 | 6.14 | +0.000 | 0.000 |
| 1 | uv6_0124563_8_0 | 949.42 | 56.83 | 6.37 | -0.463 | 0.293 |
| 1 | uv8_0124563_8_0 | 962.75 | 57.63 | 9.49 | -0.212 | 0.378 |

The first two pair differences for uv6 were -4.26%
and -4.64%, and the first for uv8 was -7.42%.
Keep all observations. Taking the median of the
21 paired differences instead gives +0.006%
and +0.171% for uv6 and uv8, respectively.
Each led in 12 of 21 pairs. With inconsistent
means, close medians and a noisy repeat, the
savings from a separate octet are inconclusive.
Revert the alternatives.

