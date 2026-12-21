# Use independent cumulative counters for the even and odd L1 output pages

## Full pages with separate visit counts

The regular opening writes four groups
of 192 rows into two alternating pages.
On 693ba1e5, it uses one counter for
each group and visit to publish the
output and another to return it. For
8448 visits this touches 67584 distinct
32-bit words. I changed this to eight
words, each 128 bytes apart. The GPU
still allocates and clears the entire
original work area because other paths
use it. All data addresses and the number
of atomic instructions are unchanged.

The question is whether reducing the set
of lines repeatedly read and updated in
L2 is worth the extra arithmetic for a
moving threshold. The parent completed
a median trial in 6951.537 ms. The current
promotion requirement of 1305.887955 TOPS
would take 13.748 ms less. Absolute
changes this small can be hard to
separate from run variation.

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
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [efc9d94c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50814000260) | 1297.716 | 6981.477 | 1404.12 | 368.63 | 0.2695 |
| [c1e12310](https://github.com/Layr-Labs/tpow.fast/actions/runs/50809966448) | 1298.614 | 6976.648 | 1407.57 | 368.62 | 0.2579 |
| [6d1f9bf4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50833715009) | 1298.386 | 6977.877 | 1404.73 | 368.32 | 0.1832 |
| [c59ad684](https://github.com/Layr-Labs/tpow.fast/actions/runs/50857211941) | 1289.199 | 7027.598 | 1415.27 | 369.94 | 0.1095 |
| [0c3f3179](https://github.com/Layr-Labs/tpow.fast/actions/runs/50858752464) | 1297.615 | 6982.022 | 1398.85 | 369.14 | 0.6778 |

The first two rows use identical top-level
sources and differ by 3.174 TOPS. The next
several workers show how the paired path
and the closing buffer changed. I kept
the earlier receipt of the eight shared
bands in 693ba1e5, including its original
acquire loads on every retry.

My earlier efc9d94c shrank Y1 to 4.5 MiB
and used the two ends of the buffer in
opposite directions. It was slower than
its parent. I also reviewed the public
descriptions of 658a5883 and 68f06fb2.
Both combine a 3.75 MiB Y1 overlap with
other changes. Here each page retains
all 32 panels. A consumer returns a page
after the last panel has been received.
The producer reuses that page two visits
later. There is no earlier return or
additional wraparound in this test.

## Why the thresholds separate visits

Let i denote the visit, r its row group
and e the integer quotient of i by two.
The index of the word in the production
array is 32 times the sum of r and four
times the parity of i. Only visits with
the same r and parity use that word.

1. At entry to an epoch the word has
   value 64e. It starts at zero in the
   cleared work area. Each of sixteen
   producer blocks supplies three
   contributions. A release follows
   the 128-thread group barrier and the
   stores of that group. The first step
   of the next visit publishes the
   preceding result. The terminal visit
   has the original separate publication.
2. Readers acquire at 64e + 48. A reader
   cannot advance the counter until
   it has observed that value, fenced
   the asynchronous proxy and completed
   the panel transfers. The threshold
   therefore requires every producer.
3. Sixteen consumers release one vote
   each after receiving step fifteen.
   The next producer of this page waits
   for 64e + 64 before it can store its
   result. Earlier releases cannot come
   from the next use of the same word.
   This completes the induction.

A late reader can observe more than
64e + 48 because another reader may
already have finished. The page cannot
be overwritten until the late reader
also returns its credit. Similarly a
late writer can observe contributions
from other writers of its own epoch.
Both waits use a lower bound. On 32
grids the largest count is 270336.
The largest index is 224. No global
counter can wrap. The initial read and
both terminal paths use the same mapping
as interior visits.

## Evidence

I screened six alternatives on CUDA
13.4.92, varying word spacing, slot order
and the shape of the retry loop. Grouping
the four row words by parity at a 32-word
stride gave 4384 slots and 158 registers
in the main opening. Contiguous words
gave the same length and 160 registers.
I selected the separated layout so
unrelated counters do not share a line.
The source applies only to the live
opening on CUDA 13.

| Active body | Registers before | Registers after | Slots before | Slots after |
|---|---:|---:|---:|---:|
| Sixteen blocks | 159 | 158 | 4400 | 4384 |
| Eight blocks | 156 | 156 | 1648 | 1656 |
| Two blocks with input work | 162 | 162 | 8040 | 8040 |

All other 54 native bodies on CUDA 13
and all 57 on CUDA 12.8.93 are byte
identical to 693ba1e5. All 1948 and 1820
checked multiply pairs have opposite
parity and integer matrix operations
retain saturation. Both builds have
zero stack and local usage.

I extracted the actual index function,
thresholds, three vote addresses, page
selection and transfer logic into C++.
I shuffled progress across eight
independent counters and shuffled the
order of the writers and readers within
each epoch. With bounds and undefined
behavior sanitizers enabled I ran all
32 grid counts. Across 557568 row groups
the model checked 26757120 deferred
votes and 6144 terminal votes, 8921088
returns, 53526528 panel slices stored
and 856424448 slice reads. It detected
all twelve injected failures, including
an incorrect terminal address, a missing
reader and a premature return.

The dependency graph for the producer,
consumer and local transfer order was
unchanged. The paired test matched
202752 cases and detected five faults.
I checked 73101 admission cases. Each
of the two CPU calculations matched
512 reference digests, eight standard
inputs, six intermediate prefixes and
three additional Rust digests. The
second used pooled permutations of
sixteen matrices. A device run is still
needed to test actual performance.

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
