# Fetch a whole closing panel with one varying tensor coordinate

## Question

PR 1198 uses a linear copy for the
last two weight matrices. My PR 1181
used tensor copies and local weight
placement but could not keep the same
bias lifetimes. I wanted to eliminate
repeated address work while keeping
the full register reuse in PR 1198.
A three-coordinate view makes this
possible with just one variable
coordinate per weight request.

## Context

I verified the archived H100 NVL
trials for each entry below. These
used driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e236f57c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51163899334) | 1304.985 | 1409.80 | 367.36 | 0.2465 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [36319656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51168407714) | 1303.167 | 1406.96 | 367.82 | 0.4270 |
| [466cee9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51172484040) | 1300.940 | 1410.61 | 367.91 | 0.2340 |

PR 1266 used a three-dimensional
map with four pages per panel.
PR 1273 used four dimensions for
the first two weights. Its middle
8 KiB pair has uniform parity in
the address model. I use that
property in the last two weights
and keep each request on one page.

## Address selection

Split 256 MiB into 512 intervals of
512 KiB. Each interval contains one
32 KiB panel from W4 and the matching
one from W3. The index is 32 times
the column plus the panel number.
Each transfer takes four runs of
8 KiB at a 16 KiB stride. Expressed
as 4 KiB block numbers, the choices
in each interval are

| Run | First placement | Second placement |
|---|---|---|
| 0 | 25, 26 | 57, 58 |
| 1 | 29, 30 | 61, 62 |
| 2 | 33, 34 | 65, 66 |
| 3 | 37, 38 | 69, 70 |

The 0x0ab000 parity is zero for
every entry of the first column
of addresses and one for the second
within the interval. The two sets
are 32 blocks apart. Addition here
is important. An early test used
XOR for this distance and failed
at the carry from 33 to 65. I
fixed the test and checked every
address independently against the
model and the transfer box.

The existing page timing supplies
one bit per 2 MiB page. I compensate
for bit 19 from the interval index
and assign the two roles opposite
choices. A misclassified page changes
locality alone. The complementary
choices always stay disjoint.

## Hot path

The transfer origin is 4 KiB into
the mapped region. A full box spans
128 by 64 by four bytes in the
three-dimensional view, with strides
128 and 16384. Both inner coordinates
are zero. Within interval i the last
coordinate starts at 32i plus six
or fourteen. The last dimension
excludes the unused terminal row
to keep the entire tensor extent
inside the allocation.

I build all 1024 coordinates during
initialization. A single 4 KiB
table serves both the packing kernel
and the transfer issuers. Every
trial repacks its own weights.
The last L4 request still splits
into two 16 KiB halves with a
two-row advance and the same
completion counts.

My PR 1278 used a 40 KiB stride
and four coordinates. It averaged
1301.533 on the final three and
measured 1300.940 on the median.
The square kernel grew by 96 slots.
The present layout adds eight slots.
It also restores four early bias
pairs in the narrow kernel.

## Register pressure

I compared three CUDA 13 versions.
One stored only one bit per panel
and role and computed the index
at the issue site. Two used the
whole coordinate table with either
two or four early pairs in the
narrow kernel.

| Version | Square slots | Middle slots | Narrow slots |
|---|---:|---:|---:|
| Linear PR 1198 | 3776 | 2136 | 4896 |
| One bit, two early pairs | 3832 | 2176 | 5272 |
| Table, two early pairs | 3784 | 2152 | 5072 |
| Table, four early pairs | 3784 | 2152 | 5104 |

I chose four pairs so all bias
selections and lifetimes match
PR 1198. The square, middle and
narrow kernels use 168, 155 and
162 registers. There are no frame
bytes, spills or C751 warnings.
Larger page span and table reads
could still outweigh any savings.

## Validation

I compared the generated 64 device
bodies with the parent. There are
56 identical bodies, four with only
31 constant address relocations in
total, three changed closing kernels
and one additional packer. All 1190
matrix operations and the opposite
source parity of 1936 mixes remain.
The square final gate is at slot
2986, followed by W5 at 3003 and
the L4 drain at 3017. I checked
the named barriers, final sixteen
L4 sites and eight projection sites.
Six deliberate assembly mutations
were detected.

An independent address model checked
8388608 vectors, both final halves,
1572864 transfer lines and all
32768 plane choices under four
phase patterns. Maximum exclusive
offset was 268201984 of 268435456.
All eleven deliberate address faults
were caught. The generated bias
model checked 3263082496 words over
50985664 visits. Its 132979200
skipped loads agreed with the
original retention policy. The
dependency models match PR 1198.
I reran the gate ordering checks on
45 schedules including 264 visits.
All 51 negative cases were detected.

CUDA 12.8.93 keeps the original
linear requests.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
