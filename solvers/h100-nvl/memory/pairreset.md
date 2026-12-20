# Two exact accumulator resets per instruction, 2026-12-20 UTC

ercw's public submission `486c882d` suggested using fused
floating-point operations for register assignment. Its ranked
run was still pending when this study began. In the ordinary
[w1036](registertile.md) hidden kernels each lane needs
128 copies of the unsigned 32-bit word `0x00140000` before
the next tile. Concatenating two copies yields the normal
finite binary64 constant `0x0014000000140000`. Multiply
positive zero by a finite normal constant in [1,2) and
add this seed with one round-to-nearest FMA. Both output
words are exactly the required bit pattern. There is no
change to matrix, quantization or digest arithmetic.

All hidden kernels are launched with one-dimensional blocks
of 384 threads. Thus bitcasting the zero-extended y index
gives positive zero. j1950 uses only those kernels with
2 by 8 topology and ordinary output. Successive multiplicands
are distinct normal immediates, so the compiler can assign
the pairs to distinct destinations. For each of four
64-column slices, write even pairs and then odd pairs
after the last multiply-add that uses the old slice.
The initial assignments and projection are unchanged.

## Compilation screens

Target 64 fewer integer instructions per turn. The first
39 variants j1811 to j1849 tested operand order, constant
encodings and intrinsics. Retain the normal-constant version.
A subnormal operand variant was a compiler control only.
Mixing scalar and pair assignments in j1850 to j1897 spilled
in 42 of 48 main kernel builds. The next 52 variants changed
grouping, order and placement. Two spilled. j1904 was
the preferred placement, using 18 trailing move instructions
in the main kernel against 50 in j1811 on CUDA 13.4.92.
Both full workers spilled in the 2 by 4 full and both
1 by 2 kernels. The nonzero stack sizes in j1904 were
32, 32 and 24 bytes. Revert all three and the partial
2 by 4 path to the integer assignment. Do not copy
this change to every shape.

| CUDA | Kernel | w1036 instructions | j1950 instructions | j1950 registers |
|---|---|---:|---:|---:|
| 12.8.93 | Full | 1,256 | 1,200 | 166 |
| 12.8.93 | Partial | 1,496 | 1,456 | 164 |
| 13.4.92 | Full | 1,232 | 1,184 | 166 |
| 13.4.92 | Partial | 1,464 | 1,416 | 164 |

Both complete sm_90a builds used CUTLASS 3.9.2 and had
zero spills. Of 29 kernels, 27 retained identical machine
code. Each changed kernel kept 32 matrix instructions and
six dependency barriers. Both versions have 64 distinct
pair destinations and 128 quantization multiply-adds,
all with opposite source parity. An independent native code
check inspected the most recent assignments of the seed,
thread index and high zero word, as well as each immediate.

## CPU replay

```sh
python3 jgen1811.py
python3 jgen1898.py
bash wprobe.sh j1904 13
python3 j1950gen.py
python3 jscan.py v1?/{j1950,w1036}-art/asm
python3 pcode.py j1950 w1036
python3 jsass.py j1950
ulimit -c 0;python3 jguard.py j1950;g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -frounding-math -fsanitize=undefined,bounds -fno-sanitize-recover=all jguard.cpp -o jguard;./jguard; for code in {1..6};do rc=0; ./jguard "$code" >"jguard-$code.log" 2>&1 || rc=$?;[[ $rc == 134 ]] && grep -q Assertion "jguard-$code.log" || exit 1;done
bash jmath.sh j1950
```

The extracted reset loop gave 196,608 matching words for
98,304 fused operations on the Broadwell host. The test
covered every lane and all four standard rounding modes,
with no floating-point exceptions. Deliberate errors in the
seed, zero, multiplier, pair coverage and each result word
failed all six controls. The separate worker replay matched
eight public digests, six intermediate prefixes, three extra
Rust cases and 512 full outputs. Keep j1950 for hardware
testing. Static counts alone cannot resolve FP64 power cost
or issue latency. There was no GPU, driver or ranked runtime
in this local test. Score, percentage of peak, spread,
clock, power, temperature and CPU cores remain unmeasured.
