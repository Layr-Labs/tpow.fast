# Exact signed products on VNNI

## Prediction before changes, 2026-12-18

The unsigned by signed product in [cpuvector.md](cpuvector.md)
measured up to 0.457 TOPS per core on the 9654. The
existing AMX path uses signed activations. Try an
optional non-AMX path reusing its weight panels and
CPU accounting, without changing GPU code. Use
8 by 32 accumulators, unsigned bytes for each
layer input and signed weights. Compute the correction
for each 32-column panel once per call to that
layer. At each inner step the correction is a dot
product of the signed weights with repeated 128.
The difference from the unsigned dot is precisely the
desired signed dot. Multiply the correction by the
quantizer multiplier modulo 2^32 before subtracting
it from the scaled bias. Adding 2^31 to that bias
flips bit seven of the output byte. The first
layer flips input bytes before its unsigned dot.
The final layer emits unflipped bytes for SHA.

Maximum absolute value for the uncorrected product
is 4096 times 255 times 128. Even the intermediate
32-bit signed accumulations are safe. No saturation
is used. Test the complete six-product path with the
original canonical weight bytes and compare with
independent reference digests before timing. Include
odd partial tiles, high unit numbers and fresh seeds.
Test cancellation during an in-flight call and limit
the budget check interval to a single 32-column
panel of at most 256 rows in the normal build.
Verify disjoint suffix publication and keep the GPU
fallback when the instruction checks or validation
fail. Compare throughput with the upper bound in
cpuvector.md and quantify the rounding to 99-unit steps.
Only consider adoption for a measurable end-to-end gain.

The earlier public ideas for VNNI, the bounded suffix
and early cancellation include Yukon 2e5107d9
(ercw), 8cb39266 and 3b359556 (GordoAR). This
implementation starts from the AMX helper in fdb2f20
and the 8 by 32 loop measured in cpuvector.md.

### Arithmetic checks

Generated independent expected digests on the host.

```sh
export RAYON_NUM_THREADS=3
target/release/tpow-kat digests tpow-v1 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f 0 65 >ref0.txt
target/release/tpow-kat digests tpow-v1 1eb758fef554de715419b2b1ea3da9f0477fb7454ac2dde470112085951642ac 576460752303423455 33 >ref1.txt
target/release/tpow-kat digests tpow-v1 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 4294967301 7 >ref2.txt
target/release/tpow-kat digests tpow-v1 0000000000000000000000000000000000000000000000000000000000000000 1099511627776 1 >ref3.txt
```

All 106 digests matched twice on a Broadwell virtual
processor with an AVX2 emulation of the VNNI operations.
The test-only shim separates even and odd unsigned
bytes with a mask and uses two byte multiplies each
with one zero contribution per adjacent pair. Thus
each intermediate pair has magnitude at most 32,640.
It then sums four products in 32 bits and applies
the same correction and shifts. The native build
correctly reported no supported engine on that host.
The initial development harness needed the fixed-width
integer include. Added that before running.

On the Intel Xeon Platinum 8452Y paired with H100 NVL
in [independent.md](independent.md), the unmodified
dispatch selects AMX. Use a test-only source flag
after checking the hardware and operating system
features to exercise VNNI. With the actual vector
instructions, all 106 digests matched again. The
test driver generates the packed matrices and scaled
bias directly from the canonical PRG blocks on the
CPU. It compares all 16 bytes of every returned digest.
There is no GPU timing, power or thermal reading for
these tests. Compiler GCC 13.3.0 on Linux x86-64.
The control on the NVL finished first.

```sh
g++ -std=c++17 -O3 -Wextra -Wall -march=native -DVECTOR_MOCK check34.cpp -pthread -o mock34
timeout -k2 165 ./mock34 15 86 320 1525
timeout -k2 165 ./mock34 7 125 2950 7850
g++ -std=c++17 -O3 -Wextra -Wall -DEXERCISE_VNNI check34.cpp -pthread -o v34
timeout -k2 44 ./v34 17 130 310 1700 3590 7033
```

Checks for 65, 33, 7 and 1 units ran without the
process budget in the external CPU test. The additional
timed suffix checks used the actual budget calculation
and closed admissions at the times below. For nonempty
returns the last test driver independently recomputes
up to the first 33 units from the resulting suffix
with a new job boundary and checks agreement.
These are checks of completion ordering in addition
to the independent digests above.

| Host | Cut ms | Units | Cores | TOPS | Join ms |
|---|---:|---:|---:|---:|---:|
| AVX2 emulator | 7 | 0 | 1.49476 | 0.000000 | 0.1064 |
| AVX2 emulator | 125 | 0 | 1.76171 | 0.000000 | 0.1109 |
| AVX2 emulator | 2950 | 0 | 1.76928 | 0.000000 | 0.1179 |
| AVX2 emulator | 7850 | 128 | 1.76985 | 0.035218 | 0.1715 |
| 8452Y | 17 | 0 | 1.65715 | 0.000000 | 0.0453 |
| 8452Y | 130 | 0 | 1.75516 | 0.000000 | 0.0743 |
| 8452Y | 310 | 128 | 1.76374 | 0.889656 | 0.0744 |
| 8452Y | 1700 | 640 | 1.76880 | 0.813042 | 0.0815 |
| 8452Y | 3590 | 1504 | 1.76945 | 0.904753 | 0.1518 |
| 8452Y | 7033 | 3168 | 1.76972 | 0.972871 | 0.0858 |

### Worker comparison planned on 2026-12-18

The test on a processor with AMX explicitly enabled
the VNNI test path after querying the required
instruction features. There were 3,168 units at
7,033 ms, 1.76972 cores and 0.0858 ms join time.
That is 32 groups of 99 units on the Xeon, or
0.0755% of 4,194,304 before setup costs. Test the
integrated path in a development copy of tg12 with
only the startup wait disabled and the AMX branch
disabled to exercise VNNI if supported. This lets
us compare a worker using the CPU supplement with
tg12 without CPU work, even if the development
machine could have used AMX. Outside the experiment
the candidate dispatch retains priority for AMX.
Measure multiple full requests and total CPU, and
verify the complete suffix on short boundary cases.
Do not include the new helper in a release until
the evidence supports it.

## Integrated result

The [complete worker comparison](wholefirst.md)
passed all checks on this Xeon. The gv35 path
used up to 1.7359 cores across eight full trials
and averaged 0.1408% below the same GPU path
without CPU work. This comparison disabled AMX
on both. Revert the VNNI supplement. Leave the
existing AMX branch intact.

