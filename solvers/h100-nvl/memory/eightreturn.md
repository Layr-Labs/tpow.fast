# Return the Y1 overlap after eight transfers of paired panels

## Evidence

My PR 1510 and the independent
PR 1511 by 0xChqrles contain ten
identical solver files. Their
medians averaged 1310.327 TOPS.

In PR 1216 I delayed the Y1 return
by two steps. The smaller span
could have helped reuse. That
run lost 1.426 TOPS compared to
its control, and the final three
averaged 0.688 less. It did not
have the new eight-page input.

PR 1600 changed the forward wait
using heavy credits on the edge
columns. The second layer could
begin after those four columns
were ready. Its median of 1310.129
was close to the control.

Here I test the opposite handoff.
I reduce the time before L2 can
give back permission to use the
same storage. The counter, first
read and writer checks are unchanged.
I keep the weight panel order of
both visits. The new overlap needs
393216 more bytes of the existing
allocation. Extra cache pressure
can outweigh an earlier return.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [cf493ff7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51119292840) | 1305.977 | 1407.77 | 367.26 | 0.1555 |
| [ac8cc181](https://github.com/Layr-Labs/tpow.fast/actions/runs/51379699126) | 1309.606 | 1408.18 | 366.24 | 0.2542 |
| [01cded80](https://github.com/Layr-Labs/tpow.fast/actions/runs/51400662290) | 1309.925 | 1411.82 | 367.40 | 0.4260 |
| [a9584998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51409443920) | 1308.470 | 1413.85 | 366.95 | 0.2286 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [9821e727](https://github.com/Layr-Labs/tpow.fast/actions/runs/51411159828) | 1309.766 | 1415.47 | 365.63 | 0.4063 |
| [ffce813b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429039359) | 1310.405 | 1412.84 | 366.91 | 0.2471 |
| [60efeeb9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429723048) | 1305.435 | 1402.09 | 367.63 | 0.6037 |
| [97d1f8b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51430521800) | 1310.024 | 1416.37 | 365.46 | 0.3117 |
| [4d5c2fdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431189260) | 1309.167 | 1416.49 | 365.98 | 0.2313 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [8c3a3643](https://github.com/Layr-Labs/tpow.fast/actions/runs/51434511420) | 1305.133 | 1413.08 | 367.45 | 0.2121 |
| [f50af4f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435138054) | 1307.804 | 1408.99 | 366.71 | 0.1127 |
| [9ad350d2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435772819) | 1309.817 | 1411.42 | 366.47 | 0.3025 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [f0a14527](https://github.com/Layr-Labs/tpow.fast/actions/runs/51437601740) | 1310.184 | 1410.82 | 366.09 | 0.4648 |
| [6bb15188](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438242795) | 1309.962 | 1415.07 | 366.15 | 0.1714 |
| [80983d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438874806) | 1308.643 | 1411.82 | 366.65 | 0.3643 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [88217739](https://github.com/Layr-Labs/tpow.fast/actions/runs/51440274221) | 1307.982 | 1410.00 | 366.61 | 0.3840 |
| [152b504a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51440938011) | 1308.895 | 1413.45 | 366.31 | 0.5050 |

## Change

Only schedule.cuh changes the
behavior. I also corrected the
comment above y1_epoch_wait in
tpow_solver.cu. On CUDA 13 the
first eight steps of L2 transfer
all sixteen panels also used by
the next visit. Previously the
overlap was twenty panels.

A band here has two panels. The
stride between panels is 49152
bytes for two row groups. Each
contributes 192 vectors of 128 bytes.
One pair of rows now spans 48 panels
in place of 44. The two pairs use
4718592 bytes of the original
6291456. The X1 allocation and its
translation table stay in place.

Even visits have a displacement of
sixteen panels relative to odd ones.
They read bands zero through fifteen
in order. Odd visits exchange the
order of pairs of bands, starting
at fourteen and fifteen and ending
at zero and one. The two layouts
cover the same physical sixteen
panels in their first eight reads.
The remaining eight bands of a
visit are clear of the entire next
view for that pair of rows.

## Ordering

After issuing step seven and
committing the matrices of step six,
the elected issuer of each L2 block
checks stage one at phase one.
Only after that transfer is complete
does it add one credit with release
ordering. All sixteen blocks for a
row have to return their credits.
Each writer for the next visit
acquires that count at step fourteen
before it permits the stores.

The cumulative count for visit v
still reaches 64v + 48 after all
three producer credits from each
of sixteen columns. Readers take
that count before requesting the
first panel. The addition of the
sixteen reader credits completes
the epoch. A writer of visit v+2
must have seen the return from
v+1. To reach step seven of v+1
each reader has completed all
transfers of v. This protects the
other panels on reuse.

## Checks

I tested spans of six, eight and
twelve bands against the ten-band
fallback. I compiled the schedule
header and extracted the issuer
addresses, early store coordinates,
credit check and release conditions.
I replaced transfers and barriers
with checked observations. I used
both compiler paths, address and
undefined behavior sanitizers and
a separate expression for the
expected placement of each vector.

Each run checked 786432 stores of
sixteen bytes, 1536 input slices,
1572864 vector reads, 2441664 gate
conditions and 1317888 overlap
checks. The latter cover four row
groups, both panels at each of
sixteen steps and 10296 visits.
All 18 injected faults were caught
on each path.

I checked the slot one phase, slow
retry path, address constants,
barriers and increment of the
compiled credits. The tests caught
37 individual instruction removals
on the square, 29 on the middle
and 26 on the side. The separate
input model checked 9216 transfers
and detected 17 mutations. I also
checked the unchanged projection
and closing barriers.

## Compiled resources

CUDA 13.4.92 matches PR 1510 on
61 of 64 kernels. The square has
166 registers and 4128 slots. The
middle still has 159 registers and
grows by eight slots to 1776.
The combined side has 168 registers
and 8248 slots. There are no spills,
1158 plain matrix instructions
and opposite input parity for all
1936 conversion multiplies.
All 64 CUDA 12.8.93 kernels
match PR 1510.

## Decision

Compare the five rates with both
runs of the control. The official
archive has no per-stage counters.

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
