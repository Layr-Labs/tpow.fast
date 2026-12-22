# Let WG0 start step fourteen after the upper panel commits

## Hypothesis

Step fourteen in WG0 cannot start
until both halves of step fifteen
commit in WG2. The two steps use
different stages. Releasing WG0 after
the upper commit may cover a delay
in the lower transfer without losing
the lead that WG2 needs to fetch W5.
I kept both earlier scheduling gates
and their participant counts.

## Measured controls

I compared the top-level sources and
checked each of the five trial rates
from the H100 NVL archives. These
runs used driver 595.112.07, CUDA
13.4 and the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [3b5e231e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51098088202) | 1305.386 | 1408.18 | 366.63 | 0.3536 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |

PR 1198 beats PR 1177 by 1.035 TOPS
on official median, with a 1.01 MHz
lower clock. It trails my PR 1181 by
0.248 TOPS. I used the mean of the
last three rates from 0xChqrles in
PR 1191 as an additional comparison.

| PR | First warmup s | Mean of trials three through five TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1195 | 6.884 | 1306.998 |
| 1197 | 6.885 | 1305.830 |
| 1198 | 6.873 | 1307.442 |

PR 1197 uses the early gate of PR
1195 and my assignment from PR 1185.
I matched the active code in the
assignment file and verified the other
nine files against PR 1195. It trails
PR 1195 on both measures. I retained
the original pair exchanges for this
test. PR 1198 leads the later means
in this sample. Its earlier warmup
makes small differences uncertain.

## Change since PR 1198

Only tpow_solver.cu differs. In the
CUDA 13 square L4 worker, WG2 now
signals barrier nine immediately after
the first four products of its final
step have committed. They all read
the upper panel. I kept its separate
wait for the lower panel. There is
still one arrival of 128 threads in
WG2 and one wait by 128 in WG0.

Step fourteen uses stage zero. The
upper and lower panels of step fifteen
use stage one. WG0 can start the former
during the lower panel acquisition
without conflicting with either. The
step fourteen commit in WG0 still gates
step fifteen in WG1 at barrier four.
Barrier ten still keeps WG0 from issuing
step fifteen until WG2 has finished the
upper panel.

Both returns at the end of the visit
are unchanged. WG2 still retires its
step fourteen group before its first
warp joins the other two at barrier
six. The final projection uses W5
only after acquiring the copy. All
three groups finish their projections
before the stage one return.

## Checks

I checked the actual source for the
gate counts, phase guards, copy address
and return order. I ran the host model
for step thirteen through stage reuse
on five schedules. The cases include
both placements around the lower panel
acquire and the original pair of gates.
For 0, 1, 2, 3, 4, 17, 34, 65 and
264 visits the 45 schedules passed
52450 ordering checks on 111150 nodes
and 168630 edges. The tests detected
51 cases of injected cycles, missing
dependencies or bad copy addresses.

I compared the generated coverage,
host schedule, row graph, walk, bias
and dirty buffer checks with PR 1183,
the credit check with PR 1160 and
the address and D4 checks with PR
1181 after path normalization.

## Disassembly

I compiled both alternatives and
checked the instructions around the
two groups, the four named scheduling
barriers including the join at three,
the 96-thread return gates, W5 request,
acquisition, projection and final drain.

| Slot in square closing body | PR 1198 | Signal before wait | Signal after wait |
|---|---:|---:|---:|
| Upper commit | 2937 | 2937 | 2937 |
| Signal nine | 2956 | 2939 | 2941 |
| Check lower panel | 2939 | 2940 | 2939 |
| Lower commit | 2954 | 2955 | 2955 |
| Signal ten | 2983 | 2983 | 2983 |
| W5 copy | 3000 | 3000 | 3000 |
| Head drain | 3318 | 3318 | 3318 |

The submitted order signals before
the wait. It can start WG0 even when
the lower transfer is late. The order
after the wait would serialize the
two at that point. Each disassembly
also caught six injected changes to
the joins and waits.

Both keep 3776 instruction slots and
168 registers. On CUDA 13.4.92, 62
of 63 bodies match PR 1198, with
no spills or frames, 1190 plain
matrix instructions and all 1936
mixes at opposite register parity.
The submitted change matches all
63 CUDA 12.8.93 bodies and preserves
the 24 and 56 byte frames.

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
