# Revisit the diverted projection strips with two ordinary pages

## Why try one fewer page

[PR 977](https://github.com/Layr-Labs/tpow.fast/pull/977)
took 43.921 ms longer per trial than the regular
[eight-band worker](returneightresult.md).
I matched their first three timed calls at
identical reported start and end temperatures.
PR 977 was slower on each, by 2.392, 5.310
and 5.384 TOPS. Its median power rose by
2.51 W and the reported clock fell 21.69 MHz.
Whole-trial readings do not establish which
part of the redesign is responsible.

The three regular pages use 9 MiB alongside
the additional storage used by both pairs.
I removed one of the three. This trims the
frequently accessed regular portion to 6 MiB
and allows indexing by the low bit. The
tradeoff is less time for a reader to return
its last copy before the page is reused. Each
diversion can also leave the readers without
a new row for a while. A win over my two
controls would require a substantial recovery
of the lost clock without lengthening the
waits too much.

## Controls

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [050dc475](https://github.com/Layr-Labs/tpow.fast/actions/runs/50926759673) | 1295.123 | 6995.458 | 1391.96 | 369.48 | 1.0021 |

The earlier experiments with unequal work
scored 1247.455 TOPS in [1411d36d](unequalvisitsresult.md)
and 1267.890 in [8298cdae](moreprojectionresult.md).
The closer comparisons are the runs diverting
part of each group in [41e4240f](delayedgroupsresult.md)
at 1286.241, [ded15fec](deferredweightsresult.md) at
1289.329 and [9eaec7c0](splitstripsresult.md) at
1290.132. Here I retain the fixed assignments
and the three streams of PR 977.

## Addressing and checks

The page count is the only functional source
change since 050dc475. At 32 grids the regular
writers still process 8258 visits and regular
readers process 8130. The regular reader sends
one return after receipt of the final stage.
The writer now waits for the sixteen returns
of the strip two groups back. This adds 64
reuse checks across the regular writers. That
is 192 additional group orderings in the full
dependency graph.

The first two pages hold the regular strips.
The next holds two alternating slots and the
last 128 hold one group of four strips each.
The projection pair that follows the 6080
ordinary paired visits takes eight columns
of each diverted strip. The observer pair
takes the other eight. Neither returns its
diverted strips. The memory is reused only
after both streams join the main stream.

A replay of all 32 grid counts checked
8921088 tiles and 285474816 panel offsets
per layer. The largest end offset fell from
415236096 to 412090368 bytes. All twelve
negative tests failed as intended. I tested
both versions of the role code for each of
the 720 side permutations and 5040 main
permutations independently. The simulation
checked 614880 dispatches per outcome on
each compiler branch, including cancellation
and a pair outside the six-entry table.
The admission model covered 110592 cases.

The dependency graphs at 1, 8 and 32 grids
drained on both issuer routes even with the
observer pair scheduled after all original
blocks. The 32-grid graph covered 424991233
nodes, 727192550 edges and 1565124 ordered
uses. I counted 1590096 posts and 521840
returns. All twelve one-grid faults caused a
cycle or a mismatch.

Both host reference checks matched 512 digests
each, eight standard vectors, six activation
prefixes and three extra Rust digests.

The paired return check covered 202752 thread
cases and detected five injected faults. I
compared the compiled code with PR 977. The
same 54 of 57 bodies match on both toolkits.
The three closing routines retain all register
counts with no stack or local allocations.
CUDA 13.4.92 emitted 3328, 2280 and 5032 slots
for the square, middle and paired kernels.
CUDA 12.8.93 emitted 3192, 1680 and 3648.
I compiled a separate version with natural
L3 input order. Its projection needed the
inverse map and two additional registers on
the square kernel. I kept the original order
to isolate the page count.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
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
