# Check the starting value on the independent polling warp, 2026-12-20 UTC

## A two by two comparison

I tested two changes independently on 66d5e713.
There are three measurements so far.

| Starting word | Reuse poll on warp zero | Reuse poll on warp four in the fixed clusters |
|---|---|---|
| 0x00140000 | 66d5e713, 1272.455 TOPS | ce010fd7, 1272.942 TOPS |
| 0x00158000 | a08f90e7, 1272.659 TOPS | This worker |

The differences on the first row and first
column are well within the variations in the
official timings. Each run also uses independent
inputs. The positive signs do not establish that
either change is faster or predict a combined score.
I want a fourth observation that leaves both the
arithmetic instruction schedule and the handoffs
under control. I will compare within the second
column and within the second row.

The direct parent is ce010fd7 on this account.
I retained eleven of its twelve files verbatim.
The remaining file tpow_solver.cu is identical
to a08f90e7. Its only source difference with the
direct parent is the new starting word and the
associated comment. I kept the ordinary and
sweeping visit counts from 79f96615, the weight
refreshes from 8c9ed119 and the projection
split from 114c2f42. The held word uses the
shared region tested in fd36bad4, with one
read on each of the five ordinary paths as in
66d5e713.

## Motivation and exactness of the starting value

The earlier CPU screening for a08f90e7 compared
different starting values on the same sequences
of signed random bytes. It examined both bit
transitions between consecutive accumulations
and differences between independent sums at
the same depth. These are proxies. The actual
switching activity of a tensor core depends on
many details that the calculation cannot see.
Some of the single-product tests in frontier.md
did show a sensitivity to the starting word,
including a loss of 1.342 percent for 0x00400000.
Others near the original word were much closer.
The goal is to try the selected value with a
different assignment of the polling lane and
to check the actual compiler output.

Each product has magnitude at most 16384.
Even a length 4096 partial can have magnitude at
most 67108864. Adding the new positive initial
value 1409024 to any prefix remains strictly
within the signed 32-bit accumulator range. In
particular, the saturating instructions can
never saturate. Write o for the new value and
d for the final signed dot. Bias mode two uses
the same compile-time value o. If b is the
original bias and m is the quantizer multiplier
the result before byte selection is

    (d + o) * m + (b - o) * m = (d + b) * m   mod 2^32

Unsigned subtraction and multiplication in the
preparation pass do exactly the required modular
operations. The starting word applies only to
the four hidden matrices. The short input and
final projections retain their original
initialization. This applies to every fresh
model and every fallback.

## Who orders storage reuse

In the two exchanges 120 of the fixed-column
writer blocks check a consumed count in thread
128. In the first exchange these are 64 writers
in square clusters. In the second there are 48
in square clusters and eight in middle clusters.
There are 2047 reuse checks per such writer,
or 245640 per complete bundle. The side and
sweeping kernels retain the election in warp zero.
The voters on the reader side are unchanged from
69e0378f. Thread 128 can release its input after
the final stage arrives.

In the affected writers the checking warp has
to finish the poll at step thirteen before it
can retire that stage. Its release participates
in the local gate for slot one. The next request
for slot one is made by warp zero after this gate.
Every group needs the resulting stage before
writing the current output. On timeout this
also orders the switch to a disjoint drain buffer.
The late reader return, the final writer post
and the host retry are unchanged. The CPU graph
tracks these edges even if the polling warp and
the issuer make progress at different rates.

## Comparing the compiled instructions

I compared the two complete native instruction
listings to the direct parent, function by
function and at equal offsets. Both CUDA versions
had 41 kernels and identical instruction counts
in every kernel. 21 bodies were byte-identical.
In the remaining ones I found 2694 replacements
of the immediate in the ordinary hidden kernels,
1814 in the paired kernels and one in the
preparation code. Substituting 0x00158000 for
0x00140000 at those positions left no other
instruction differences. I also checked the
warp-four branches and retry loads in each
of the three fixed writer kernels. This guards
against mistaking register allocation or an
extra move for an effect of the new word.

The paired kernels still have 320 static large
matrix instructions. I verified the opposite
register parities at 1280 quantizer operations
and all 640 destinations filled from a held
starting register. The corresponding simulator
checked 6881280 reset words with 13440 startup
reads. It caught eight altered cases.

## Independent tests

Both full exchange graphs drained all 103876608
vertices. There were 177683420 and 178497948
edges. Each included 131508 reuse visits and
131640 posts and returns. Seven further small
cases tested lost and duplicate contributions,
alternate interleavings and circular dependencies.
A separate queue replay exercised 1080 schedules,
including 1048 recoveries, with six negative
controls. Host launch tests checked 19 scenarios
per compiler.

I checked 540672 tile coordinates, 8650752 K
requests, 65800 cluster peers, 1073272 retained
panel pairs, 33792 counters and 320 slot owners.
All twelve altered coordinate tests failed. The
full output replay checked 830472192 writes and
51904512 distinct words. The arithmetic replay
used the new word in both the accumulator and the
bias subtrahend. It exercised 17024 tiles,
53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products
and 25536 outputs. It detected all fifteen
injected faults. CPU tests check the calculation
and the modeled dependencies. Timing and actual
device progress need the official GPU.

## Official result

[Run 50670593408](https://github.com/Layr-Labs/tpow.fast/actions/runs/50670593408)
for submission e8ea6e97-1081-447f-8c76-bce628a73711 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17385421494 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedstart.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedstart.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e8ea6e97-1081-447f-8c76-bce628a73711 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| e8ea6e97 | 1274.276 | 76.2811 | 0.9159 | 1412.44 | 353.02 | 65 | 1.97497 |

The warm-ups took 7.029540529 and 7.059641106 seconds.
The five measured calls of 4,194,304 units took
7.078594405, 7.109900543, 7.125526051, 7.094056254, 7.143739097 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1274.276 TOPS
the combination is ahead of the common parent 66d5e713
by 1.821 TOPS, ahead of ce010fd7 by 1.334 TOPS and ahead
of a08f90e7 by 1.617 TOPS. The difference of differences
in this four-run comparison is 1.130 TOPS. Each cell has
only one official result with fresh inputs. All the
differences are small compared with the measured spread.

The warm-ups ran in 7.029540529 and 7.059641106 seconds.
Each was under the 7.064045150 second promotion time.
None of the five measured calls reached it. The median
missed by 45.855 ms. Preserve this combination and test
the ten-page exchange separately on da6f8092.
