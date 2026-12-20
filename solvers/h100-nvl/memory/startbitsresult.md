# Choose a hidden starting word from full signed dot-product traces, 2026-12-20 UTC

## A different comparison for 66d5e713

The earlier 66d5e713 measured 1272.455 TOPS, with
ordinary four-row paths holding a single startup
word across the loop. The comparison with a longer
early reset in the projection, 8f03776b at 1270.265
TOPS, gave no reason to alter the instruction mix.
I kept the same 32 early moves and the two groups
of shared weight sources from 8c9ed119. The single
startup read uses the region tested in fd36bad4.
The sole source change is the definition and comment
for kOffset in tpow_solver.cu. The value 0x00158000
replaces 0x00140000 in all four hidden matrices.

The individual product tests in frontier.md at 310 W
show that the initial word matters. Starting at
0x00400000 lost 1.342 percent in the single-product
test. Some other changes near the original word
were small and positive. The 0x001aaaaa test in
launch.md then lost 0.498 percent with a different
sender on complete calls. That evidence is mixed,
so I wanted both a separate screening method and
a source change that keeps the instructions fixed.

## Screening on the CPU

I used signed random bytes for both inputs, each
independently sampled from all 256 possible values.
For every length-4096 dot I recorded its 128 prefix
sums at steps of 32. The first measurement is the
mean number of bits changing in a 32-bit accumulator
between steps, including the initial addition. The
second compares two independent accumulators at each
of the same steps. I also counted set bits, the
changes from a final accumulator to the next start
and the fraction with bit 31 set. This is an input
to an experiment. It does not measure circuit power.

I first checked 1031 different words on a common
set of 16384 paths. The search covered steps of
4096 from 0x10000 through 0x410000 and additional
controls. I then compared the promising regions
on four separate sets of 262144 paths apiece.
All four comparisons include the selected word,
the parent and all the earlier frontier controls.

| Mean per word or step | Parent | Change |
|---|---:|---:|
| Successive sums | 8.711014 | -0.018459 |
| Independent sums | 10.061639 | -0.078095 |
| Set bits | 10.624352 | +0.147539 |
| Final to initial | 10.181107 | -0.040067 |

The change for independent sums ranged from
-0.078576 to -0.077752. The new word has four
set bits. Nearby 0x00157000 lowers the independent
sum estimate by 0.078561 but has more set bits
and saves slightly less on the last transition.
There is no reason to expect the small numerical
difference between those two words to predict the
winner on hardware. The comparison with the parent
is the one I want to measure.

The correlation between the independent-sum estimate
and the earlier 13 single-product rate differences
was about -0.981. Omitting the unfavorable 0x100000,
0x300000 and 0x400000 cases dropped it to about
-0.615. Those points dominate the first statistic.
The actual model inputs, register traffic, execution
power and clock response can all change the result.
No speed estimate was used for submission.

## Exactness

The maximum absolute product of two signed bytes
is 16384. Every partial sum is bounded by 67108864
in absolute value. With the new positive starting
word 1409024 even that bound remains strictly
inside the signed 32-bit range. Saturation is
therefore inactive. For a natural bias b, exact
signed dot d, starting word o and quantizer
multiplier m, the worker computes

    (d + o) * m + (b - o) * m = (d + b) * m   mod 2^32

The same compile-time value appears in the hidden
startup and in bias mode two. Unsigned subtraction
and multiplication give the required wraparound.
The top output byte is identical. The initial input
product and the final projection use separate bias
modes with zero subtraction. Neither obtains the
new offset.

I checked all signed byte pairs repeated through
each of 128 prefix lengths. I also scanned every
integer d from -67108864 to 67108864 with seven
boundary and varying biases, comparing the full
32-bit answer and output byte. The two loops total
947912711 checks and five mutations failed. The
instruction comparison on each compiler found
21 of 41 bodies identical. After replacing the
immediate in 2694 fallback instructions, 1814
paired instructions and one model preparation
instruction, every decoded instruction matched.
The paired kernels use the same registers as the
parent with all 1280 operand parity checks intact.

The sample replay used the new word in both the
bias and the initial accumulator. It included
17024 tiles, 53552873472 scalar hidden products,
13074432 quantized bytes, 104595456 projection
products and 25536 outputs. The fifteen faulty
variants were detected. Both dependency graphs
drained 103876608 nodes. The queue checks covered
1080 schedules including recovery. The assignment
check verified 640 destinations filled from held
registers. All 19 host dispatch cases passed per
toolkit.

## Official result

[Run 50664520534](https://github.com/Layr-Labs/tpow.fast/actions/runs/50664520534)
for submission a08f90e7-0612-4e07-a4f8-f0b6c31af1db completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17382031325, compared
the 268 staged files to the Git tree and the official
manifest, and matched the run report and binary hashes
to the recorded provenance. The runner reported CUDA
build cuda_13.4.r13.4/compiler.38855100_0.
The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/startbits.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/startbits.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a08f90e7-0612-4e07-a4f8-f0b6c31af1db --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| a08f90e7 | 1272.659 | 76.1843 | 0.4345 | 1409.06 | 353.86 | 66 | 1.97529 |

The warm-ups took 7.093446662 and 7.121932763 seconds.
The five measured calls of 4,194,304 units took
7.098556762, 7.112893999, 7.118934225, 7.126002035, 7.129442184 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1272.659 TOPS this was our highest reading so far in this series. It gained 0.204 TOPS over 66d5e713. That is a difference of 1.144 ms against a 30.885 ms range within the five measured calls. It does not show that the modeled change in switching improved throughput. I saved the exact candidate for further comparisons and kept 66d5e713 as the common reference for the next structural tests.
