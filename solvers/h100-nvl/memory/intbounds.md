# Integer accumulator bounds and the saturation flag

20 December 2026 UTC. This returns to f135229d after
[the early bias result](biasstartresult.md). I isolated a
single instruction choice in schedule.cuh. The control
selects saturation throughout the signed dense products.
The test uses the existing alternatives in the solver
and the input header. The earlier synthetic experiment
in [frontier.md](frontier.md) found a small loss at
310 W. The newer public [c6783d7c result by
AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50615326198)
at 400 W reached 1265.178 TOPS with an unsaturated
product and a different CPU suffix. The author reported
a small positive result on warm comparisons. That makes
a controlled measurement on this worker worthwhile.
A 0.1 to 0.3 percent saving is the working hypothesis.

I rechecked all 225 scored submissions created since
December 19 in a snapshot with 492 total entries at
11:01 UTC. All had 512 conformance units and 7182
audits without failure. The fastest measured trial was
7.137898993 seconds in 1f71862c. Among 144 submissions
above 1250 TOPS the median first warm-up ran 82.675 ms
faster than the measured median of its own submission.
The 50 basis point promotion rule on 1269.331 TOPS needs
about 7.102089 seconds per measured call. Improvements
that appear only in the first warm-up will not suffice.

## Exhaustive range test

The [integer WGMMA specification](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#asynchronous-warpgroup-level-matrix-instructions-wgmma-mma)
distinguishes saturation and wrapping on overflow.
I enumerated every pair of signed byte values. The
smallest product is -16256 and the largest is 16384.
For an initial value b after any i terms the mathematical
sum is between b - 16256 i and b + 16384 i, inclusive.
This argument applies to any subset and order. The
maximum bound occurs at full length.

| Product | Terms | Start | Lower bound | Upper bound |
|---|---:|---:|---:|---:|
| Input | 64 | 0 | -1040384 | 1048576 |
| Each hidden layer | 4096 | 1310720 | -65273856 | 68419584 |
| Local projection | 256 | 0 | -4161536 | 4194304 |
| Complete projection before bias | 4096 | 0 | -66584576 | 67108864 |

The input operator is instantiated with offset zero. The
projection starts its first instruction with scale zero.
The hidden offset is the existing 0x00140000. The bound
was checked at all 8516 prefix lengths across the four
cases, including length zero in each. All remain within
signed 32-bit range. The last row is a separate check on
the reduction, which still adds the same partial words.
The scaled biases and high-byte extraction use the same
unsigned modular arithmetic as before.

## Code generation and replay

On each of CUDA 13.4.92 and 12.8.93, 436 instruction
encodings differ from f135229d by only bit 75 in a
128-bit instruction, numbering from zero. The decoder
loses the SAT suffix on exactly 384 instances of 64 by
256 by 32, 48 of 64 by 32 by 32 and four of 64 by 128
by 32. The two builds have 31008 and 31400 instructions
including padding. Every other bit of the code in all
34 kernel listings matched the corresponding control.
The checker detected all five deliberate changes in each
build. All 1536 multiply and bias register pairs in the
twelve hidden workers retained opposite parity. There were
no spills or stack traffic. The staged CUDA 12.8 build
reproduced all kernel bodies.

The dense CPU replay matched the 512 public outputs, eight
small examples, six prefixes and three comparisons with
the Rust implementation. The descriptor and layout tests
covered 368640 pairs and 98304 masks. The two full
dependency graphs included 5046272 and 5246976 vertices.
The stream replay covered 811008 schedule entries, 2433024
bundles and 55148544 grid launches. Both host suites
passed eight units each.

```bash
python3 n46proof.py n4900
python3 l38parity.py n4900
bash gmath.sh n4900
for f in m45check zgraph xdesc w35test xsel41 b41wrap
do
    bash "$f.sh" n4900
done
```

These CPU and disassembly helpers are local development
tools. The test machine has GCC 13.3 and no GPU or driver.
The builds target sm_90a with CUTLASS v3.9.2. No local
throughput, peak percentage, spread, clock, power,
temperature, throttling or host utilization measurement.
Verdict pending the official device result.
