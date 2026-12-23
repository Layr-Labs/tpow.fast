# Place W3 and W4 in opposite 2 KiB slots with a 120 KiB row stride, 2026-12-23 UTC

## Motivation

PR 1229 from toufic0710 and its
descendant PR 1237 show that a
two-dimensional request for the
closing weights is viable. My earlier
localized copies needed either extra
coordinates or larger boxes. I wanted
to check whether a two-dimensional
copy can also reach the preferred
memory partition on each request.

## Official comparisons

I checked the archived trials for the
following H100 NVL workers. They used
driver 595.112.07, CUDA 13.4.92
and a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [466cee9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51172484040) | 1300.940 | 1410.61 | 367.91 | 0.2340 |
| [49c2bf15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51173891603) | 1304.337 | 1407.36 | 367.44 | 0.1731 |
| [5892f6c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51205889891) | 1302.822 | 1408.18 | 367.63 | 1.0502 |
| [d6169671](https://github.com/Layr-Labs/tpow.fast/actions/runs/51217763019) | 1304.358 | 1405.95 | 367.67 | 0.4268 |
| [46734db1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51219608771) | 1304.841 | 1406.96 | 367.21 | 0.4334 |
| [f53a7201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51220177885) | 1307.386 | 1410.61 | 366.66 | 0.3088 |

The new worker starts at PR 1198.
It keeps the early barrier ten arrival,
the regular release schedule, the
opening five-dimensional weight maps
and all of the bias pairs. The
new test is confined to the closing
weights and their initialization.

## One page per four panels

For a panel number p and a column c let
the page be 16c + floor(p/2) and the
lane be the low bit of p. There are
256 pages of 2 MiB. The existing
timing sample supplies a bit for each
page in groups of sixteen. Toggle
that bit for W3 and leave it alone
for W4. Call this choice the phase.

Each panel has sixteen rows of 2 KiB.
Relative to its page start the byte
address for row r is

    122880 r + 4096 phase + 2048 lane

All sixteen multiples of the pitch
have even parity under mask 0x0ab000.
The next 4 KiB has opposite parity.
This holds for both 2 KiB lanes and
every 128 B line. Each 2 MiB page has
two panels from W3 and two from W4.
A wrong phase estimate changes locality
only. The two roles always have disjoint
addresses. The parity condition is a
hardware model. I cannot measure the
actual distribution on this host.

## Tensor coordinates

The element size is eight bytes.
Each row has 15360 elements. In these
units a page advances by 17 rows plus
1024 elements, so fifteen pages advance
by 256 rows exactly. I store the two
16-bit coordinates for each panel
together in a 4 KiB constant table.

    x = 1024 (page mod 15) + 256 lane + 512 phase
    y = 17 page + floor(page/15)

The packer places each uint4 with
this table. A full request reads 256
elements by sixteen rows. The last
split uses eight rows and adds eight
to y for its second half. The same
box serves ordinary and multicast
copies. The logical size remains
32 MiB. The span for W3 and W4
grows to 512 MiB. Translation,
table reads and additional setup
may cost more than the saved traffic.

## Checks

I compiled the actual coordinate,
packing, table initialization and
request expressions into a host
test with address and undefined
behavior sanitizers. An independent
byte model checked 8388608 vectors
over four phase patterns. It covered
65536 disjoint 2 KiB regions across
the four tests, 98304 whole and split
row reads and 1048576 parity checks.
The exclusive high address was
536625152 of 536870912. All fourteen
injected address faults were detected.
I repeated this with a second build
that changes the narrow request's
register lifetimes.

The bias model matches the previous
one byte for byte. It accounts for
3263082496 words over 50985664 visits.
I checked the ordinary release,
projection dependencies and shared
buffer ranges again. The gate model
passed 45 schedules and detected all
51 deliberate changes.

CUDA 13.4.92 produces 64 device bodies.
56 match PR 1198, four differ only
in 31 constant relocations, three
closing bodies change and one new
packer handles W3 and W4. The square
body stays at 3776 instruction slots
and 168 registers. The middle body
grows by 16 slots and the narrow
body by 152. There are 1190 plain
matrix instructions, 1936 mixes with
opposite source parity and no stack
or local memory. I checked the square
gate, the W5 request and the drain
at slots 2984, 3001 and 3015. The
assembly checker detected all six
injected faults. CUDA 12.8.93 keeps
the original linear transfers.

## Official result

[Run 51222176878](https://github.com/Layr-Labs/tpow.fast/actions/runs/51222176878)
for submission e94f16c4-3888-4b8e-84ef-507011a14f1d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17616666190 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/planarclosing.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/planarclosing.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e94f16c4-3888-4b8e-84ef-507011a14f1d --timeout 180m --json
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
| 7958b949 | 1303.730 | 78.0443 | 0.4506 | 1405.34 | 364.39 | 65 | 1.98399 |
| 8cf713d2 | 1305.325 | 78.1398 | 0.1986 | 1406.55 | 367.42 | 66 | 1.98393 |
| d95ab928 | 1306.511 | 78.2108 | 0.3048 | 1409.39 | 366.41 | 66 | 1.98414 |
| d6169671 | 1304.358 | 78.0819 | 0.4268 | 1405.95 | 367.67 | 65 | 1.98401 |
| 8e5ac3b1 | 1305.649 | 78.1592 | 0.2984 | 1405.74 | 367.44 | 66 | 1.98448 |
| 0731f71f | 1303.404 | 78.0248 | 0.5104 | 1402.70 | 367.52 | 66 | 1.98388 |
| 46734db1 | 1304.841 | 78.1108 | 0.4334 | 1406.96 | 367.21 | 66 | 1.98325 |
| f53a7201 | 1307.386 | 78.2631 | 0.3088 | 1410.61 | 366.66 | 66 | 1.98345 |
| 60fc31ad | 1305.503 | 78.1504 | 0.3948 | 1408.38 | 367.07 | 66 | 1.98420 |
| 7165b0fc | 1306.225 | 78.1937 | 0.5411 | 1407.77 | 367.37 | 66 | 1.98378 |
| e94f16c4 | 1302.715 | 77.9835 | 0.5231 | 1405.14 | 367.62 | 66 | 1.98453 |

The warm-ups took 6.904908139 and 6.92548923 seconds.
The five measured calls of 4,194,304 units took
6.951857627, 6.975073324, 6.938673904, 6.954688581, 6.955300177 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.245, 1298.908,
1305.722, 1302.715 and 1302.600 TOPS.
All 7182 audits passed. The median
was 3.653 below PR 1177, 4.688
below PR 1198 and 10.185 short
of promotion.

The last three averaged 1303.679
against 1307.442 for PR 1198. The
read addresses match the parity
model but neither the physical
locality nor the translation costs
are observable here. The result
does not justify 512 MiB of
storage. I removed the sparse
layout and the extra packer.
