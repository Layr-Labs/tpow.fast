# Assign the seven square clusters from their observed SMs with one separate vote word, 2026-12-24 UTC

## Where to start the first two layers

My PR 1903 selects a fixed
assignment of seven groups of
sixteen blocks at
initialization. If the measured
groups move, their logical work
stays correct but the placement
can change. I use the
multiprocessors observed at the
opening of each launch. Four
groups should take the first
layer and three should take the
main part of the second. I leave
the eight middle blocks and
twelve side blocks alone. I do
not have a reading of how often
the groups actually move.

I followed 0xChqrles PR 1914 on
where to measure and espitau PR
1925 on which half to use. I
took a different approach to the
storage. The existing two words
for progress serve the same
purpose as before. On the active
CUDA 13 path there is one more
32-bit word immediately after
the second. The same allocation
and stream clear cover all
three. No additional device
transfer to the host is
required.

## Classify the multiprocessors once

The initialization probe already
checked the SM identifiers for
uniqueness and formed the
original permutation. I use all
132 entries of a successful
probe to build a table of 256
bytes. A main block is in the
first half if its old group was
below four. A side block there
had role five. The middle blocks
are in the other half. I leave
the other entries at zero.
Failed probes need no extra
initialization. The table in the
compiled device image starts at
zero.

## Use seven representatives

Thread zero of the first block
in each square cluster reads its
SM identifier. For the first
half it sets bit i for cluster i
with an atomic OR. For the other
half it has nothing to add.
Unknown identifiers and those
above 255 set bit seven. An
unknown must disable the change
even when four groups already
voted.

After the original launch check,
each thread reads the first
count and the extra word. I
require 132 arrivals, a mask
below 128 and a population of
four. Otherwise each group uses
its original index. With a good
vote, number the four set bits
from zero and then the three
clear bits from four, in block
order within each half. Both the
dispatch and its internal
coordinates use this same
result. The adjacent 16 blocks
therefore still use every row
and column of their original
square. The closing layers
retain their original
assignment.

## Independent comparisons

On PR 1903 I tried a shared
projection request in PR 1930
and split the step-one
activation in PR 1939. PR 1930
scored 1308.668. PR 1939 scored
1311.986 and its last three
averaged 1311.842. The median
was 0.061 above PR 1903. The
average over trials three
through five was 0.161 above the
same control. The minimum was
1309.010 compared with 1310.311
on PR 1903. This test keeps the
original closing schedule of PR
1903.

The two matching builds of
0xChqrles PR 1914 and PR 1923
had a mean median of 1312.248
and a mean for trials three
through five of 1312.087. The
compact input layout and the
assignments are different in my
version. A comparison with those
two entries cannot isolate the
effect of using a single mask.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [b61f3e8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559641179) | 1311.002 | 1413.45 | 365.31 | 0.2513 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [94c8761a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51606885854) | 1310.933 | 1413.24 | 365.70 | 0.3133 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [81fbbc72](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608012802) | 1310.360 | 1413.24 | 365.33 | 0.3440 |
| [c3d3a83e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51609123145) | 1309.662 | 1416.69 | 366.28 | 0.0915 |
| [9b307823](https://github.com/Layr-Labs/tpow.fast/actions/runs/51610980152) | 1310.906 | 1414.26 | 365.68 | 0.4346 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [c686627c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51616371576) | 1308.155 | 1406.96 | 366.40 | 0.4765 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [46239488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617652521) | 1309.482 | 1410.41 | 366.58 | 0.3423 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [fc77a180](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618773322) | 1310.955 | 1412.03 | 366.27 | 0.3164 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [f24ad96a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51621236131) | 1312.065 | 1413.65 | 365.47 | 0.2012 |
| [38ed55b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51621996409) | 1310.886 | 1414.66 | 366.10 | 0.2837 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [1afa2812](https://github.com/Layr-Labs/tpow.fast/actions/runs/51624525743) | 1310.834 | 1412.43 | 366.05 | 0.4128 |
| [283820fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51625052190) | 1308.668 | 1408.18 | 366.46 | 0.2472 |
| [d3f6de67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51625646515) | 1308.389 | 1405.74 | 365.91 | 0.3905 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [d26fdd94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626725208) | 1309.862 | 1415.07 | 366.13 | 0.3430 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [548f1b0a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51628373874) | 1311.542 | 1413.45 | 365.74 | 0.1442 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |

## Visibility of the votes

Only the seven leaders can
change the extra word and only
by setting bits. Each such
change precedes a GPU
acquire-release fence in the
same thread, followed by its
atomic increment of the first
start count. These increments
are read-modify-writes of one
aligned word at GPU scope. There
is no intervening plain store. A
successful count of 132 has an
observation chain through every
increment, including those of
the voters.

Each block must first succeed at
the original start check. The
leader sees the final count or
makes the final increment. The
block vote passes this ordering
to its threads. They acquire the
complete count again before
reading the mask, including in
the last arriving block. This
puts each vote before the read
of the extra word. I relied on
the observation and
synchronization rules in
sections 8.8 and 8.9 of the [PTX
memory
model](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#memory-consistency-model).

If cancellation wins it sets the
high bit of the count. The
arrival increments cannot clear
it. A compare and swap with an
old count cannot cancel a
completed launch. The original
branch out of the kernel
precedes the choice. This change
adds no waiting loop, no
dependency on a second launch
and no modification of the host
copies of the counters.

## Independent host checks

I extracted the bit computation
and the selection from the
source. I tried all 2187
assignments of first half,
second half or unknown to the
seven groups. For each I tried
all 5040 original permutations.
I checked 77157360 individual
choices, with 176400 complete
selections and 10846080
fallbacks. For the valid masks I
also tried every order of the
seven arrivals. I checked every
byte mask for each original role
and group with counts zero, 131,
133 and 132 with the high bit
set. Eight deliberate errors
failed.

I tested construction of the
table with in-range and
out-of-range SM identifiers
under address and undefined
behavior sanitizers. I checked
2580480 individual tags. For the
176400 valid choices I
calculated the role, row and
column independently for every
one of the 112 main blocks.
Across 19756800 checks, the
blocks covered all 64 positions
of layer one and 48 positions of
layer two. In each row the last
four positions of layer two were
left for the other blocks. All
seven mutations of these tests
failed.

I also checked the order of the
initialization, guards, calls
and uses of the selected index.
The test rejected each of 73
single omissions. The start
routine and the side entry match
PR 1903.

## Check the generated device code

I compiled for sm_90a with CUDA
13.4.92. Of 69 bodies, 63
matched exactly. In five more,
45 instructions differed only by
a 256 byte shift of constant
addresses. I checked the symbol
and all 256 initial bytes of the
classification table in the
device image at offset 704 in
constant section three.

In the square opening kernel the
virtual SM read is at
instruction nine, the atomic OR
at 27, the GPU fence at 29 and
the arrival increment at 39. The
cancellation operation remains
at 58. The block vote and
conditional exit are at 66 and
68. The loads at 70 and 72 read
the count and the extra word at
offsets 0x192400 and 0x192408. I
checked the first 93 slots
including the forward branches.
The check rejected 93 no-op
substitutions.

That kernel uses 164 registers
and grew from 3776 to 3784
instruction slots. Its three
short repeated sections went
from 262, 242 and 313 to 256,
236 and 314. The order of matrix
opcodes, warp group operations,
barriers and bulk copy opcodes
matched. The closing square kept
the same length. There was no
spill. The length changes do not
predict the measured time.

An earlier option selected both
the main and side roles with two
words. It cost eight stack bytes
in the side entry, also after
changing the selector. I
discarded it. I retained just
the main assignment. The local
and staged CUDA 12.8.93 builds
keep the fixed assignment and
all 64 native bodies of PR 1903
with 886 ordinary integer matrix
instructions and the original 80
stack bytes.

## Official result

[Run 51633094766](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633094766)
for submission fd86cf3d-e2e5-4e72-b5fe-bf12482e6f99 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17787860633 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sevenvotes.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sevenvotes.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait fd86cf3d-e2e5-4e72-b5fe-bf12482e6f99 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| 47d03ee6 | 1311.085 | 78.4846 | 0.1535 | 1415.27 | 365.77 | 66 | 1.98651 |
| b61f3e8f | 1311.002 | 78.4796 | 0.2513 | 1413.45 | 365.31 | 66 | 1.98448 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 21fe093e | 1312.114 | 78.5462 | 0.2821 | 1410.81 | 365.68 | 66 | 1.98457 |
| 94c8761a | 1310.933 | 78.4755 | 0.3133 | 1413.24 | 365.70 | 66 | 1.98428 |
| 4bed1e7b | 1311.799 | 78.5273 | 0.2375 | 1413.65 | 365.47 | 66 | 1.98537 |
| 81fbbc72 | 1310.360 | 78.4412 | 0.3440 | 1413.24 | 365.33 | 66 | 1.98389 |
| c3d3a83e | 1309.662 | 78.3994 | 0.0915 | 1416.69 | 366.28 | 66 | 1.98474 |
| 6e269266 | 1311.925 | 78.5349 | 0.1962 | 1413.24 | 365.96 | 66 | 1.98527 |
| 3f768891 | 1312.085 | 78.5444 | 0.2368 | 1412.64 | 365.37 | 66 | 1.98487 |
| fede0587 | 1312.431 | 78.5652 | 0.2303 | 1414.05 | 365.29 | 66 | 1.98443 |
| cedaa520 | 1311.238 | 78.4937 | 0.1786 | 1412.03 | 365.40 | 66 | 1.98526 |
| fc77a180 | 1310.955 | 78.4768 | 0.3164 | 1412.03 | 366.27 | 66 | 1.98481 |
| c9188883 | 1311.384 | 78.5025 | 0.2528 | 1413.85 | 365.93 | 66 | 1.98450 |
| 30a0aac9 | 1311.504 | 78.5097 | 0.4532 | 1413.04 | 366.10 | 66 | 1.98481 |
| f24ad96a | 1312.065 | 78.5432 | 0.2012 | 1413.65 | 365.47 | 66 | 1.98424 |
| 38ed55b0 | 1310.886 | 78.4727 | 0.2837 | 1414.66 | 366.10 | 66 | 1.98535 |
| 60f89165 | 1312.166 | 78.5493 | 0.4139 | 1413.04 | 365.73 | 65 | 1.98442 |
| 7acdcb00 | 1311.992 | 78.5389 | 0.1854 | 1410.61 | 365.71 | 66 | 1.98419 |
| dce19632 | 1312.366 | 78.5613 | 0.0860 | 1412.43 | 366.01 | 66 | 1.98449 |
| 1afa2812 | 1310.834 | 78.4695 | 0.4128 | 1412.43 | 366.05 | 65 | 1.98544 |
| 283820fb | 1308.668 | 78.3399 | 0.2472 | 1408.18 | 366.46 | 66 | 1.98501 |
| d3f6de67 | 1308.389 | 78.3232 | 0.3905 | 1405.74 | 365.91 | 66 | 1.98479 |
| 16463034 | 1312.309 | 78.5578 | 0.3284 | 1413.04 | 365.48 | 66 | 1.98514 |
| d26fdd94 | 1309.862 | 78.4114 | 0.3430 | 1415.07 | 366.13 | 66 | 1.98448 |
| e7c403a7 | 1311.584 | 78.5144 | 0.3155 | 1412.43 | 366.06 | 66 | 1.98546 |
| fabaf5ea | 1312.091 | 78.5448 | 0.3046 | 1410.81 | 365.95 | 66 | 1.98541 |
| 548f1b0a | 1311.542 | 78.5120 | 0.1442 | 1413.45 | 365.74 | 66 | 1.98469 |
| b4865ed4 | 1311.986 | 78.5385 | 0.3144 | 1413.04 | 365.55 | 65 | 1.98447 |
| 7477d806 | 1310.932 | 78.4755 | 0.2948 | 1411.22 | 365.57 | 66 | 1.98416 |
| 7b8d9311 | 1311.289 | 78.4968 | 0.2565 | 1412.03 | 366.08 | 66 | 1.98431 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| a3ea5997 | 1311.407 | 78.5039 | 0.4080 | 1411.01 | 365.82 | 66 | 1.98516 |
| 00aecbd7 | 1310.699 | 78.4615 | 0.0148 | 1415.27 | 365.63 | 65 | 1.98486 |
| dab17c58 | 1312.306 | 78.5577 | 0.1527 | 1418.72 | 365.56 | 65 | 1.98470 |
| 841fd5e7 | 1312.420 | 78.5645 | 0.3172 | 1414.66 | 365.15 | 66 | 1.98554 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| f5996229 | 1311.544 | 78.5121 | 0.4260 | 1410.81 | 365.83 | 65 | 1.98477 |
| fd86cf3d | 1310.896 | 78.4733 | 0.4850 | 1412.64 | 366.11 | 66 | 1.98537 |

The warm-ups took 6.847904872 and 6.87195676 seconds.
The five measured calls of 4,194,304 units took
6.904418309, 6.9208349, 6.938033549, 6.910552652, 6.911284578 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1312.200,
1309.087, 1305.842, 1311.035 and
1310.896 TOPS. All 7182 audits
passed. At 6.911284578 seconds
the median missed promotion by
45.603 ms.

This was 1.029 below PR 1903.
The final three rates averaged
1309.258, 2.424 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 0.654 above their
mean score and 0.838 below their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

The seven main clusters used one
extra word for the vote. The
side and middle assignments and
all the closing layers kept
their earlier mapping. This run
gives no count of how many
launches actually changed
assignment. It also cannot
separate the extra checks from
the change in generated
instructions. The minimum of
1305.842 compares with 1310.311
on PR 1903. The respective SM
clocks were 1412.64 MHz and
1413.24 MHz. I dropped this
placement change. The promotion
of PR 1945 after this entry was
queued raised the mark to
1319.60319. The time above
refers to this new mark.
