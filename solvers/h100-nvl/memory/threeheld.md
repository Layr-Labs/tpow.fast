# Keep three L4 bias pairs and ten L3 pairs within the mapped worker

## Hypothesis

I tested the largest additional
group of L4 bias pairs that I have
kept in the routed closing kernel
without spilling. Each pair carried
between visits can remove one 64-bit
shared load per thread per revisit.
Extra live registers can change the
instruction schedule or cause spills.
I kept the same early load count on
every layer so the first visit still
gets exactly the same data.

## Evidence

I matched the top-level source hashes
and recalculated all five rates from
each archive. These are H100 NVL runs
with the 400 W setting, CUDA 13.4
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [39a656d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081101153) | 1301.122 | 1400.68 | 367.86 | 0.5465 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |

PR 1177 by patternrecognition9-del
keeps fixed bias panels across visits
on the first four hidden products. It
also uses linear copies for the closing
weights. My PR 1181 kept all four
mapped weights with eight of ten
early pairs carried on the main L3
path and no carried pairs in L4.

My PR 1184 combined the mapped
weights with retention of ten L3
and two L4 pairs using the other
settings of PR 1177. Its fastest
trial reached 1313.134 TOPS. Its
median took 5.516 ms longer than
PR 1181 at a 3.85 MHz higher clock.
The five trials spanned 0.6207%.
I cannot infer an advantage from
the fastest trial alone.

I dropped the split handoff after
PR 1183. Rian-T's PR 1182 combined
the split handoff with higher early
counts in the opening, other changes
to the closing loads and host settings.
I kept the opening from PR 1181. I also
kept its original pair rule after
my PR 1185 took 3.377 ms longer.

## Changes relative to PR 1181

Only tpow_solver.cu differs. I hold
all ten early pairs in the routed L3
body and the first three of six in
the routed L4 body. The last three
in L4 still reload on every visit.
The L3 mid and narrow regular bodies
retain six and four pairs respectively
as before. L4 mid can carry six when
compiled for that role. The current
mid assignment runs L3. I only enable
the new paths on CUDA 13 and later.

I retained the 516 packets in a full
bundle, saturated integer instructions,
512 ns producer retries, paired output,
weight maps and host CPU controller.
The opening retains ten pairs on
the square path and eight on the
four by two path.

## Lifetimes

For a fixed column the transfer
places the whole 1024-byte bias panel
in bank zero on step two of the
first visit. Step fifteen acquires
its data before the early loads. The
read-only bias panel has no other
writer during these visits. A pair
uses two adjacent 32-bit words. Its
first word is at eight times the pair
index plus twice the low two bits
of the lane index. Neither the lane
nor the fixed column changes between
visits. The pair stays in this
thread's private register array and
the epilogue keeps its original swap.

On a supplemental column both the
column and its bank can change. Those
paths continue to reload their data.
All registers are private to a single
launch. A zero-length loop never uses
the array.

## Checks

I tested the extracted load and bank
decisions with the actual transfer
function. I used unique identities
for both words in a pair and compared
all uses with the independent column
and bank calculation. Lengths were
0, 1, 2, 17, 34, 264, 17159 and 17160
on each compiler path, including
synthetic boundary cases. I checked
the sixteen column positions and
four lane classes.

| Host model | Visits | Early pair loads | Loads skipped |
|---|---:|---:|---:|
| Eight in L3, none in L4 | 50985664 | 171820128 | 101950720 |
| Ten in L3, none in L4 | 50985664 | 167387488 | 106383360 |
| Ten in L3, three on routed L4 | 50985664 | 147440608 | 126330240 |

These are test totals. The matrix of
cases includes both choices for the
mid assignment. I checked 2226624
transfers and 3263082496 word uses.
All 21 injected errors were caught,
including corrupting the last held
pair and skipping the first required
reload on the routed path.

Eleven generated sources matched
PR 1145 after path normalization.
I also regenerated the opening credit
check and dependency graph and matched
both to PR 1181.

## Compilation

In CUDA 13.4.92, 63 of 64 bodies matched
PR 1181 exactly. The routed closing
body kept 3888 instruction slots and
168 registers. A single branch skips
ten L3 loads after the first visit.
The three lowest L4 addresses have
the same predicate. The next three
remain unconditional. I also compiled
eight plus three and ten plus zero.
All three combinations kept the same
size and register count. The ten plus
three case covers the most early loads.

The four-pair build on the five-strip
schedule of PR 1184 needed an eight-byte
frame. I did not carry that choice over.
This CUDA 13 build has no frames or
spills. All 1190 matrix sites retain
saturation and all 1936 mixes retain
opposite register parity. On CUDA
12.8.93, all 64 bodies matched PR 1181
including the three existing frames
totaling 128 bytes.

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
