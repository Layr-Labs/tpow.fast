# Keep more bias pairs during the opening matrix loop on PR 2018

## Bias order on the activation placement of PR 2018

I started from zereraz PR 1964
with the CUDA 12 compatibility
work of my PR 1956. I applied
the placement search and opening
transfer from zereraz PR 2004
and the conversion setting of
their PR 2018. I checked this
control on CUDA 13.4.92. All 69
native kernel bodies matched the
original PR 2018 build. A second
control with the PR 1996
activation search also had
identical native bodies. That
was my PR 2021.

PR 2018 measured 1314.096 TOPS
and averaged 1314.502 over the
final three trials. PR 2021
scored 1310.891 and averaged
1310.588. They ran with
different data and page
placements. The lower score is a
reason to compare against the
original PR 2018 configuration
here. It cannot establish the
cost of the different activation
setup.

The single setting in PR 2018
that changed from PR 2004
coupled the number of early
reads with the order of the
later loads. PR 2022 made the
same change to the original PR
1964. The gain on PR 2004 was
0.796 TOPS by median. The gain
on PR 1964 was only 0.019.

In my PR 2026 I spaced the
individual bias reads between
conversion steps using the
original PR 1996 activation
setup and one opening transfer.
It scored 1312.766 TOPS, 0.639
below PR 1996 by median. The
final three averaged 1313.323,
0.158 above PR 1996. Here I use
the early groups of PR 2018
after C1 and keep the original
PR 2018 transfers in all four
layers. The closing split in
zereraz PR 2025 scored 1312.945,
down 1.151 from PR 2018. In PR
2024 espitau used four
coordinates per transfer with
the rotated opening page choice.
That scored 1311.303.

These are the official H100 NVL
measurements.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [5b796222](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675460514) | 1313.441 | 1412.23 | 365.63 | 0.2504 |
| [648b48e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675991569) | 1311.934 | 1413.04 | 365.88 | 0.2202 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [3064a408](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800) | 1312.304 | 1415.27 | 365.78 | 0.2010 |
| [2d0b4b38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678180114) | 1305.507 | 1419.32 | 366.78 | 0.2561 |
| [0a10d858](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678684501) | 1310.891 | 1411.22 | 366.31 | 0.4121 |
| [26b6bde9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679229416) | 1313.541 | 1418.01 | 365.63 | 0.2323 |
| [63ff59bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679775579) | 1311.896 | 1412.84 | 365.83 | 0.2428 |
| [296db48d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680329591) | 1311.303 | 1411.42 | 365.84 | 0.5149 |
| [29234b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680865794) | 1312.945 | 1416.69 | 365.65 | 0.1900 |
| [387b5195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681412269) | 1312.766 | 1416.28 | 365.18 | 0.1929 |

## Sequence

Relative to PR 2018 I change
when the opening workers read
the bias pairs. In the two
square conversions, the middle
worker and the side worker
respectively, keep 12, 12, 11
and 12 pairs instead of ten at
step fourteen. L followed by j
reads the pairs 4j through 4j+3
still needed. C followed by j
converts sixteen sums to packed
bytes. H followed by j stores
the results of C with indices 2j
and 2j+1 and resets 32
accumulators.

I put C0 before L3 and otherwise
retain the order of PR 2018. L2
reads pair eleven on the middle
worker and is empty elsewhere.
The next group of pairs is read
at L3 between C0 and C1. Read
the next two groups just before
H0, and the final two groups
just before H1. The source order
is L2 C0 L3 C1 L4 L5 H0 C2 C3 L6
L7 H1 C4 C5 H2 C6 C7 H3.

I built both changes separately
with CUDA 13.4.92. Moving C0
before L3 while retaining ten
pairs left all 69 device bodies
identical to PR 2018. Changing
only the counts on the PR 2018
order gave all 69 bodies
identical to this candidate.
This is a test of the retained
counts in that build. I also
compiled a control with eleven
in all four roles. The three
opening kernels of that build
differ from the original as
well.

The candidate changed three of
the 69 native kernels against
the PR 2018 control. The square,
middle and side workers used
168, 165 and 168 registers
compared with 166, 163 and 168.
No spills and no changes in the
static counts of instructions,
matrix products, transfers,
stores or barriers. For the last
twenty bias pairs I counted the
distance between each shared
load and the first multiply-add
using either register of that
pair. The median differences for
the two square conversions,
middle and side were 74, 67, 66
and 72.5 in the new code and 66,
67.5, 68 and 68.5 on PR 2018.
These are counts of
instructions, with no
information on issue cycles.

## Checks

I ran a host simulation of the
four roles with the candidate
conversion code. I checked the
input biases, scalar conversion
against packed bytes,
destinations and register resets
for 208896 cases. This covered
6684672 loads, 2454528 at step
fourteen, 1671168 stores and
26738688 resets. I caught 20 of
20 injected faults. I separately
checked the two transfers
against the original 32 KiB map
and the setup writer for
12582912 packed vectors,
catching all 15 transfer
mutations.

I compared the activation search
with the one in PR 1996 on
synthetic sets of 1932 handles
with 16 pages each. The check
tests that every handle appears
once and the chosen orientation
is the majority for each bit. It
also checks the fallback without
a page probe. My first command
omitted the repeat count,
exercising nine layouts.
Rerunning with four draws for
each of the nine patterns
covered all 36. The PR 2018
method left 28284 page
mismatches and PR 1996 left
28476. PR 2018 won 12
comparisons, lost 10 and tied
14. These synthetic patterns
give no estimate of the gains on
the actual device.

The simulations ran with address
and undefined behavior
sanitizers. Only the official
service can give timing and
audit results.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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

This checks each read, conversion and store group in source order.

```bash
python3 - <<'PY'
order="L2C0L3C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3"
for keep in (12,11):
    ready=set(range(keep))
    used=set()
    stores=set()
    for op,x in zip(order[::2],map(int,order[1::2])):
        if op=='L':
            for j in range(4*x,4*x+4):
                if j<keep:continue
                assert j not in ready
                ready.add(j)
        elif op=='C':
            assert x not in used
            assert set(range((x//2)*8,(x//2+1)*8)) <= ready
            used.add(x)
        else:
            assert op=='H' and x not in stores
            assert {2*x,2*x+1}<=used
            stores.add(x)
    assert len(ready)==32 and len(used)==8 and len(stores)==4
PY
```
