# Fetch a whole closing panel with one varying tensor coordinate, 2026-12-22 UTC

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

## Official result

[Run 51173891603](https://github.com/Layr-Labs/tpow.fast/actions/runs/51173891603)
for submission 49c2bf15-31ee-468a-b89a-c570736ff2f9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17594788480 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/singlecoord.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/singlecoord.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 49c2bf15-31ee-468a-b89a-c570736ff2f9 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 23c5b96f | 1296.506 | 77.6118 | 0.3543 | 1404.12 | 368.89 | 66 | 1.95492 |
| ccea61b5 | 1300.876 | 77.8735 | 0.5501 | 1412.23 | 368.02 | 66 | 1.98445 |
| 53072399 | 1304.837 | 78.1106 | 0.2802 | 1405.34 | 367.24 | 66 | 1.98460 |
| 82978362 | 1297.358 | 77.6628 | 0.2425 | 1413.24 | 368.51 | 66 | 1.98471 |
| 36319656 | 1303.167 | 78.0106 | 0.4270 | 1406.96 | 367.82 | 66 | 1.98405 |
| ef1d39e0 | 1303.881 | 78.0533 | 0.5157 | 1406.96 | 367.49 | 65 | 1.98393 |
| b6a1e316 | 1303.849 | 78.0515 | 0.4970 | 1406.76 | 367.38 | 66 | 1.98395 |
| c72c9a77 | 1302.060 | 77.9443 | 0.6824 | 1402.09 | 368.24 | 65 | 1.98334 |
| 4723a19f | 1304.596 | 78.0961 | 0.3282 | 1408.78 | 367.20 | 66 | 1.98383 |
| 466cee9f | 1300.940 | 77.8773 | 0.2340 | 1410.61 | 367.91 | 66 | 1.98524 |
| d9226902 | 1304.176 | 78.0710 | 0.3301 | 1407.36 | 367.43 | 66 | 1.98506 |
| 49c2bf15 | 1304.337 | 78.0807 | 0.1731 | 1407.36 | 367.44 | 65 | 1.98392 |

The warm-ups took 6.895003773 and 6.92671788 seconds.
The five measured calls of 4,194,304 units took
6.946166917, 6.957051943, 6.945829891, 6.945009091, 6.946037165 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1304.313, 1302.272,
1304.376, 1304.530 and 1304.337
TOPS. All 7182 audits passed.
The first warmup took 6.895 seconds.

The median recovered 3.397 TOPS
relative to PR 1278. It still fell
3.066 below PR 1198 and 2.031 below
PR 1177. The last three averaged
1304.415 against 1307.442 for
PR 1198. I reverted the sparse
closing map. A simpler descriptor
does not offset its cost here.

The first two layers already use
a multidimensional map. They offer
a separate case in which switching
to one varying coordinate saves
instructions over the control.
