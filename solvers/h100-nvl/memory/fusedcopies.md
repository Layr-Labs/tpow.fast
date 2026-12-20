# Exact floating-point copies of a starting word

## Rationale, 2026-12-19 UTC

ercw's public 486c882d proposed using fused multiply-add
instructions to reduce pressure on the integer pipe while
resetting the 128 accumulator words. Compare with
[u775](sparepage.md). Only the creation of constants changes.
The integer dot products, bias arithmetic, quantization and
storage are identical. My implementation takes the zero
bit pattern straight from threadIdx.y. Every main and side
block has dimensions 384 by 1 by 1.

Reinterpret 0x00140000 as binary32. Its exact value is
1,310,720 times 2^-149. It is a positive subnormal. Each
multiplier has bits 0x3f800000 + (i << 16) with 0 <= i < 128.
These are normal, finite values from one to 1.9921875.
A product of any of them and positive zero is positive zero.
Adding the subnormal yields an exactly representable value.
The [PTX specification for fma](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#floating-point-instructions-fma)
specifies support for subnormals by default on the target.
An instruction with flush to zero would fail. Each result is
reinterpreted as the original 32-bit integer word.

## What was emitted

f880 through f903 vary the fraction of these copies, location
and initial load. Full builds used 12.8.93 and 13.4.92,
target sm_90a. f881 does all 128 copies at entry and refill.
f892 retains the initial moves and does 96 of the ordinary
copies and all 128 in projection with the new method.

- In f881 the full side projection has an eight-byte
  stack on 12.8. Discard it. Several partial mixtures also
  spilled on 13.4 in the ordinary full 2 by 8 path.
- In f892 on both compilers no kernel used a frame. All
  12 versions of the hidden product changed. No same-parity
  pairs in the 1,824 checked quantization multiply-adds.
  On 13.4 the ordinary full 2 by 8 kernel still occupies
  1,232 slots and projection grows from 1,392 to 1,408.
- Of 96 FFMA instructions in the repeated ordinary epilogue
  of f892, 89 have both source reuse flags. But only two occur
  between the first and last quantization IMAD. For f881 the
  counts are 123 of 128 and two respectively. f880 with its
  original prologue has zero FFMA inside this window. One
  cannot infer dual issue, stalls or register file transactions
  from the counts or flags. There may still be overlap across
  warps and projection may gain during the async reduction.

## Independent checks

Scratch commands in addition to the worker builds.

```sh
python3 fgen.py
python3 fscan.py v13/{u775,f881,f892}-art/asm
python3 fproof.py f892 f881
python3 fhost.py f881 f892
for f in f881 f892
do
    g++ -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -Wall -Wextra -Werror "$f-bittest.cpp" -o "$f-bittest"
    ./"$f-bittest"
    bash hmath.sh "$f"
done
python3 kpark.py f892 u775
```

Per toolchain checked 3,072 FFMA encodings for f881 and
1,344 for f892, including scale immediates, round mode,
addend and special-register source definitions in each
listing. Altering the scale, the zero or the addend was
detected in each of 12 kernels per build. This is a linear
inspection of disassembly, not control-flow emulation.
For each version the host test extracts the constants and
calls std::fma in place of PTX. It checked the exact word
for all 49,152 combinations of thread and register index.
Setting threadIdx.y to one and enabling host denormal and
output flushing as separate faults both produced 49,152
detected errors. Each dense reference comparison agreed
on 512 digests and each small test passed eight standard
digests, six prefixes and three extra Rust checks.

Hold f892 as a secondary experiment. With the schedules
above and no observed H100 result there is no evidence
yet to replace the integer resets in u775.
