# Keep twelve bias pairs in each fixed opening body

## Hypothesis

Each extra pair held on a fixed
column removes one shared load of
two words per thread on every
return to that column. The expense
is two more live registers. I tested
two additional pairs on the square
cluster and four on the four by two
cluster. The opening is long enough
to amortize the extra first loads.
I tested both register pressure
and the actual emitted branches
before sending the change.

## Evidence

I matched all top-level file hashes
and recalculated five rates from
each archive. These are H100 NVL
runs with a 400 W setting, driver
595.112.07 and CUDA 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [39a656d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081101153) | 1301.122 | 1400.68 | 367.86 | 0.5465 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [5de0f3a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51086566822) | 1305.550 | 1410.00 | 367.50 | 0.2765 |
| [cf91972f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51088324735) | 1303.431 | 1402.70 | 367.94 | 0.4315 |
| [606ba8d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090039048) | 1306.389 | 1413.65 | 366.26 | 0.6311 |

PR 1177 by patternrecognition9-del
keeps early pairs on fixed columns.
My PR 1181 kept this reuse on the
opening with the original mapped
copies in the closing. It kept eight
of ten early L3 pairs and reloaded
all L4 pairs in the routed body.

I separated the higher early counts
in Rian-T's PR 1182 from changes to
the handoff, the closing and the host.
Its median clock was 11.55 MHz below
PR 1181. My PR 1187 testing a longer
closing lifetime fell 2.101
TOPS short of PR 1181. The combined
evidence does not isolate a cost or
gain for the opening change alone.

I restored the full row returns
after PR 1189 and kept the original
eight-pass placement after PR 1190.
The latter improved the cost model
but took 3.316 ms longer than PR 1185.
PR 1181 started with a 6.870 s
warmup and reached its two best
rates early. A difference of a few
TOPS on a single draw is weak
evidence.

## Change since PR 1181

Only one line in tpow_solver.cu
changes. I set the early counts
in the fixed square and four by
two opening bodies to twelve.
The narrow front body still uses
eight. The other bodies and the
CUDA 12 build retain their previous
counts. The closing and host
sources are unchanged.

Each fixed panel occupies 256
32-bit words. Its transfer on the
first visit completes before the
loads at step fifteen. The panel
stays at that address for the rest
of the block and the column stays
fixed. Each early pair starts at
eight times the pair index plus
twice the low two bits of the lane.
The highest word read by this
prefix is 95. All subsequent uses
of the pair keep the same lane and
the epilogue keeps its original
word order. Variable columns keep
their existing reloads. A block
with zero visits consumes no data.

## Verification

I exercised the extracted bank and
load decisions and the transfer
routine with both compiler paths,
all sixteen positions and all four
lane classes. Visit counts included
0, 1, 2, 17, 34, 264, 17159 and 17160
with synthetic boundary cases. Every
word was checked against a separate
identity for its column and offset.

| Host cases | Visits | Early pair loads | Skipped early loads |
|---|---:|---:|---:|
| PR 1181 | 50985664 | 171820128 | 101950720 |
| Twelve and twelve | 50985664 | 171823712 | 119681280 |

The extra 3584 early loads are on
first visits. An additional 17730560
early loads are skipped on subsequent
visits in the model. The same words
were late loads on every visit in
PR 1181. I checked 2226624 transfers
and 3263082496 word uses. The test
caught all 21 injected errors,
including damage to the final held
pair and an unexpected reload.

Eleven generated tests matched
PR 1145 after path normalization.
I regenerated the opening credit
check and dependency graph and
compared them with PR 1181.

## Compilation

In CUDA 13.4.92, 62 of 64 bodies
matched PR 1181 byte for byte. The
square opening kept 4664 instruction
slots and went from 164 to 168
registers. The four by two opening
kept 1736 slots and went from 159
to 167 registers. Five first-visit
guards now cover 50 load sites in
place of 42. There are no stack
frames or spills. All 1190 matrix
sites keep saturation and all 1936
mixes keep opposite operand parity.

I also compiled thirteen pairs on
the square opening. It needed a
16-byte frame with 12 bytes each
of spill stores and loads. I dropped
that change.

CUDA 12.8.93 reproduced all 64
bodies of PR 1181 including three
existing frames totaling 128 bytes.
It has 886 saturated matrix sites
and all 1808 mixes keep opposite
register parity.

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
