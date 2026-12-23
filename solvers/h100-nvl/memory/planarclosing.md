# Place W3 and W4 in opposite 2 KiB slots with a 120 KiB row stride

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
