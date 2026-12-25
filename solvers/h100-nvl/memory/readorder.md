# Select each address before timing the two activation page reads

## Choose the address before measuring it

My PR 2044 scored 1314.158 TOPS
with a minimum of 1313.062 and
an average of 1314.481 over the
last three trials. Its local
CUDA 13 build had the same 69
device bodies as zereraz PR
2018. I checked the native
instructions in the kernel that
tests the placement of
activation pages during
initialization.

The sampler stores a nonzero
value to two locations in a page
and reads both from one SM. It
compares elapsed cycles and
chooses a sign over twelve
pairs. In the source the odd
steps measure A then B. On even
steps they measure B then A.
Interleaving the two orders is
meant to balance the cost of
going first.

In the original local build the
two loads are unconditional.
They appear in order A then B.
There are eight instructions for
reading the clock. On odd steps
four of these are enabled, in
pairs around each of the two
loads. On even steps the other
four clock reads are enabled,
all after both loads. There is
no load inside either of these
latter intervals. The mismatch
is specific to what I observed
in the local compilation. I do
not have a disassembly from the
ranked runner.

I moved the address selection
above the two calls. There are
two calls in the source now. I
assign their results to x and y
according to the low bit of the
step. The function containing
the load, both locations, the
twelve steps, the acceptance
rule, sum of differences and
sign convention stay the same. I
kept the original independent
sampling after mapping and the
check that at least 90 percent
of the pages agree. A separate
local experiment filtering large
outliers is not included here.

This could improve consistency
of the samples on the activation
pages and on the small input
ring. If the original six odd
steps already gave reliable
signs, or if other factors
dominate transfer cost, there
may be no gain. I cannot see the
hardware placement measurements
from the public result.

My PR 2053 combined the longer
rows on both operands in the
opening. It measured 1309.224
TOPS, 4.934 below PR 2044. Its
final three averaged 1307.581,
6.899 below PR 2044. Here I
retained the original weight
maps of PR 2044.

These are official H100 NVL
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
| [8ee6f357](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681933761) | 1310.967 | 1409.59 | 366.54 | 0.4903 |
| [12b1c9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682444588) | 1312.940 | 1415.27 | 365.67 | 0.2020 |
| [3405c37e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682998828) | 922.745 | 1649.86 | 319.37 | 0.1778 |
| [5ea93ce5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51683613006) | 1312.471 | 1414.46 | 365.08 | 0.2929 |
| [5a5350a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684171102) | 1312.227 | 1412.84 | 366.03 | 0.5004 |
| [44465cae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684711650) | 1308.870 | 1404.12 | 366.53 | 0.5502 |
| [529c36c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685222019) | 1312.789 | 1415.68 | 365.78 | 0.2964 |
| [de377d1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685725916) | 1312.899 | 1412.88 | 369.32 | 0.5752 |
| [a84de633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686228433) | 1310.699 | 1411.22 | 366.40 | 0.1227 |
| [117d74c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686729110) | 1309.844 | 1408.56 | 366.29 | 0.3410 |
| [e4a4783a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687235262) | 1308.256 | 1410.81 | 366.64 | 0.2321 |
| [1a804075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687729665) | 1103.436 | 1552.42 | 357.18 | 0.3358 |
| [27dc4e32](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688275634) | 942.854 | 1640.40 | 331.93 | 0.2722 |
| [10bd5b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688782860) | 1312.397 | 1409.79 | 366.13 | 0.2052 |
| [7be3188c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689285881) | 1313.476 | 1413.65 | 365.19 | 0.3035 |
| [e1e850ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689756167) | 1313.675 | 1412.03 | 365.94 | 0.1911 |
| [bf950c1c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690209234) | 1311.398 | 1410.81 | 366.39 | 0.4195 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [d28ab793](https://github.com/Layr-Labs/tpow.fast/actions/runs/51692632805) | 1312.863 | 1415.27 | 365.66 | 0.5452 |
| [4cb1808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693355963) | 1312.898 | 1413.08 | 365.95 | 0.4662 |
| [db9a0bdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693918613) | 1311.797 | 1408.99 | 366.00 | 0.5800 |
| [a7e462bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51694461813) | 1303.738 | 1418.92 | 367.11 | 0.2388 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [424cc59a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696308030) | 1121.442 | 1589.33 | 355.00 | 0.4267 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |

## Checks

I compared both CUDA 13
preprocessed files after
normalizing diagnostic line
numbers. Only the read sequence
in sample_act_pages changed. I
verified the two passes for the
large activation allocation and
the separate call for the
opening ring. The call to the
original page selection
algorithm is unchanged.

I extracted the new sampler and
replaced SM identity, CUDA
scheduling and measured read
times with host inputs. The test
checks the two addresses for
each step, the order in which
the times are requested and the
final bit using a separate
64-bit sum. It includes both
halves of the device, a tie,
boundary values of zero, 1,
1199, 1200 and larger values,
and all 4096 masks of accepted
pairs. Each of the 209410 cases
requested 24 times, a total of
5025840 checks. Optimized and
address and undefined behavior
sanitizer builds agreed with the
independent result.

The first version of the test
missed two deliberately changed
acceptance checks in cases where
the extra sample could make a
positive difference and the
original sum was zero. Both have
the same output bit. I added
positive and negative one-unit
differences to a separate pair.
The final test rejects all 21
individual changes to the
addresses, order, assignment of
times, validity checks and sign.

In the CUDA 13.4.92 sm_90a
disassembly the two data loads
in the sample loop fall at
offsets 0x3e0 and 0x460. The
first is between clock reads at
0x3d0 and 0x400. The second is
between 0x450 and 0x480. Each
interval includes a comparison
against zero of the value just
loaded. All four clock reads and
both loads are unconditional. I
checked the sequence with a
separate script. The candidate
passed and the script rejected
25 negative cases, including the
original control sequence and
changes to the clock reads,
predicates and data
dependencies. These are checks
on disassembly text.

The sampler still has 120 static
instructions. Its registers
increased from 16 to 19 with no
stack or local memory. The other
68 device bodies are unchanged
from PR 2044. All 68 bodies of
the separate CUDA 12.8.93 build
matched the CUDA 12 control and
the staging build.

These checks verify the compiled
order and the placement
calculation. The clock
difference also includes
instruction overhead. A host
test cannot tell how accurately
it identifies a local page on
the device.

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

For the instruction check use CUDA 13.4.92 for the build and disassembly. This script prints the relevant sequence for the candidate and checks the placement of both memory reads. It counts only the clock reads and the two reads of the stored data.

```bash
python3 - "$r/build/candidate.sass" <<'PY'
from pathlib import Path
import sys
a=Path(sys.argv[1]).read_text().split('Function : ')[1:]
f=[v for v in a if 'sample_act_pages' in v.splitlines()[0]]
assert len(f)==1
lines=[line.strip() for line in f[0].splitlines() if ';' in line]
seq=''
for line in lines:
    if 'CLOCKLO' in line or 'LDG.E.STRONG.GPU' in line:
        print(line)
        seq+='C' if 'CLOCKLO' in line else 'L'
assert seq=='CLCCLC', seq
PY
```
