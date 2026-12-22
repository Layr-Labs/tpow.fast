# Return Y1 and Y3 from the regular transfer waits in the second warp

## Hypothesis

The second and fourth hidden layers
return a global credit once their
last overlapping source band has
reached shared memory. The transfer
issuer checks that band in advance.
Every thread checks it again on the
following step. I want to remove the
first wait and let the issuer move
on to the next transfer.

The risk is delay of the reader
credit while waiting for the ordinary
stage. I chose the second warp so it
can issue the credit before the first
warp finishes preparing its next copy.

## Evidence

I compared the top-level files and
recomputed all five rates in each
archive. The H100 NVL had a 400 W
setting, driver 595.112.07 and CUDA
13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [36daa293](https://github.com/Layr-Labs/tpow.fast/actions/runs/51091546534) | 1304.644 | 1409.80 | 367.48 | 0.1424 |
| [5d21aa8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51093315980) | 1301.874 | 1404.32 | 367.22 | 0.9385 |

I used the final-three comparison
suggested by 0xChqrles in PR 1191
alongside the official median.
PR 1181 still has the best median
in the table. PR 1185 has the best
mean of trials three through five
among these controls. Their first
warmups both took 6.870 s to three
decimal places.

| PR | First warmup s | Mean of trials three through five TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1191 | 6.889 | 1304.733 |
| 1192 | 6.904 | 1304.603 |
| 1193 | 6.872 | 1299.119 |

I discarded both the wider opening
prefix in PR 1192 and sharing three
groups of bias words in PR 1193.
The latter started with a 1309.387
trial but lost 12.218 TOPS between
the first and last timed trials.
I kept the private prefixes of
PR 1185 and its eight assignment
passes.

## Change since PR 1185

Only tpow_solver.cu changes.
My earlier PR 1165 moved three
notifications to warp one. It
kept both early waits and took
9.102 ms longer than PR 1160.
This version keeps the Y3 publisher
on warp eight. I moved just the
reader returns for Y1 and Y3.

| Input | Shared bands | Old issuer step | New release step |
|---|---:|---:|---:|
| Y1 | 10 | 8 | 9 |
| Y3 | 12 | 10 | 11 |

Steps start at zero. I only change
the CUDA 13 and later paths and
keep the supplemental Y3 path,
the original input protocol and
the prefilled paths. I retained
the projection, memory layouts,
retry delay, 516 full packets and
all CPU work.

## Dependency argument

Each next writer overlaps its
predecessor only in the bands that
the reader visits first. By the
acquisition of the final shared
band the earlier copies have all
completed. The local matrix work
reads its private stage. The
ordinary release of that stage is
unchanged.

The two prefix lengths are even
and below sixteen. The new reader
action always uses an odd step in
the ordinary branch. It cannot
enter the special final-step logic.
Thread 32 runs the same stage wait
as the rest of the block before
adding one credit at GPU scope
with release ordering. It runs once
per regular reader. The producer
still needs all sixteen returns
following the 48 publication credits
before it may overwrite any shared
part of the next row.

## Host verification

I extracted the new guards, address
expressions and old branches into
a lane test. I varied all 32 election
positions on four rows and six
columns including the role boundaries.
I also checked every full visit on
four rows and sixteen columns with
the relevant lanes. Across the two
compiler paths I checked 92143504
lane cases, 4403712 visits and
4397568 credits. All 2198784 extra
waits belonged to the old path. The
test caught 18 injected errors.

In the dependency graph I added
an explicit node between the ready
wait and the first matrix group.
It supplies one outgoing edge to
the reader total and another to the
local group. I checked transfer,
gate, first and last visit, reset,
regular return and supplemental
ordering for 34, 264, 265, 511, 838
and 2112 input visits. The twelve
clean schedules totaled 422989120
nodes and 698156764 directed edges.
All were acyclic and matched the
expected counts. All 38 fault
runs produced the expected cycle
or count mismatch.

Eleven generated tests matched
PR 1185 after normalizing paths.
The exact assignment test matched
PR 1185 after the same normalization.
The generated bias test matched
PR 1181.

## Compilation

In CUDA 13.4.92, 60 of 64 kernels
matched PR 1185. Each changed body
has three fewer phase checks in
its machine code. A single wait
loop can have multiple checks.

| Kernel | Before slots | After slots | Before registers | After registers |
|---|---:|---:|---:|---:|
| Square opening | 4664 | 4656 | 164 | 164 |
| Mid opening | 1736 | 1728 | 159 | 160 |
| Front side | 8080 | 8064 | 162 | 162 |
| Square closing | 3888 | 3880 | 168 | 167 |

I checked the four release sites
against a second build that sends
after committing the matrix group.
The two builds have the same size
and register counts. This build
has zero matrix instructions
between the final phase check and
the credit. The other has eight.
I chose the earlier release to
avoid delaying the next writer.

There are no frames or spills.
All 1190 matrix sites keep saturation
and all 1936 mixes use opposite
register parity. CUDA 12.8.93
reproduced all 64 kernels of PR
1185 including the three existing
frames totaling 128 bytes.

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
