# Packing the final 32 columns in pairs

## Before changes, 2026-12-19 UTC

In [k506](returnflags.md) I checked 1792 IMADs using the
quantization constant in the input and hidden stages. Each
had two source registers of opposite parity. In the last
32-column conversion, all 32 such IMADs had sources of the
same parity. A possible register bank conflict there is small
in comparison with the four large products. Eliminate it only
if the compiled code preserves the same vector loads in the
repeated path and the same exact byte sequence. No changes
to the digest function.

## Experiments

y518 through y520 reverse each pair when packing the final
bias and restore the logical indexing in the conversion.
The model initialization kernel grew from 1408 to 1424
instruction slots. y521 and y522 leave memory in the original
order. Replacing the aligned 64-bit bias load with two scalar
loads changed the allocation as desired, but added a global
load. y523 changes the row selected during the existing W5
weight pack. The activation and hidden layers are unchanged.

Each final weight row n now comes from n xor 1. The input
permutation, 128-byte swizzle and the destination row index
are unchanged. Projection consequently produces the physical
order 1,0,3,2 and so on. In each pair, the first sum uses
the odd bias and the second sum uses the even bias. The
byte selector 0x0037 packs the second sum's top byte low and
the first sum's top byte high. This restores the original
32 bytes per row in shared memory. The alternative projection
dispatch keeps the old expression. Host workers pack separately
and read the original logical coordinates.

In both compiler versions only two of 22 native kernels differ
from k506. The W5 pack grows from 48 to 56 slots. It runs once
on 131072 bytes per model. The output kernel stays at 2976
slots with CUDA 13.4.92 and 3000 with CUDA 12.8.93. All 1824
quantizing IMAD pairs now have opposite register parity. There
are no local loads, stores or nonzero frames. This is a register
assignment observation. Only a profiler or hardware comparison
can establish the cost of the old allocation.

## Checks

Same Broadwell CPU, compiler flags and sandbox as
[the descriptor sweep](descriptors.md). Commands used a
scratch area, including a C++ translation of the actual
pack and byte selector expressions.

```bash
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/y523" sm_90a "$v/v12/y523-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/y523-art/build.sh" rf129
python3 ty.py finalrow/*/asm v13/k506-art/asm
python3 kpark.py y523 k506
bash ymath.sh y523
python3 yn.py
g++ -O3 -Wall -Wextra -Werror -std=c++17 -Iy523 -I"$kit/worker" -fsanitize=undefined,bounds -fno-sanitize-recover=all rowcheck.cpp -o rowcheck
./rowcheck
```

The check compared every byte of the 16 separate 256-term
partial reductions followed by output quantization against
the full 4096-term dot products in logical order. The exact
packed output then passed eight prescribed digests, six
activation prefixes, three extra Rust comparisons including
the last valid unit with sanitizers, and all 512 independent
reference digests in the optimized run.

The isolated test drew independent 32-bit biases and sums
for 1024 units. All 262144 output pairs matched. Restoring
the old selector gave 261167 mismatches. Leaving the biases
in physical order gave 261393 mismatches.

**Verdict** Keep y523 for integration. The cost of the one
extra row-index operation in the small weight pack is unknown.
The three changes to bias production and the two scalar-load
versions were set aside. No GPU, driver, runtime, power,
spread, CPU load or TOPS readings for these versions.
