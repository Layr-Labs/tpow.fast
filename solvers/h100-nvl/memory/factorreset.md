# Factoring the repeated accumulator value, 2026-12-20 UTC

In [the earlier integer pair test](exactresetsresult.md)
one wide instruction reset two words. It multiplied a zero by
a different immediate for each pair and used a common nonzero
64-bit addend. Despite reduced static code it lost 16.378 TOPS
on a worker that ran successive layers separately.

I checked a different construction on ce010fd7 with both
pairs of products running concurrently. I wanted to eliminate
the extra addend input and cut the reset instruction count
in the fixed writer and reader paths. There is an exact
factorization for the value already in use.

    0x0a040000 * 0x01ff3385 = 0x0014000000140000

Use one held word as the left operand, the other as an
immediate and take both halves from a single unsigned
32 by 32 bit product. The output is the required pair of
1310720 values. A static assertion checks the equality
including the high word. The first visit is unchanged.

I generated ten probes with both factor orders, two ways
of expressing the pair and four frequencies of wide
resets. The first build used a compile-time branch on an
unrolled index. CUDA correctly rejected that expression,
so I generated ten corrected probes with a regular branch.
I compiled the 4 by 4 kernel for the first exchange with
CUDA 13.4.92, sm_90a and CUTLASS 3.9.2, using

```bash
python3 p127gen2.py
for i in {6654..6663}
do
    P59=440 bash p59probe.sh "p$i" 13
done
python3 p127scan.py p{6654..6663}
```

All ten corrected builds used 158 registers, no stack or
spill traffic, and passed the static parity check. But
the compiler shared each identical product. A repeated
path that should have held 64 direct results had one
wide multiply and copied the words out of the result.
The full-frequency probes used 3208 instructions per
kernel, and the mixed probes used 3200.

Discard this approach. It misses the specific instruction
reduction that motivated the test. The developer CPU host
has no GPU or driver. There is no throughput, spread, clock,
power, temperature or CPU accounting result for these probes.
