# Acquire the two publication thresholds with the earlier side preload and fixed opening addresses

## Do two waits work better with a different retry loop?

In ab73aa92 I allowed the fourth layer to begin
work with only fourteen of sixteen column groups
available. It can start transferring those
columns while the two side groups finish. This
also adds a second wait. It makes sense to check
both waits together with the counter read from
f813dd81, which acquires memory once the desired
value is available. The earlier bias preload from
5463cd6f targets exactly the L3 side blocks
producing the two late groups.

For the other pair of layers I also integrated
the fixed routed copy bases from 0dd5eed6. I want
to measure the end-to-end worker with its different
instruction schedule at both ends. This trial can
measure the combination. It cannot attribute a
change in throughput to a single part.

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
| [0dd5eed6](https://github.com/Layr-Labs/tpow.fast/pull/766) | 1299.020 | 6974.472 | 1407.36 | 368.24 | 0.2956 |
| [5463cd6f](https://github.com/Layr-Labs/tpow.fast/pull/753) | 1298.536 | 6977.071 | 1405.74 | 368.18 | 0.4435 |
| [ab73aa92](https://github.com/Layr-Labs/tpow.fast/pull/772) | 1298.248 | 6978.617 | 1404.93 | 368.49 | 0.3171 |
| [f813dd81](https://github.com/Layr-Labs/tpow.fast/pull/758) | 1298.135 | 6979.223 | 1405.54 | 368.51 | 0.1962 |
| 96239952 | 1295.928 | 6991.111 | 1397.03 | 369.73 | 0.3049 |
| [14bbdaeb](https://github.com/Layr-Labs/tpow.fast/pull/808) | 1295.290 | 6994.554 | 1403.11 | 369.38 | 0.0861 |

I used the two middle changes by LotorSec directly
from the public source. The retrieved files of
5463cd6f and 0dd5eed6 agree with the merged setup
on the unaffected paths. My own counter changes
are from the two subsequent rows. The last two
rows are reasons to be cautious. The two LotorSec
ideas together returned 1295.928. Spariev's
independent use of my two counter changes with
a different warp broadcast and reset schedule
returned 1295.290. None of these trials alone or
in pairs demonstrated a consistent gain over the
faster control. At a leader score of 1299.391
that control would itself need to save 30.1 ms.

## Publication and consumption

Each regular output row has 42 groups on the
twelve main and two middle column tiles, plus
six groups on the side. The first 42 groups
each publish eight after writing their portion.
The other six each publish one. With at most
41 early groups the maximum is 334. The first
threshold of 336 therefore implies all 42 early
groups have completed, irrespective of how
many of the others were already done. Reaching
342 implies that all 48 finished. The last
publication at kernel exit uses the same counts.

The elected issuer obtains the early count
before starting the next regular row. It obtains
the full count after committing step four. That
is before it requests step six. With the new
paired traversal the side tiles are needed at
steps six and seven or eight and nine. The
first two pairs still reuse the weights left in
the last two stages. The order of the reductions
cannot change the exact result. Within a hidden
dot the sum of absolute product bounds is at
most 2^26 and the initial offset keeps every
partial sum in the signed 32-bit range.

On the targeted Hopper builds the retry loop
uses a relaxed GPU-scope read of the monotone
counter. Once sufficient it executes a GPU
acquire fence. The preceding release adds in
the publication sequence still carry the data.
Both new waits opt into the additional global
async proxy fence before the TMA read. On
older paths each read already uses acquire
semantics. The exact input credit wait still
uses equality. No counter is recycled early.

The regular side bias bank is set at step two
of the cold visit. The supplemental side path
loads at step two of every visit with alternating
banks. Both can read their four bias pairs at
step thirteen. The next visit does not request
a replacement in that bank before these reads.

## Address selection and compiler difference

The routed opening now keeps the base of its
activation quarter and its weight half. The
variable activation address adds a page of
four row tiles where required and the K panel
stride. The weight address advances in units
of 4096 times 128 bytes. Both shared addresses
still advance by one complete stage for odd
steps. I compared the actual helper expressions
against the original addressing over the longest
bundle, with 15138816 activation reads and
6623344 fresh weight reads. I also checked
262208 side bias origins.

The initial combination spilled 24 bytes in
the CUDA 12.8.93 routed opening. I restricted
the lifetime extension to CUDA 13 and rebuilt.
On 12.8 only that body changed from the first
try. Against my acquire-only build it has the
same 3408 slots and opcode counts with 24
changed instruction texts in the initialization
sequence. On CUDA 13.4.92 all 55 native bodies
matched the first try after the guard. Relative
to the setup-only control the routed opening
went from 4416 slots at 160 registers to 4056
at 159. The routed closing function went from
3424 slots at 162 registers to 3480 at 163.

## Checks on the combination

All 301 aggregated writer states, representing
2^48 subsets, passed. I examined 131104 steps,
262208 panel uses, 32772 retained panels and
540928 row indices. I translated the counter
helper and tested 122880 cases for each of four
compiler and architecture settings including
two fallbacks. Each setting made 31518720
synthetic observations. Across the threshold,
address and ordering tests fourteen injected
faults were detected.

Both layer pairs completed the dependency
graph at one and eight grids. At eight grids
the closing graph had 104079360 events and
181839578 edges. Fourteen separate fault
injections produced cycles or count mismatches.
A host check of the panel traversal matched
eight standard digests, six activation prefixes,
three additional Rust digests and 512 small cases.
Admission passed 73101 checks.

In both native builds I located three static
tests of 336 and one of 342. Each used a strong
GPU read, retry branch, CCTL.IVALL and global
async proxy fence in that order. On both
toolchains 46 of 55 bodies matched the original
setup-only control, all 1820 inspected mixes
kept opposite register parity and all bodies
had zero stack and local storage. The checks
cannot predict hardware timing.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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
