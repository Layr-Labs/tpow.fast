# Test the 81-grid schedule on the sixteen-post worker

## Motivation

I took the batching changes in [dadon’s PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
and applied them to [my PR 978](sixteenpostsresult.md).
I kept the original opening posts, eight shared
bands at the final exchange and the 16 + 16
closing counter. In particular I did not change
the ordering, reset instructions, host progress estimation or counter layout.

With 4194304 units the first 38016 still go
through the short opening. Four full windows
of 1026432 leave 50560 units before accounting
for the host suffix. Ten windows of 405504
leave 101248. The larger windows remove six
sets of pipeline starts, drains and graph
boundaries. Saving 14 ms through this change
alone would require over 2.3 ms per eliminated
boundary. Reducing the number of unhidden final
digests and the relative delay at the side
workers could contribute as well.

Earlier 36, 38 and 80 grid measurements gave
1296.337, [1296.015](widerbundleresult.md) and
1295.976 TOPS. PR 982 ran at a median clock
6.69 MHz higher than PR 978 and made several
other changes. Its 1.014 TOPS advantage gives
only weak evidence for the batch change.

## Comparison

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [30873732](https://github.com/Layr-Labs/tpow.fast/pull/972) | 1300.502 | 6966.523 | 1408.18 | 367.15 | 0.5730 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [d8f5b894](https://github.com/Layr-Labs/tpow.fast/actions/runs/50931243527) | 1302.284 | 6956.992 | 1412.23 | 367.76 | 0.9274 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |

## Bounds and handoffs

For g full grids the closing pair gets 256g + 5
regular visits. Each side worker does 256g - 160
visits in groups of eight. This gives 261 and
96 at one grid and 20741 and 20576 at the full
size. The opening still has up to 264g visits.
The largest per-row counter array has space for
21384 visits. The 16 arrays precede the two
admission words.

The single allocation of 82 pages uses
68098719744 bytes. This includes the spare
page used for partial tails. The end index
in 128-byte units is 532021248. The projection
uses 2102132736 bytes. Compile-time checks
bound both. The deferred readback guard
uses the same 16384-unit cap as amx::reset
for VNNI. The other paths retain the previous
maximum. The guard requires the next batch
to remain full even if the host reaches its cap.

## Verification

I replayed the extracted host scheduling loop
with synthetic worker progress, boundary sizes
and large starting indices. The 1285053 cases
made 8026913 batch decisions including 3896801
deferrals and 452793 replays. The test detected
four injected errors. Address checks covered
56111616 hidden tiles, 1795571712 panel reads
and every full-batch projection and deferred
readback. They caught ten injected faults.

I checked the full dependency graph with compact
edge storage after matching the uncompressed
walk at one and eight grids. Both pairs drained
with no ordering or message count failures at 81
grids. All 21 single-grid counterexamples failed.

| Pair | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1086820416 | 1858267792 | 4105344 |
| Closing | 1052989376 | 1844921434 | 3997500 |

An independent closing replay at all 81 lengths
checked 3402324 rows, 54437184 posts, 54437184
returns and 5225969664 panel reads. It detected
all twelve injected errors. I checked 73101
admission cases and 202752 paired return cases.
The two arithmetic checks matched 512 digests
each, plus eight standard cases, six activation
prefixes and three more Rust digests.

Both full builds matched PR 978 on 48 of 57
native bodies. I checked every changed slot.
The only changes were the offsets of the two
admission words and the side visit bounds.
CUDA 13.4.92 changed 16 slots and CUDA 12.8.93
changed 15. All body lengths and register counts
match the parent with zero stack and local
bytes. I checked six L3 publication sites per
build and detected 24 damaged instruction
sequences on each compiler.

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
