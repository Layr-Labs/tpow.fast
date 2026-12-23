# Keep bytes in place across individual square register assignments

## Evidence

I want to raise exact tpow-v1 throughput
on the H100 NVL at the 400 W cap. I use my
PR 1473 at 1311.584 TOPS as the control.

toufic0710 PR 1237 reached 1309.636 with
a common pair of selectors. A byte that is
already in the correct output register and
byte position needs no change of value.
Two 0x3270 intermediates can each preserve
three bytes when the output is their first
source. But sometimes the output overwrites
the other source. PR 1474 and PR 1476 use
the same pattern in the embedding path as
well, among other changes. I checked the
native register assignments on PR 1473 to
see what a choice per result word can do.

Here are the reference measurements. They
include the closer variants, as well as
experiments with lower clocks or lower
throughput that I did not carry over.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [a05ced20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310029942) | 1308.009 | 1404.93 | 366.35 | 0.9619 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [679f2ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784) | 1308.047 | 1409.19 | 367.03 | 0.1771 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8da01c85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51318173427) | 1305.577 | 1407.36 | 366.83 | 0.8199 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [b2db84ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51322038969) | 1308.701 | 1407.77 | 366.80 | 0.4065 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [e007400f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327883261) | 1307.720 | 1412.43 | 366.60 | 0.3766 |
| [1bcb48b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51334444879) | 1306.479 | 1412.64 | 367.05 | 0.1559 |
| [124e5c51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51335646860) | 1303.692 | 1406.15 | 367.04 | 1.0133 |
| [919046ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51336739100) | 1309.907 | 1416.49 | 365.91 | 0.4146 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [105f74be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341963447) | 1308.031 | 1410.41 | 366.04 | 0.3240 |
| [d30a8e09](https://github.com/Layr-Labs/tpow.fast/actions/runs/51342841207) | 1299.842 | 1409.80 | 368.70 | 0.4893 |
| [9a7788b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51343530360) | 1306.124 | 1417.30 | 366.37 | 0.2754 |
| [dec31781](https://github.com/Layr-Labs/tpow.fast/actions/runs/51344424520) | 1309.686 | 1415.88 | 365.81 | 0.2375 |
| [6fe4f44a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345154919) | 1302.432 | 1402.09 | 368.09 | 0.5542 |
| [8e70ed3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345846122) | 1307.901 | 1410.00 | 366.72 | 0.1970 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [396bcf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51346730425) | 1305.761 | 1407.36 | 367.39 | 0.2838 |
| [a2601602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51347513525) | 1307.216 | 1410.20 | 366.97 | 0.2139 |
| [25d44bf1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872) | 1308.828 | 1408.58 | 366.84 | 0.3062 |

## Change

Only tpow_solver.cu differs. I added a
helper for the two 4 by 4 groups that
takes the group and the result index. Both
are constant after unrolling. The group
numbers follow device code order, L2, L1,
L3 and L4. For each of the 32 outputs per
layer, four bit masks record whether the
two intermediate registers overwrite a, b,
c or d. I derived them by following all 512
input registers from their bias multiplies
through the two temporaries to each of 128
output words. Other paths keep their old
instructions.

For the first temporary, 0x3270 preserves
bytes zero, two and three of a. If it is b
that will be overwritten, 0x7653 keeps
bytes one, two and three of b. For the
second temporary I use 0x3270 for c and
0x7354 for d. The latter keeps bytes zero,
one and three of d. In the remaining cases
I use 0x7373. Each temporary still carries
both required high bytes. A final permute
takes them in order a3 b3 c3 d3. The choice
affects only unused bytes and the location
of the selected bytes inside the temporary.
A different register allocation can change
the benefit without changing the result.

## Checks

I tested the helper itself on 42618880
vectors per compiler guard. For the four
groups and the fallback I checked each
bit position, all values at each byte,
pairs of repeated and complemented bytes
and independent random words. The direct
shift and OR reference matched every case
under address and undefined behavior
sanitizers.

On sm_90a with CUDA 13.4.92, 62 of 64
bodies match PR 1473. I compared the raw
instructions. There are 215 altered PRMT
selectors. I verified the exclusive OR of
each and checked the final four symbols.
Of 10752 single-selector mutations, 6908
changed the output. The other 3844 affect
unused or duplicated bytes. I found four
other groups of moves in the closing kernel
where the compiler changed the order or
schedule. I checked that all fourteen
uniform moves have the same source and
destination pairs and that the destinations
within each group are distinct and disjoint
from the sources.

The opening square keeps 4136 slots and
166 registers. The closing square keeps
3952 slots and 168 registers. There are
zero stack bytes. All 1936 static bias
multiplies use opposite banks. I counted
1158 plain matrix instructions. All 64
CUDA 12 device bodies match PR 1473.

I counted a retained byte only if a source
already holds that same byte at the same
position in the destination register. I
counted this also for the final permute.
In the four square epilogues the original
patterns preserve 98 bytes, a uniform
0x3270 preserves 336 and the new masks
preserve 435. The latter counts are 95,
104, 110 and 126 in device code order.
This is a static count. It cannot establish
a power saving.

I verified the generated producer, stores,
three reset patterns, first bias loads,
L1 loop, last panel, gates and closing path.
These checks detected 66, 46, 375, 114, 68,
35, six and 15 injected errors respectively.

## Decision

Compare all five rates and the last three
as a check on late slowdown. I will keep
the original pack for the separate bias
tests until the timings justify combining
the two.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
