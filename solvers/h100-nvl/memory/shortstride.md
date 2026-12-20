# Two 192-row activation tiles per band on the alternating four-row grid

## Why change the row pitch?

I reviewed the source and timed trials of the five
highest scoring recent workers in a snapshot taken at
11:22 UTC. These were drawn from 227 scored entries
created since December 19. The four fastest used 384
rows per activation band. The fifth used 768. See
panelpitch.md for scores, run references and telemetry.
The four 384-row workers had scores from 1263.479 to
1265.178 TOPS. This observation alone cannot isolate
an effect of band height. Their code, model setup and
host work differ from the current worker. In the earlier
study compactvisits.md both layouts compiled well, but
only 768 was tested on our four-row implementation.

Use the 1261.065 alternating-weight worker f135229d as a
control and change the layout with its matching selection
benchmark. I restored the original tail traversal after
7ed2eda3 measured 1260.522. The pressure from a second
region of rows per request could hurt or could spread
the traffic. I am testing for a few tenths of a percent
change at the sustained power cap. The work quantity,
execution geometry and submitted output bytes are fixed.

## Address algebra

The product has 4096 channels stored as 32 panels. A
192-row transfer in a panel is 24576 contiguous bytes.
For a tile row r and panel p the new tile address in
units of these transfers is

    ((r / 2) * 32 + p) * 2 + r % 2

The row division is integral. Previously the corresponding
divisor and multiplier were four. This changes every
second activation row pair in a four-row group from
an adjacent transfer region to a separate one 1536 KiB
away. The two K128 panels for a 4 by 4 group occupy
two 96 KiB regions instead of a single 192 KiB region.
The total bytes transferred and the amount of shared
storage stay the same. In the embedding kernel the
two groups of 64 rows from one block are still aligned
within a band. The first hidden product and each
subsequent consumer use the same physical format.

An iteration advances the fixed rows by eight tiles.
That is four bands of 384 rows each. Each band has
32 panel positions and each position advances 49152
bytes. Eight tile rows therefore still advance by
6291456 bytes. The fast request expression derives the
advance from the number of tile rows per band. Update
the initial measurement of candidate layouts in the
same way. It compares all 35 choices of the four main
clusters sharing the first group of rows. The adjustment
preserves the original 36 MiB set of warm activations.
There is no new initialization kernel and no new wait.

The partial grid still uses the actual tile coordinates.
The last four side ranks continue to cover the additional
rows in four phases in opposite directions. The original
fine tail covers every positive unit count using the
shortest suitable number of visits. The page allocation
remains full even when only a prefix is needed. No
contiguous transfer crosses a 384-row band boundary.
The weight layout, barrier schedule, quantizer and
host assistance are unchanged.

## Independent tests

A bounds-checked CPU translation of the actual ordinary
epilogue verified 95944704 vector writes across both
full main routes, middle and side. An independent
enumerator visited all 51904512 aligned vectors of a
792 MiB page and verified an inverse calculation for
each. The input and product address comparisons also
covered 32768 panel starts and 6536192 producer half
panels. The tests detected twelve address mutations
and eight intended errors in the output path.

The selector checks now use a separate reference for
the 384-row panel order. They verified 1703116800 vector
reads and 1774080 writes in the 35 assignments with
210 timing cases. A separate set exercised 2566
individual call failures and thirteen mutations. The
complete transfer model checked 8960 layouts, 76231680
outputs, 64438272 requests, and 25 deliberate errors.

In CUDA 13.4.92, all six full four-step loops kept their
instruction counts. Ordinary main, middle and side had
465, 454 and 574 respectively. Projection had 528, 519
and 590. Both toolchains kept 18 of 34 kernel listings
identical. The sixteen changed kernels are the input
producer, the twelve users of the layout and the three
selection kernels. Each disassembly passed all 1536
quantization parity checks. The store trace in the
three full ordinary kernels checked the register
assignments for all eight output vectors per thread,
all 128 next accumulators and seven mutated listings
per kernel under both compilers.

## Credits and unchanged work

The 384-row height is present in c6783d7c and f70e021d
by AbdelStark, and b3b59f7d and ce089314 by 0xChqrles.
The d6ffb54d result from 0xChqrles informed the previous
768-row choice. The parent grid and the initial selector
are from f135229d on this account. The same 35 assignment
masks are measured using the new physical layout.
The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The four-row results from ce089314 and f70e021d
motivated the original grid. The paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The selector adapts the
f765239c event search. Earlier selection tests were in
22bb1e48, ce089314 and f70e021d. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight staging.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
