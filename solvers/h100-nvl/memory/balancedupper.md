# Balance the four early multicast copies on the final L4 step

## Hypothesis

On the last L4 step, the third
warpgroup can submit its upper
matrix instructions when the
first four packets have arrived.
They carry all 32768 bytes of the
upper weight and at least the last
8192 bytes of the upper activation.

My PR 1209 distributed the weight
among three sources but keeping
the 12288 byte activation packet
set a floor on the largest command.
My PR 1208 shortened the activation
but retained 16384 byte weights.
This test changes both sizes at
once, using exactly the senders
and return table from PR 1209.

With three weights the largest
must be at least 10923 bytes. At
256 byte granularity, 11008 is
the minimum. If the longest packet
is on the critical path and the
source gets 32 bytes per cycle,
1280 fewer bytes would be worth
40 cycles per visit, about 0.47 ms
across 16645 visits at 1410 MHz.
The larger second request and
address calculations could erase
that saving. This is an estimate.

## Controls

I compared the top-level sources
and verified the five trial rates
on the H100 NVL at the 400 W
setting with CUDA 13.4 and driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [aa5bf298](https://github.com/Layr-Labs/tpow.fast/actions/runs/51110405788) | 1306.850 | 1408.58 | 366.94 | 0.1082 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [99b34878](https://github.com/Layr-Labs/tpow.fast/actions/runs/51126575775) | 1305.086 | 1407.77 | 367.18 | 0.5638 |

PR 1209 reached 1307.587 TOPS.
Its last three trials averaged
1307.292 compared with 1307.442
for PR 1198 and 1306.550 for
PR 1208. Those differences are
too small to settle the ordering.
I retained the early release of
PR 1198 in all three test builds.

My PR 1222 changed the middle
group's waits on the L3 side.
The last three averaged 1305.074.
I restored the original waits.

## Transfer schedule

Only tpow_solver.cu differs from
PR 1209. The change is specific to
the square closing clusters on
CUDA 13. Define d as the XOR of
the logical row and column. The
table gives byte ranges within
the upper X or W panel, exclusive
of the end.

| d | Array | Begin | End | Bytes |
|---:|---|---:|---:|---:|
| 0 | W | 0 | 11008 | 11008 |
| 1 | W | 11008 | 22016 | 11008 |
| 2 | X | 13824 | 24576 | 10752 |
| 3 | W | 22016 | 32768 | 10752 |

The first barrier expects 43520
bytes and the second expects
71168. The second includes the
first 13824 bytes of upper X and
all of lower X and W. The two
lower X halves keep their tensor
copies. The upper X ranges use
linear multicast with the original
early eviction hint. The weights
use the original late eviction.

Every row and column contains
each value of d exactly once.
X has four readers in its row.
Every W request has four readers
in its column. The corresponding
four return votes remain necessary
before the first send. The senders
wait for all those votes on their
own empty barriers, after posting
their votes to other senders.

The upper activation range used
by WG2 begins at 16384, inside the
early part. The other groups need
the later bytes and still take both
acquires. WG2 also takes the second
acquire before submitting its lower
half. The alias for W5 is unchanged.

## Independent tests

I compared the extracted request
body to an independent host model.
I checked the addresses, masks,
alignments, return roles and wait
phases on every visit in all four
clusters of sixteen blocks. Every
receiver checked all 448 intervals
of 256 bytes for overlaps, holes,
wrong sources or wrong barriers.
I checked the additional constraint
on the last 8192 activation bytes
and the exact per-rank lengths.

| Measure | CUDA 12 path | CUDA 13 path |
|---|---:|---:|
| Receiver visits | 1065280 | 1065280 |
| Requests | 2130560 | 2396880 |
| Destinations | 8522240 | 9587520 |
| Bytes received | 122174832640 | 122174832640 |

The separate handshake model
ordered all 45056 events over
256 visits, with 64 early and
80 remaining reverse edges per
cluster. The transfer model caught
18 injected faults per compiler
configuration. The handshake
model detected another five. I
ran those tests for all three
variants. I also compared the
coverage, dirty buffer, host,
walk, credit, address, D4, bias
and graph checks. I normalized
the separately tested high return
table in the bias and graph tests.

## Native inspection

I also built variants with an
8192 byte activation and the same
weights, and a 10240 byte activation
with weights of 11264, 11264 and
10240. The former pushes another
2560 bytes onto the later transfer.
The latter increases the longest
early request by 256 bytes.

On CUDA 13.4.92 each option has
3784 slots and 168 registers on
the square closing body. Relative
to PR 1198 this adds eight slots,
replaces one 2D copy site with
two linear sites and preserves the
phase check, matrix, barrier and
reduction counts. I verified the
43520 and 71168 byte constants,
gate nine and ten releases, W5
request and return join. The other
62 bodies match. There are no
frames or spills. All 1190 plain
matrix instructions and all 1936
mixes at opposite register parity
remain.

On CUDA 12.8.93, all 63 bodies
match PR 1198 including the same
24 byte opening frame and 56 byte
closing frame.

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
