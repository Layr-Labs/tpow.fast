# Preserve temporary bytes across the three-source closing schedule

## Hypothesis

PR 1237 from toufic0710 improved
on the median of PR 1229 by
3.257 TOPS. The entire difference
between those sources is a change
to the selectors in pack_top.
I want to know whether the same
change helps on a different
closing path. That would make
the observation more useful
than a single timing comparison.

I used my PR 1209 as the control.
I kept the 12, 12 and 8 KiB copies
of the upper weight panel. The
remaining closing transfers use
the original linear copies. The
release at barrier ten still
precedes the W5 load.

## Measured comparisons

I checked the worker sources and
recomputed all five rates from
the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |

The mean of the last three rates
was 1306.416 in PR 1229 and
1309.202 in PR 1237. My PR 1198
and PR 1209 reached 1307.442
and 1307.292 on this measure.
The latest result is encouraging.
Neither the comparison nor the
register counts below establish
a power saving.

## Operation

Only pack_top in tpow_solver.cu
changes. I adapted the selector
choice in PR 1237 to this worker
for CUDA 13. The existing CUDA
12 expression remains available.

Label each source by its word and
byte index, counting from the low
end. The two intermediate words
contain a0 b3 a2 a3 and c0 d3 c2 d3.
The final selection takes bytes
3, 1, 7 and 5 from their concatenation,
giving a3 b3 c3 d3. The same bytes
leave the original function, which
forms a3 b3 a3 b3 and c3 d3 c3 d3
before selecting 0, 1, 4 and 5.
The products, bias, addresses
and reset constants are unchanged.

I also tested using d and c in
that order in the second operation
with selector 0x3710. With the
original order, 0x7354 achieves
the same temporary. Both place c3
and d3 in the final two positions.
Selector 0x7613 then recovers the
same four output bytes.

## Native checks

I compared the 128-bit instruction
encodings on CUDA 13.4.92. Exactly
2640 instructions differ from my
PR 1209. There are 1760 changes
from 0x7373 to 0x3270 and 880
from 0x5410 to 0x5713. Every
changed bit belongs to a PRMT
immediate. The other bits all
match, including the registers
and scheduling controls.

I followed the temporary
destinations from each PRMT
to the final write in the two
square kernels. I counted a
retained byte only for a write
to the same register where the
same byte already occupied that
position. For a final write this
includes duplicate bytes in the
original expression.

| Selectors | Opening | Closing | Total |
|---|---:|---:|---:|
| Original | 58 | 29 | 87 |
| Common 0x3270 | 163 | 208 | 371 |
| Reversed second pair with 0x3710 | 110 | 120 | 230 |

The reversed pair changed the
compiler's choice of registers.
The number of temporaries reusing
their first input fell from 116
to 63 out of 256. That cost more
positions than the final write
saved. I chose the common selector.

There are 23 changed bodies and
40 identical ones. Every register
count and length matches PR 1209.
The openings and closings on the
square grid use 164 and 168
registers. There are no spills
or frames, all 1936 mixes retain
opposite parity and there are
1190 plain matrix instructions.
On CUDA 12.8.93 all 63 bodies
match including the two existing
frames of 24 and 56 bytes.

## Host checks

I extracted the helper from my
candidate, the reference and the
two alternatives. I also checked
the original pair of files from
PR 1229 and PR 1237. In each
version the output traced to
indices 3, 7, 11 and 15 in the
sixteen input bytes. I changed
one selector digit at a time to
each of the other seven indices.
The test distinguished the 56
mutations that change a selected
byte from the 28 that only change
ignored bytes.

The host replay compared direct
shifts, the original helper and
both compiler paths on 2232448
packs per version with undefined
behavior checks. These include the
128 basis vectors, every possible
byte in each position, 131072
correlated cases and 2097152
multiply and add cases. All matched.

The coverage, bias, D4, dirty-buffer,
credit and progress tests match
the control. I checked the upper
panel transfers separately on
both toolchain paths, including
the 45056 event graph and five
faults. The scheduling code is
unchanged.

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
