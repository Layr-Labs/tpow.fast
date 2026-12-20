# Sharing final weight registers between two groups, 2026-12-20 UTC

On the side schedule of [z827](sideturns.md) eight blocks
keep a single W5 slice across all 128 turns. The last four
blocks keep one slice for 32 turns at a time. They reverse
the order of input rows on odd passes. They still need a new
W5 slice when reversing. There are 24 distinct entries into
such intervals per full side launch. Instead of 1,536 global
copies of 8 KiB, try loading 24, saving 12,386,304 requested
bytes. The [four-row tail study](tailgroups.md) had found
the last four blocks could take 131 cycles longer per
ordinary tile than the main blocks. At the end of the
projection several shapes had similar times. The goal here
is to preserve balance if the main projection becomes faster.

## Register limits

e1037 through e1060 extended the single writer from
[w1035](registertile.md) to both the u775 and the z827
side paths. Compared changing vectors at the start of
each new column, in the first K step and just before
publication. The easiest cases still needed at least four
bytes of spills per thread with CUDA 13.4.92, sm_90a.
Many also serialized the large multiplies. e1061 to e1084
recomputed increasing parts of the matrix descriptors
instead of keeping the low words. All spilled.

In e1085 through e1108 the first and last groups can each
hold half a slice in eight words per thread. Test all three
pairs of groups as well as a shared barrier for both
writers, a block-wide barrier and regular vector reads.
e1086 uses groups zero and two with separate barriers.
Each group issues its own arrival after writing its
retired X region, as in w985. All three groups wait for
both arrivals before the projection. The original slot
release during the next step zero remains unchanged.
Reload the registers on the same condition that refreshes
the bias. The first turn always qualifies.

e1109 through e1120 keep the e1086 side. Try one and two
writers to replace the remaining copies on the full main
and middle grids. Use the existing logical column, computed
after the physical rank assignment, and the same W5 layout
as the side. All six single-writer builds used spill
transfers. e1110 uses two writers throughout the full
projection. The short grids still use one writer and copy
the original weights on every turn.

## Evidence

Development host with GCC 13.3.0 and CUDA 12.8.93 and
13.4.92, target sm_90a. No GPU score or runtime telemetry.
Loop counts are static instruction slots for four K steps
including branches. Register counts and slots are for the
full CUDA 13.4.92 builds.

| Projection | Full main | Middle | Side | Side registers |
|---|---:|---:|---:|---:|
| z827 | 529 | 524 | 547 | 160 |
| e1086 | 529 | 524 | 534 | 166 |
| e1110 | 534 | 516 | 534 | 166 |

Exactly one of the 22 native kernels changed from z827 to
e1086 on both toolchains. Two more changed from e1086 to
e1110. All remained free of spills. e1110 uses 160 registers
on the full main projection and 162 on the middle in the
newer build. In each of the three changed functions two
128-bit reads write R8 through R11 and R4 through R7.
No later explicit writes to these registers were found.
The stores read the same groups of four registers in order.
They are preceded by the depth-one wait and barrier and
followed by the proxy fence, barrier, local arrival and
depth-zero wait. All six full kernels retain the expected
commit positions and wait depths.

Scratch checks outside the submitted tree.

```sh
python3 e1037gen.py
python3 e1061gen.py
python3 e1085gen.py
python3 e1109gen.py
python3 kpark.py e1086 z827
python3 kpark.py e1110 e1086
python3 e1086code.py
python3 ecode.py e1086
python3 ec1110.py
python3 ecode1110.py e1110
python3 e1086check.py e1086
python3 em1110.py e1110
python3 es1110.py e1110
python3 e1086phase.py
python3 e1110phase.py
for a in e1086-addr e1110-addr e1110-side ephase emain eother
do
    root=e1110
    case "$a" in e1086-addr|ephase) root=e1086 ;; esac
    g++ -I"$root" -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -Wall -Wextra -Werror "$a".cpp -o "$a"
    ./"$a"
done
bash eintcheck.sh e1110
bash hmath.sh e1086
bash hmath.sh e1110
```

- The side address model checked 12,288 vector loads,
  786,432 stores and the same number of reads over all
  1,536 turns. The main and middle checks included both
  main shapes, with 15,204,352 reads and writes in each
  direction over 29,696 turns. Changing offset, phase count,
  retirement depth or a side reload triggered an assertion.
- The 112-block main launch had 5,089,280 simulated events,
  9,585,504 edges and all 1,259,720 required orderings.
  The portable shape, middle and side together had 5,998,080
  events and 10,901,808 edges. Both completed and both
  detected injected cycles. The separate tests of roles
  and credits detected a missing warp and a premature wait.
  All 428,464,160 tested phase relationships were in order.
- Both arithmetic replays matched eight public digests,
  six prefixes, three extra Rust cases and the full 512
  comparisons. The two-writer schedule saves requested
  bytes at the cost of more arrivals. The device tradeoff
  remains unmeasured.
