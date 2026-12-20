# Two unmodified accumulator words with an unsigned wide multiply

## Setting

The four-row worker [f135229d](slottedweightsresult.md) is the
reference at 1261.065 TOPS. Keep the 0x00140000 starting word
for every one of the 128 hidden accumulators in a thread. Try
resetting two words at a time with an integer product. This
targets 0.1 to 0.45 percent of full time if the reduction in
instructions helps the issuing group. The competing risk is the
throughput of the wide integer pipeline.

This follows three earlier observations.

- akki-rock05 used paired integer products in cb804ae5. That
  measured 1238.108 TOPS with varying starting words and
  matching corrections. Our [earlier wide reset](widewords.md)
  also varied the words to avoid repeated constant folding.
- The floating-point resets described by ercw in 486c882d
  motivated [a floating-point pair](pairreset.md). That test
  used the fact that none of the hidden blocks has a second
  thread row. The same geometry gives an exact unsigned zero.
- 0xChqrles reported changing uniform-register uses in
  1f71862c at 1261.760 TOPS. The full ordinary path here
  starts from 96 immediate resets and 32 logical operations
  in each lane. The sources differ from the 73 uniform reads
  in that report.

## Compiler experiments

The new unsigned factor is the y component of the thread
coordinate. Every hidden launch uses 384 by 1 by 1 threads.
For register indices 0, 2, ..., 126 multiply that zero by the
index plus three. Add the common 64-bit value 0x0014000000140000.
Both words are exactly 1310720. An aligned pair of registers
receives the result. The first tile still initializes as before.
Only subsequent resets in full-sized products change. The
factor identifies each pair during compilation. It has no
dependence on the model, activations or any computed result.

An explicit mad.wide in the first CUDA probes still produced
a multiply followed by a separate pair of adds. I tried 32
ordinary-loop versions with different operand sources, signs
and statement order. Small standalone cases showed that a
volatile mul.wide followed by an unsigned C++ addition could
produce one IMAD.WIDE.U32 with a nonzero addend input.
I applied this and alternatives in 36 more ordinary-loop
builds. Of all 68, 24 had 64 direct paired writes with one
common addend source. Twenty builds had stack or spill traffic.
In the next 32 dual builds I also varied the factor, selected
coordinate, placement of the initial assignment and use of
a single assembly statement. Eight had direct paired writes
in both repeated paths with a single common addend and no
change to initialization. Eight additional placement tests on
the middle product did not improve the code size of the
ordinary path. The selected full-grid variant is i3875.

## Complete workers

Both builds have 34 device functions, zero spills and zero
stack use. Comparing device instructions to f135229d within
each toolkit gives 28 unchanged functions. The six others
are all the full hidden variants. The main 4 by 4 counts
for ordinary and projection on 13.4.92 fall from 1272 and
1448 to 1208 and 1384. These use 157 and 160 registers.
On 12.8.93 the counts fall from 1304 and 1472 to 1232
and 1408. These are counts of static instructions including
padding. Both versions still issue the same 32 64 by 256
integer matrix operations in each repeated four-step body.

On both toolkits the two main, two side and middle projection
functions write all 64 pairs to the final consecutive register
range directly. The middle ordinary function uses 60 direct
pairs plus eight word moves. A first check expecting 64 direct
pairs everywhere flagged this difference. I traced the eight
moves to their final destinations and checked every word at
the end of the sequence, including the last pair that reuses
a source register. All 128 quantization multiply-add source
pairs in each of the six kernels had opposite register parity.
The disassembly tests reject 30 changes per toolkit, including
use of the x coordinate, a duplicate assignment, a missing
assignment, a wrong immediate and a signed operation.

## Replay

The CPU arithmetic test checked 12976128 starting words
across one complete assignment of all ranks in both product
types. It caught eight mutations. The inclusive sum range
with 4096 signed byte products and the positive start is
-65273856 to 68419584. A C++ replay of CUDA calls in the
compiled host object checked the 384 by 1 by 1 shape in
six initialization and graph scenarios per toolkit, including
warm-up, partial calls and a long request. It saw between
408 and 600 full launches and 60 short launches per scenario.
Rechecking the unchanged schedule covered 8960 layouts,
76231680 positions, 64438272 requests and 1217664 reuse
checks in each product type. The retained order tests and
descriptor, selector and host replays were kept separate
from the arithmetic test.

Scratch commands used the local development tree.

```bash
python3 i38final.py
python3 -c 'from i38final import gen; gen(3875,1,scope=2)'
bash i38replay.sh i3875
python3 i38proof.py i3875
for version in 12 13
do
    bash h36host.sh i3875 "$version"
    bash cpuhost/i38test.sh "$version" i3875
done
bash xcheck.sh i3875
bash zgraph.sh i3875
bash xdesc.sh i3875
bash w35test.sh i3875
bash xsel.sh i3875
bash b33wrap.sh i3875
bash i38math.sh i3875
```

The staged CUDA 12.8.93 build matched all 34 bodies and both
host suites passed eight cases. The separate dense CPU replay
matched 512 public outputs, eight smaller cases, six prefixes
and three further Rust comparisons. The development system has
no GPU or driver. Clock, power, temperature, CPU usage, spread,
score and peak percentage remain unknown locally. The actual
instruction latency and device behavior require a ranked test.
