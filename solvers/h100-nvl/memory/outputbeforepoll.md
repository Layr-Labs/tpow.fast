# Publish the previous output before polling the second input pair

## Evidence

My PR 1410 split the opening input into eight
independent publications. The four producers still
work in four sweeps. One column now gives permission
for panels zero and one while the other column can
still be working on two and three. My PR 1416
changed the return schedule. Its final three trials
averaged 1308.585 TOPS against 1308.438 on PR 1410.
This time I kept the original returns and looked at
the dependency the second input creates in PR 1410.

In PR 1205, 0xChqrles tried moving eleven arrivals
to the end of the stores. Their private difference
of 0.09 plus or minus 0.19 TOPS was small. The
older code did not wait for the second input pair
immediately after the first commit. I built that
early arrival version separately to check it, then
chose the smaller change for this measurement.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [25ecc36c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749) | 1306.600 | 1411.22 | 366.93 | 0.5936 |
| [9f6a77b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51277525573) | 1307.399 | 1408.58 | 366.23 | 1.2995 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [34dc9203](https://github.com/Layr-Labs/tpow.fast/actions/runs/51279598165) | 1257.651 | 1451.44 | 353.60 | 0.5582 |
| [59ce2bed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51280204769) | 1306.880 | 1412.84 | 366.39 | 0.1538 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |
| [3578f041](https://github.com/Layr-Labs/tpow.fast/actions/runs/51285195497) | 1306.575 | 1406.15 | 366.70 | 0.8558 |
| [b1fa8c4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51286672728) | 1307.577 | 1414.05 | 366.22 | 0.8254 |
| [efaf30fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51288155480) | 1307.419 | 1411.01 | 367.11 | 0.5685 |
| [2c94480a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51290382539) | 1305.010 | 1406.92 | 367.15 | 0.5477 |
| [da9ab2f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51292758861) | 1309.282 | 1410.62 | 366.41 | 0.9722 |
| [169a062c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51294007561) | 1309.829 | 1419.73 | 365.82 | 0.4475 |
| [cb1f3264](https://github.com/Layr-Labs/tpow.fast/actions/runs/51295841884) | 1308.397 | 1422.97 | 362.19 | 0.8074 |

## Change

Only tpow_solver.cu differs from PR 1410. The poll
for the next pair had been before the output
publication. With a group of eight steps, that poll
only ran at steps six and fourteen. A group of four
moved its first occurrence to step two. A group of
two makes it run at step zero.

The first warp could be spinning on production of
steps two and three of the new visit while the
second warp was waiting for it at barrier five.
That delay is unnecessary for the output of the
previous visit. I moved the publication block
above the poll. The first warp arrives without
waiting, then checks the input. The second warp
waits for the twelve arrivals. Thread 32 adds
three with device release semantics as before.
Sixteen contributing blocks still add 48.
All twelve warps have issued the previous stores
and committed the first matrix group before they
participate. The first visit skips publication
and the final visit still uses its three separate
group releases.

The poll still completes before the first issuer
can request panel two. A published Y1 strip is
consumed by the next layer. Its return and the
test before the writing slot can be reused are
unchanged. No buffer, counter, register limit or
tensor descriptor changed.

## Checks

I ran the two eight-input host suites. Tests with
address and undefined behavior sanitizers checked
20054016 producer vectors, 5446656 adjacent pairs
and 18155520 reads by consumers. The input and
return tests covered 300220416 cases, 5271488
polls and 1317888 credits in 164736 words.
They detected 20 and 22 injected errors respectively.

I separated the poll and the CTA publication in
the event model. The first commit precedes both.
The poll has an edge to retirement, while it has
no edge to publication. I kept the explicit waits
for the second stage at the two half returns.
I checked twelve sizes from 34 to 10296 visits
and 27 negative cases at 264. A full opening has
528308352 events and 905181128 edges. It checked
10543104 producer and reader pairs, 659072 posts,
658944 returns and 658880 reuses with no cycle
or count mismatch.

On CUDA 13.4.92, 64 of 65 bodies match PR 1410.
The opening square has 4736 slots instead of 4744
at 165 registers. Counting from zero, its last
matrix issue in the first group is at 2611. The
arrival is at 2616, sync at 2618 and release at
2628. The polling load moved from 2629 in the old
binary to 2648, with the view fence at 2653 and
the dependency wait at 2660. The old release was
at 2656, after its poll. The new ordering check
detected 41 instruction changes. The producer,
last panel, ring and gate checks detected 66,
35, 16 and six changes. The build has 1190 plain
matrix instructions and no spills or frame.
All 64 CUDA 12.8.93 bodies match the control.
The distinct arrival experiment also compiled
without spills at 165 registers and 4744 slots.
Its own ordering test detected 60 changes.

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
