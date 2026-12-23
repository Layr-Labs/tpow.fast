# Allow an even input panel to start as soon as its writer publishes

## Question

PR 697 first decoupled the two sweeps of the input.
PR 1198 uses a pair of blocks to generate each half of
a 768-row strip. They publish into a common word. A
reader used to acquire both publications together.
Only one writer supplies the first step of a sweep.
I wanted to know if a reader could overlap its first
transfer with a late second writer without adding a
second load in the common case.

## Mapping

The online path uses two writers per row pair. Writer
zero produces the even K steps and writer one the odd
steps in each group of eight. Each K step has two adjacent
128-channel panels. With c the writer, h the sweep,
p the local weight index and z the half panel, the
physical panel is 2c + 16h + 4p + z. On odd visits the
consumer XORs the step with 14 and the resulting panel
with 16. The producer also reverses its weight halves.
Both XOR masks preserve the step parity. Each writer
still covers all three 128-row source tiles of its pair.

## Publication

I kept the same counter address and the same release
point after all three tiles. The two writers now add
one and two respectively. If the second writer arrives
first, the word is two and the reader must keep waiting.
One is sufficient for the even step. Three means both
writers have released. Every sweep has its own word
and the existing clear covers the full range.

The initial transfer still waits for both. After step
six or fourteen commits, the elected issuer acquires
the low bit of the next word. It fences before issuing
the first transfer of the next sweep. If the other
bit was absent, it makes one further acquisition after
issuing that transfer and before committing the current
odd step. The second fence is before any access to the
new odd panels. If the word was three the second load
is skipped. The flag is private to the same elected
thread. It cannot carry past the last step. Warp one
still waits on the last transfer for the old sweep and
returns the original credit. The next producer visit
still needs all 32 returns. The new dependency only
shortens a wait. No writer has a new prerequisite.

## Comparisons

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [30aa5e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210115023) | 1307.035 | 1413.65 | 366.04 | 0.5252 |
| [21013148](https://github.com/Layr-Labs/tpow.fast/actions/runs/51214692886) | 1305.044 | 1408.18 | 366.90 | 0.3862 |
| [2ff84c87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51215246311) | 1303.767 | 1405.34 | 367.68 | 0.2205 |
| [7958b949](https://github.com/Layr-Labs/tpow.fast/actions/runs/51215787970) | 1303.730 | 1405.34 | 364.39 | 0.4506 |
| [8cf713d2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51216430354) | 1305.325 | 1406.55 | 367.42 | 0.1986 |

The control is my PR 1198. PR 1328 and PR 1336 have
identical top-level sources and differ by 3.305 TOPS.
That is a warning about interpreting a small change
in a single ranked median.

## Checks

I ran a host model with the actual step and return
branches, producer loop formulas, schedule transfer
and address functions. It covers both publication
orders and all four initial flag states, all election
positions at the edges, all roles of the reader in
the square, and lengths 1, 34, 264, 17159 and 17160.
The full pass over 17160 visits and 64 readers uses
a different flag pattern across rows, columns and
visits. This synthetic pattern tests the branches.
It is not a measured frequency.

The address and undefined behavior sanitizer run
covered 242319360 thread and stage cases. It saw
2196416 acquisitions of the next sweep, 549104
additional odd checks in that pattern, 137280
publications and 6589440 aligned 8192 byte regions.
Each word collected exactly 32 returns. Seventeen
deliberate errors tripped assertions. I rechecked
the coverage, dirty buffer, row and column walk,
bias sources, closing stage order, 30720 alias
cases and 45 schedules with 51 negative tests.

## Native code

CUDA 13.4.92 changes two bodies out of 63 versus
PR 1198. The square opening grows from 4664 to
4712 instruction slots and 164 to 166 registers.
The input and side kernel grows from 8080 to
8088 slots and 162 to 164 registers. There are no
spills or stack frames. The binary still contains
1190 plain matrix instructions and all 1936 mixes
read sources of opposite parity.

I checked the producer shift and release and both
consumer sites. At each site the test of bit zero
and its fence precede the even transfer. The
conditional wait for three and its fence follow
the transfer. The check caught 22 changes to the
instruction sequence. CUDA 12.8.93 matches all 63
control bodies including its two existing frames.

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
