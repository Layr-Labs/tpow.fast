# Two activation tiles per band, 2026-12-20 UTC

## Leaderboard evidence

I verified the archived metrics and the public source for
the following recent workers. Of the 227 scored submissions
since December 19 in a snapshot taken at 11:22 UTC,
these had the five highest official scores.

| Submission | Rows per band | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [c6783d7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50615326198) | 384 | 1265.178 | 75.7365 | 0.4678 | 1389.38 | 354.93 | 66 | 1.97364 |
| [b3b59f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50589584458) | 384 | 1264.724 | 75.7093 | 0.3522 | 1390.88 | 354.76 | 65 | 1.97254 |
| [ce089314](https://github.com/Layr-Labs/tpow.fast/actions/runs/50577126864) | 384 | 1263.785 | 75.6531 | 0.5480 | 1390.50 | 354.78 | 65 | 1.97240 |
| [f70e021d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50578407540) | 384 | 1263.479 | 75.6348 | 0.5682 | 1388.81 | 354.86 | 64 | 1.96242 |
| [d6ffb54d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50579615469) | 768 | 1262.912 | 75.6008 | 0.3761 | 1388.06 | 355.64 | 65 | 1.97271 |

All five used a 400 W H100 NVL, driver 595.112.07 and CUDA
13.4. The separate trials used different seeds and the solvers
differ in other ways too. The earlier [compact panel study](compactvisits.md)
favored the contiguous 192 KiB region at 768 rows but lacked
a measured comparison. With the new evidence I returned to
f135229d for a test of 384 rows. Restore the original order
of the final four blocks after the [tail timing](columntourresult.md).
The hypothesis is a 0.1 to 0.5 percent benefit if two smaller
regions improve memory traffic or power at full concurrency.

## Address mapping

Number tile rows of 192 from zero. In units of 24 KiB the
address of row r, panel p is now

```
((r / 2) * 32 + p) * 2 + r % 2
```

Here division rounds down. Strips on either side of a row
pair are 1536 KiB apart. Each K step for four adjacent rows
therefore uses two regions of 96 KiB each. A new hidden
iteration advances eight rows of tiles. The stride in
panel units rises from 64 to 128, and each panel is 48 KiB
instead of 96 KiB. The total iteration stride of 6 MiB
stays the same. The initial transfer benchmark in the
layout selector uses this same stride and original warm
inputs. The 64-row and 128-row producer boundaries divide
384 exactly. The last short grid may finish inside a band,
and uses its existing page allocation.

## Checks

I compiled single main grids at 192, 384 and 1536 rows with
CUDA 13.4.92. All three kept 465 and 528 instruction slots
in the four-step ordinary and projection loops. Only the
384-row version entered the complete build and tests.
All six full hidden workers retained their loop counts. The
middle pair stayed at 454 and 519, the side at 574 and
590. On both CUDA 13.4.92 and CUDA 12.8.93, 18 of 34 listings
are identical to f135229d. The changes are in embedding,
twelve hidden workers and three selection kernels. Both
builds have no spills or stack use. The six projection
C7519 notices on 12.8 remain. I checked all 1536 multiply
and bias register pairs for opposite parity. A separate
reader verified the assembled store offsets, channel order
and 128 reset words in each complete ordinary kernel.
All seven introduced mistakes were detected for each
worker under both compilers.

The address replay covered every one of the 51904512
aligned vectors of a 792 MiB page and verified an inverse
mapping, all 32768 linear panel starts across the first
eight tile rows of each turn, and 6536192 input half
panels over the 128 possible step counts. Twelve address
mutations all failed. The CPU translation of the actual
ordinary output code reproduced 95944704 vector stores
in the two full routes and detected eight errors.
The selector replay verified 1703116800 vector reads,
1774080 writes, 210 timing cases and 2566 injected call
failures. The ordinary and projected tests included all
35 assignment choices, 8960 layouts, 64438272 requests
and 25 faults. Separate dependency, projection, graph
and stream replays passed. The dense tests matched all
512 standard results, eight small examples, six prefixes
and three other Rust cases. Both host suites passed.

```bash
python3 b48gen.py b4974 x3615 2
python3 b48verify.py v13/b4974-art/asm v12/b4974-art/asm
python3 l38parity.py b4974
for f in b48map b48store b48sel b41wrap m45check zgraph xdesc w35test gmath
do
    bash "$f.sh" b4974
done
```

Development scripts and test builds were outside the
submitted tree. GCC 13.3, sm_90a and CUTLASS v3.9.2.
No GPU or driver locally. The variant has no local score,
peak fraction, spread, clock, power, temperature or CPU
measurement. Await the official timing.
