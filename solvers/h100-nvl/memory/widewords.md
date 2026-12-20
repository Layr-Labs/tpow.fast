# Two ordinary starting values per multiply, 2026-12-19 UTC

## Controls

[cb804ae5](https://www.yukon.org/tpow-fast) measured
1,238.108 TOPS with two variable starts per pair, using a
different control. The older [reset study](resetloads.md)
also found that shorter code could have a negative result.
I first looked for a way to start both words with exactly
0x140000. The variants in w305 through w314 used direct
movements, constant products or an affine reset. A constant
product compiled back into scalar movements. A variant with
a zero factor read from constant space and a retired input
produced 64 wide multiplies but the two words of the addend
were added separately. Some builds spilled. Forcing the zero
or the addend into general registers with shuffles in w329
through w338 did not restore a fused instruction. The w339
through w347 tests used a table of identical factors. w343
cut 16 instruction slots on the main path, but required 32
more uniform loads of 64 bits and wrote only 61 pairs
directly to their destination. Set these versions aside.

## Ordinary layers only

For a pair of accumulators in one thread, j ranges from
0 to 31 and r from 0 to 1. The register index is i = 4j + 2r.
The two physical columns within the tile are 8j + 2L and
8j + 2L + 1, where L is the thread index modulo four.
Both values of r use the same pair of columns, eight
rows apart.

v354 keeps the even word at O = 0x140000. The odd
word is O + 182 + 517j. For each of the 64 register
pairs a single unsigned multiply uses factors

```
x = 517 * 2^(13+r)
y = ((O + 182 + 517*j) * 2^32 + O) / x
```

All divisions are exact and happen at compile time. Static
assertions reconstruct the high and low words and check
the largest partial sum. With signed bytes the absolute
contribution before the offset never exceeds 4,096 times
16,384. A warp shuffle of the same value in every lane
supplies x. Each y is an immediate in the generated code.
The first tile initializes all 128 words directly. Subsequent
tiles rebuild them in pairs during output conversion. The
initial weight repacker has the physical output channel t
after permutation. For layers one through three it subtracts
the additional odd offset times the quantization multiplier
from the bias of that channel before storing at t XOR 1.
The incoming bias already incorporates O. The next product
therefore uses exactly the intended quantization modulo 2^32.
The projected fourth layer uses the original O throughout.

The choice of 517 followed a screen of constant bit counts
and distances. Low switching in an operand does not guarantee
low power for a multiply. Versions v352 through v364 varied
the broadcast, prologue and reset method and the factor.
v359 appeared to have an even shorter static listing, but
looped back to the original 128 constant moves. In v354 the
back edge skips the initial moves and uses the paired results.

## Verification

Scratch commands and separate repository build, no local GPU.

```sh
python3 wgen.py
python3 wmore.py
python3 wtable.py
python3 vgen352.py
bash wprobe.sh v354 13
bash vmath.sh v354
python3 ncompare.py s207 v354
python3 vparse.py v{12,13}/v354-art/asm
TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a "$out/candidate"
```

* Both CUDA 12.8.93 and 13.4.92 changed seven functions
  versus s207, the six ordinary specializations and the
  weight repacker. All six projection specializations were
  unchanged. The full ordinary main function shrank from
  1,336 to 1,288 instruction slots at 157 registers on 13.4.
  The two compilers emitted zero stack and no spills. The
  13.4 compiler comparison uses the worker and CUDA runtime
  without cuBLAS linkage.
* An independent disassembly check reconstructed the initial
  128 words, the immediate operands and the pair destinations
  in all six functions on both toolchains. All 64 wide products
  per function wrote to the proper positions. None of the 128
  ordinary quantization instructions per function had both
  source registers of the same parity. The second sandbox
  build reproduced all 22 device functions. Both repository
  test sets of eight passed.
* The host model used the actual pair formulas, bias and
  weight repacker, embedding address functions and independent
  signed dot products. The bounds and undefined behavior
  sanitizer check matched eight standard digests, six activation
  prefixes and three additional Rust cases. Every checked
  ordinary layer detected a negative control that removed the
  offset change but kept its bias correction. The optimized
  host test matched all 512 public digests.

**Verdict** is inconclusive. The altered starting words and
additional reads can cost more energy than scalar moves and
the wide instructions can take longer. These tests establish
no device timing, driver, spread, clock, CPU or power result.
