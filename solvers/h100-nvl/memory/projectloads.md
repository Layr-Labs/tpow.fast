# Reset the last 32 accumulators during the projection

## Hypothesis

The source in PR 1198 sets 32 words
of the next accumulator set between
the projection commit and the drain.
On CUDA 13 the compiler emits no reset
moves in that interval. Many scalar
resets end up after the reductions.
I use the otherwise empty interval to
fetch these 32 words. The shared loads
may also compete with the projection
for bandwidth.

## Measured controls

I compared the top-level sources and
checked the five rates for each run
on the H100 NVL at the 400 W setting.
The driver was 595.112.07 and CUDA
was 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [07542bf2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50937735746) | 1300.129 | 1409.59 | 367.79 | 0.2094 |
| [28468304](https://github.com/Layr-Labs/tpow.fast/actions/runs/51028564932) | 1294.196 | 1412.23 | 369.57 | 0.1319 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |

PR 987 had vector resets in both the
projection interval and between the
reductions. PR 1110 used volatile
shared loads throughout the first
three conversions. My PR 1202 tested
a quarter of their resets as vector
loads. Its median was 0.781 TOPS
below PR 1198. Using the last three
rates as in PR 1191 by 0xChqrles,
the means were 1305.864 and 1307.442.
PR 1200 and PR 1201 also trailed
PR 1198 by both measures. I used PR
1198 as my direct parent.

## Change since PR 1198

Only tpow_solver.cu differs. I
isolated the eight vector loads to
the square L4 worker on CUDA 13 or
later. The first three conversions,
all gates and the request for the
next step one are unchanged. The
other workers keep their scalar
projection resets.

After committing the projection,
each lane initializes next words
96 through 127 with eight aligned
shared loads of four words. The
source is the same read-only reset
vector as in the other layers. One
thread initializes it before the
cluster join. The vector at byte
offset 0x38850 follows the two head
barriers. Its last byte is within
the shared allocation.

The projection has its original
eight matrix operations and the same
drain before any reader returns
stage one. I retained the delayed
reset from PR 1132. The reduction
loop sets five words per iteration,
starting at 16 and ending at 95.
Words zero through fifteen wait
until the loop finishes. The low
and high halves of the output pair
retain their original order and
offsets. The same sixteen partials
contribute to every result.

## Native inspection

I compiled the original code and two
alternatives on CUDA 13.4.92. For
each I checked the last two stages,
gates nine and ten, copy, acquisition,
projection commit, drain, return,
eight paired reductions and the next
2D input multicast. Positions are
zero-based instruction slots.

| Worker | Commit | Vector loads | Drain | Return join | Next copy | Slots |
|---|---:|---|---:|---:|---:|---:|
| PR 1198 | 3316 | none | 3318 | 3323 | 3528 | 3776 |
| Four loads | 3316 | 3318 to 3321 | 3322 | 3327 | 3516 | 3768 |
| Eight loads | 3316 | 3318 to 3325 | 3326 | 3331 | 3504 | 3752 |

I selected eight because they cover
all 32 target registers, R120 to
R151, before the drain. The compiler
advances the next input copy by 24
slots. The schedule still needs real
timing to assess any bandwidth cost.

Both options retain 168 registers
and match PR 1198 in the remaining
62 bodies. Neither has a frame or
spill. All 1190 plain matrix sites
and all 1936 mixes at opposite parity
remain. On CUDA 12.8.93 the submitted
worker matches all 63 bodies and
retains the 24 and 56 byte frames.

## Host verification

I checked the exact source before
and after the small reset block
against PR 1198. I extracted the
actual split, reset loops, output
addressing and packing. I replaced
each vector load by four tracked
assignments after checking the PTX
operands and address. I required
the right initial value exactly once
at every slot and checked the number
of resets before each output pair.
I also checked that no low slot is
reset before all output pairs issue.

For both builds I exercised routed
and fallback paths, both compiler
guards, 384 threads and two rows
over 32 random patterns. Each test
made 98304 calls, checked 786432
paired adds and 12582912 reset words
and caught nine injected faults.
The two tests saw 98304 and 196608
vector broadcasts respectively.

The generated full coverage, walk,
host schedule, dirty buffer, row
graph and bias checks matched PR
1183. The credit check matched PR
1160 and the address and D4 tests
matched PR 1181 after normalizing
the source paths.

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
